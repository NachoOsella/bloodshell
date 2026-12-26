// Reads the audio nodes from PipeWire, their volume and which one is the default. It only looks: requests
// go through wpctl. libpipewire is opened with dlopen the first time the config reads `audio`: without that the
// engine does not load it, and without PipeWire installed it starts anyway.
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <dlfcn.h>
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <pipewire/pipewire.h>
#include <pipewire/impl.h>
#include <pipewire/extensions/metadata.h>
#include <spa/param/audio/raw.h>
#include <spa/param/props.h>
#include <spa/param/route.h>
#include <spa/pod/iter.h>
#include <spa/pod/parser.h>

#define FUNCTIONS(X) X(pw_init) X(pw_loop_new) X(pw_loop_destroy) X(pw_context_new) X(pw_context_destroy) \
    X(pw_context_load_module) X(pw_context_connect) X(pw_core_disconnect) X(pw_proxy_destroy) \
    X(pw_proxy_add_object_listener) X(pw_properties_new) X(pw_log_set_level)
#define DECLARE(f) static __typeof__(f) *p_##f;
FUNCTIONS(DECLARE)

enum { KIND_SINK = 1, KIND_SOURCE, KIND_STREAM, KIND_CAPTURE, KIND_VIDEO };
enum { TEXT_NAME, TEXT_DESCRIPTION, TEXT_NICK, TEXT_APP, TEXTS };
typedef struct { uint32_t id; int32_t kind; float volume; int32_t muted, is_virtual; } AudioNode;

typedef struct Level { int32_t known, muted; float volume; } Level;
typedef struct Object {
    struct Object *next;
    AudioNode n;  // kind 0: a sound card, not a node
    char *text[TEXTS];
    uint32_t device;  // the node's card and its output on it
    int32_t port;
    Level level, routes[32];
    struct pw_proxy *proxy;
    struct spa_hook hook;
} Object;

static struct {
    void *lib;
    struct pw_loop *loop;
    struct pw_context *context;
    struct pw_core *core;
    struct pw_registry *registry;
    struct pw_proxy *meta;
    uint32_t meta_id;
    struct spa_hook core_hook, registry_hook, meta_hook;
    char *defaults[2];  // sink and source, as JSON
    Object *objects;
    int rounds, dirty, broken;
} A;

static void set_text(char **slot, const char *s) {
    if (s && *slot && !strcmp(s, *slot)) return;
    free(*slot);
    *slot = s ? strdup(s) : NULL;
    A.dirty = 1;
}

// Volume on the scale of the controls: PipeWire stores the power, which is its cube.
static Level parse_level(const struct spa_pod *pod) {
    Level l = {0};
    const struct spa_pod_prop *p;
    if (!pod || !spa_pod_is_object(pod)) return l;
    SPA_POD_OBJECT_FOREACH((const struct spa_pod_object *)pod, p) {
        if (p->key == SPA_PROP_mute) {
            bool b = false;
            if (!spa_pod_get_bool(&p->value, &b)) l.muted = b;
        } else if (p->key == SPA_PROP_channelVolumes) {
            float v[SPA_AUDIO_MAX_CHANNELS];
            uint32_t n = spa_pod_copy_array(&p->value, SPA_TYPE_Float, v, SPA_AUDIO_MAX_CHANNELS);
            for (uint32_t i = 0; i < n; i++) l.volume += cbrtf(v[i]) / (float)n;
            l.known = n > 0;
        }
    }
    return l;
}
static void set_level(Level *to, Level l) {
    if (!l.known || !memcmp(to, &l, sizeof l)) return;
    *to = l;
    A.dirty = 1;
}

static void node_info(void *data, const struct pw_node_info *info) {
    Object *o = data;
    if (!(info->change_mask & PW_NODE_CHANGE_MASK_PROPS) || !info->props) return;
    const struct spa_dict *d = info->props;
    const char *v;
    set_text(&o->text[TEXT_NAME], spa_dict_lookup(d, PW_KEY_NODE_NAME));
    set_text(&o->text[TEXT_DESCRIPTION], spa_dict_lookup(d, PW_KEY_NODE_DESCRIPTION));
    set_text(&o->text[TEXT_NICK], spa_dict_lookup(d, PW_KEY_NODE_NICK));
    set_text(&o->text[TEXT_APP], spa_dict_lookup(d, PW_KEY_APP_NAME));
    o->n.is_virtual = (v = spa_dict_lookup(d, PW_KEY_NODE_VIRTUAL)) && spa_atob(v);
    o->device = (v = spa_dict_lookup(d, PW_KEY_DEVICE_ID)) ? (uint32_t)atoi(v) : SPA_ID_INVALID;
    o->port = (v = spa_dict_lookup(d, "card.profile.device")) ? atoi(v) : -1;
}
static void node_param(void *data, int seq, uint32_t id, uint32_t index, uint32_t next, const struct spa_pod *param) {
    if (id == SPA_PARAM_Props) set_level(&((Object *)data)->level, parse_level(param));
}
static const struct pw_node_events node_events = {PW_VERSION_NODE_EVENTS, .info = node_info, .param = node_param};

// The volume of a card lives in its active output, not in the node.
static void device_param(void *data, int seq, uint32_t id, uint32_t index, uint32_t next, const struct spa_pod *param) {
    int32_t port = -1;
    struct spa_pod *props = NULL;
    if (id != SPA_PARAM_Route || !param) return;
    if (spa_pod_parse_object(param, SPA_TYPE_OBJECT_ParamRoute, NULL, SPA_PARAM_ROUTE_device, SPA_POD_Int(&port),
                             SPA_PARAM_ROUTE_props, SPA_POD_OPT_Pod(&props)) < 0) return;
    if (port >= 0 && port < 32) set_level(&((Object *)data)->routes[port], parse_level(props));
}
// Each change of a card is requested here: subscribing, as with nodes, only brings the first value.
static void device_info(void *data, const struct pw_device_info *info) {
    if (!(info->change_mask & PW_DEVICE_CHANGE_MASK_PARAMS)) return;
    pw_device_enum_params((struct pw_device *)((Object *)data)->proxy, 0, SPA_PARAM_Route, 0, UINT32_MAX, NULL);
}
static const struct pw_device_events device_events = {PW_VERSION_DEVICE_EVENTS, .info = device_info, .param = device_param};

static int default_changed(void *data, uint32_t subject, const char *key, const char *type, const char *value) {
    if (subject != 0) return 0;
    if (!key || !strcmp(key, "default.audio.sink")) set_text(&A.defaults[0], key ? value : NULL);
    if (!key || !strcmp(key, "default.audio.source")) set_text(&A.defaults[1], key ? value : NULL);
    return 0;
}
static const struct pw_metadata_events meta_events = {PW_VERSION_METADATA_EVENTS, .property = default_changed};

static int kind_of(const char *c) {
    if (!c) return 0;
    if (strstr(c, "Video")) return KIND_VIDEO;
    if (!strcmp(c, "Audio/Sink") || !strcmp(c, "Audio/Duplex")) return KIND_SINK;
    if (!strncmp(c, "Audio/Source", 12)) return KIND_SOURCE;
    if (!strcmp(c, "Stream/Output/Audio")) return KIND_STREAM;
    if (!strcmp(c, "Stream/Input/Audio")) return KIND_CAPTURE;
    return 0;
}

static void global(void *data, uint32_t id, uint32_t perms, const char *type, uint32_t version, const struct spa_dict *props) {
    const char *v;
    if (!props) return;
    if (!strcmp(type, PW_TYPE_INTERFACE_Metadata)) {
        if (A.meta || !(v = spa_dict_lookup(props, PW_KEY_METADATA_NAME)) || strcmp(v, "default")) return;
        A.meta = pw_registry_bind(A.registry, id, type, PW_VERSION_METADATA, 0);
        A.meta_id = id;
        if (A.meta) p_pw_proxy_add_object_listener(A.meta, &A.meta_hook, &meta_events, NULL);
        return;
    }
    v = spa_dict_lookup(props, PW_KEY_MEDIA_CLASS);
    int node = !strcmp(type, PW_TYPE_INTERFACE_Node), kind = node ? kind_of(v) : 0;
    if (!kind && !(v && !strcmp(type, PW_TYPE_INTERFACE_Device) && !strcmp(v, "Audio/Device"))) return;
    Object *o = calloc(1, sizeof *o);
    if (!o) return;
    o->n = (AudioNode){.id = id, .kind = kind};
    o->port = -1;
    o->proxy = pw_registry_bind(A.registry, id, type, node ? PW_VERSION_NODE : PW_VERSION_DEVICE, 0);
    if (!o->proxy) { free(o); return; }
    // In arrival order, so the lists do not jump around.
    Object **end = &A.objects;
    while (*end) end = &(*end)->next;
    *end = o;
    if (node) {
        uint32_t want = SPA_PARAM_Props;
        p_pw_proxy_add_object_listener(o->proxy, &o->hook, &node_events, o);
        if (kind != KIND_VIDEO) pw_node_subscribe_params((struct pw_node *)o->proxy, &want, 1);
    } else {
        p_pw_proxy_add_object_listener(o->proxy, &o->hook, &device_events, o);
    }
    A.dirty = 1;
}

static void drop(Object *o) {
    spa_hook_remove(&o->hook);
    p_pw_proxy_destroy(o->proxy);
    for (int i = 0; i < TEXTS; i++) free(o->text[i]);
    free(o);
}
static void drop_meta(void) {
    if (!A.meta) return;
    spa_hook_remove(&A.meta_hook);
    p_pw_proxy_destroy(A.meta);
    A.meta = NULL;
    for (int i = 0; i < 2; i++) set_text(&A.defaults[i], NULL);
}
static void global_remove(void *data, uint32_t id) {
    if (A.meta && A.meta_id == id) drop_meta();
    for (Object **at = &A.objects; *at; at = &(*at)->next) {
        if ((*at)->n.id != id) continue;
        Object *o = *at;
        *at = o->next;
        drop(o);
        A.dirty = 1;
        return;
    }
}
static const struct pw_registry_events registry_events = {PW_VERSION_REGISTRY_EVENTS, .global = global, .global_remove = global_remove};

// Two round trips: in the first the objects arrive, and in the second what was asked for each one.
static void core_done(void *data, uint32_t id, int seq) {
    if (id != PW_ID_CORE || A.rounds >= 2) return;
    if (++A.rounds < 2) pw_core_sync(A.core, PW_ID_CORE, 0);
}
static void core_error(void *data, uint32_t id, int seq, int res, const char *message) {
    if (id == PW_ID_CORE) A.broken = 1;
}
static const struct pw_core_events core_events = {PW_VERSION_CORE_EVENTS, .done = core_done, .error = core_error};

void bs_audio_close(void) {
    if (!A.loop) return;
    while (A.objects) {
        Object *o = A.objects;
        A.objects = o->next;
        drop(o);
    }
    drop_meta();
    if (A.registry) { spa_hook_remove(&A.registry_hook); p_pw_proxy_destroy((struct pw_proxy *)A.registry); }
    if (A.core) { spa_hook_remove(&A.core_hook); p_pw_core_disconnect(A.core); }
    if (A.context) p_pw_context_destroy(A.context);
    pw_loop_leave(A.loop);
    p_pw_loop_destroy(A.loop);
    void *lib = A.lib;
    memset(&A, 0, sizeof A);
    A.lib = lib;
}

// The descriptor to wait on, or -1 if there is no PipeWire.
int32_t bs_audio_open(void) {
    if (!A.lib) {
        void *lib = dlopen("libpipewire-0.3.so.0", RTLD_NOW | RTLD_LOCAL);
        if (!lib) return -1;
#define LOAD(f) if (!(p_##f = (__typeof__(p_##f))dlsym(lib, #f))) { dlclose(lib); return -1; }
        FUNCTIONS(LOAD)
        A.lib = lib;
        p_pw_init(NULL, NULL);
        p_pw_log_set_level(SPA_LOG_LEVEL_ERROR);
    }
    if (!(A.loop = p_pw_loop_new(NULL))) return -1;
    pw_loop_enter(A.loop);
    // Without the clients' config file, which would add modules and threads that are not used here.
    A.context = p_pw_context_new(A.loop, p_pw_properties_new(PW_KEY_CONFIG_NAME, "null", "context.num-data-loops", "0", NULL), 0);
    if (!A.context) goto fail;
    p_pw_context_load_module(A.context, "libpipewire-module-protocol-native", NULL, NULL);
    p_pw_context_load_module(A.context, "libpipewire-module-metadata", NULL, NULL);
    if (!(A.core = p_pw_context_connect(A.context, p_pw_properties_new(PW_KEY_APP_NAME, "bloodshell", NULL), 0))) goto fail;
    pw_core_add_listener(A.core, &A.core_hook, &core_events, NULL);
    if (!(A.registry = pw_core_get_registry(A.core, PW_VERSION_REGISTRY, 0))) goto fail;
    pw_registry_add_listener(A.registry, &A.registry_hook, &registry_events, NULL);
    pw_core_sync(A.core, PW_ID_CORE, 0);
    return pw_loop_get_fd(A.loop);
fail:
    bs_audio_close();
    return -1;
}

// 1 if there is something new to count, 0 if not, -1 if PipeWire went away.
int32_t bs_audio_pump(void) {
    if (!A.loop) return -1;
    while (!A.broken && pw_loop_iterate(A.loop, 0) > 0) {}
    if (A.broken) return -1;
    if (A.rounds < 2 || !A.dirty) return 0;
    A.dirty = 0;
    return 1;
}

static Object *node_at(int32_t i) {
    for (Object *o = A.objects; o; o = o->next) if (o->n.kind && i-- == 0) return o;
    return NULL;
}
int32_t bs_audio_node(int32_t i, AudioNode *out) {
    Object *o = node_at(i);
    if (!o) return 0;
    Level l = o->level;
    if (o->port >= 0 && o->port < 32)
        for (Object *d = A.objects; d; d = d->next)
            if (!d->n.kind && d->n.id == o->device && d->routes[o->port].known) l = d->routes[o->port];
    *out = o->n;
    out->volume = l.volume;
    out->muted = l.muted;
    return 1;
}
static int32_t give(const char *s, uint8_t *out, size_t cap) {
    size_t n = s ? strlen(s) : 0;
    if (n > cap) n = cap;
    if (n) memcpy(out, s, n);
    return (int32_t)n;
}
int32_t bs_audio_text(int32_t i, int32_t which, uint8_t *out, size_t cap) {
    Object *o = node_at(i);
    return o && which >= 0 && which < TEXTS ? give(o->text[which], out, cap) : 0;
}
// The default: 0 is the output and 1 the microphone. It comes as {"name":"..."}.
int32_t bs_audio_default(int32_t which, uint8_t *out, size_t cap) { return give(A.defaults[which & 1], out, cap); }
