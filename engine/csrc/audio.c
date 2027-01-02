// Reads the audio nodes from PipeWire, their volume, who is connected to whom, and which one is the default.
// It also changes them, and listens to how loud something sounds. libpipewire is opened with dlopen the first time the
// config reads `audio`: without that the engine does not load it, and without PipeWire installed it starts anyway.
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <dlfcn.h>
#include <math.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <pipewire/pipewire.h>
#include <pipewire/impl.h>
#include <pipewire/extensions/metadata.h>
#include <spa/param/audio/format-utils.h>
#include <spa/param/audio/raw.h>
#include <spa/param/props.h>
#include <spa/param/route.h>
#include <spa/pod/iter.h>
#include <spa/pod/parser.h>

#include "plain.h"

#define FUNCTIONS(X) X(pw_init) X(pw_loop_new) X(pw_loop_destroy) X(pw_context_new) X(pw_context_destroy) \
    X(pw_context_load_module) X(pw_context_connect) X(pw_core_disconnect) X(pw_proxy_destroy) \
    X(pw_proxy_add_object_listener) X(pw_properties_new) X(pw_log_set_level) X(pw_stream_new) X(pw_stream_add_listener) \
    X(pw_stream_connect) X(pw_stream_dequeue_buffer) X(pw_stream_queue_buffer) X(pw_stream_destroy)
#define DECLARE(f) static __typeof__(f) *p_##f;
FUNCTIONS(DECLARE)

enum { KIND_SINK = 1, KIND_SOURCE, KIND_STREAM, KIND_CAPTURE, KIND_VIDEO };
enum { TEXT_NAME, TEXT_DESCRIPTION, TEXT_NICK, TEXT_APP, TEXT_TITLE, TEXT_ICON, TEXTS };
enum { CHANNELS = 8 };
typedef struct { uint32_t id; int32_t kind; float volume; int32_t muted, is_virtual; } AudioNode;

typedef struct Level { int32_t known, muted, count; float volume, each[CHANNELS]; } Level;
typedef struct Link { struct Link *next; uint32_t id, from, to; } Link;
// Somebody wants to know how loud a node sounds.
typedef struct Ear {
    struct Ear *next;
    uint32_t node;
    struct pw_stream *stream;
    struct spa_hook hook;
    // `idle`: how many times in a row the clock found that nothing had arrived.
    int32_t channels, fresh, idle;
    float peak[CHANNELS];
} Ear;
typedef struct Object {
    struct Object *next;
    AudioNode n;  // kind 0: a sound card, not a node
    char *text[TEXTS];
    uint32_t device;  // the node's card and its output on it
    int32_t port;
    Level level, routes[32];
    int32_t route_index[32];
    char serial[24];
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
    Link *links;
    // Another connection, with its thread for the sound, which exists only while somebody listens.
    struct pw_context *ear_context;
    struct pw_core *ear_core;
    Ear *ears;
    struct spa_source *ear_clock, *ear_event;
    /// Set by the sound callback when a non-zero peak arrives, and read in the loop.
    atomic_int ear_loud;
    atomic_int ear_disarmed;
    int ear_silent;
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
            l.count = n < CHANNELS ? (int32_t)n : CHANNELS;
            for (int32_t i = 0; i < l.count; i++) l.each[i] = cbrtf(v[i]);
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
    set_text(&o->text[TEXT_TITLE], spa_dict_lookup(d, PW_KEY_MEDIA_NAME));
    set_text(&o->text[TEXT_ICON], spa_dict_lookup(d, PW_KEY_APP_ICON_NAME));
    o->n.is_virtual = (v = spa_dict_lookup(d, PW_KEY_NODE_VIRTUAL)) && spa_atob(v);
    o->device = (v = spa_dict_lookup(d, PW_KEY_DEVICE_ID)) ? (uint32_t)(int)bs_strtol(v, NULL, 10) : SPA_ID_INVALID;
    o->port = (v = spa_dict_lookup(d, "card.profile.device")) ? (int)bs_strtol(v, NULL, 10) : -1;
}
static void node_param(void *data, int seq, uint32_t id, uint32_t index, uint32_t next, const struct spa_pod *param) {
    if (id == SPA_PARAM_Props) set_level(&((Object *)data)->level, parse_level(param));
}
static const struct pw_node_events node_events = {PW_VERSION_NODE_EVENTS, .info = node_info, .param = node_param};

// The volume of a card lives in its active output, not in the node.
static void device_param(void *data, int seq, uint32_t id, uint32_t index, uint32_t next, const struct spa_pod *param) {
    int32_t port = -1, route = 0;
    struct spa_pod *props = NULL;
    if (id != SPA_PARAM_Route || !param) return;
    if (spa_pod_parse_object(param, SPA_TYPE_OBJECT_ParamRoute, NULL, SPA_PARAM_ROUTE_index, SPA_POD_Int(&route),
                             SPA_PARAM_ROUTE_device, SPA_POD_Int(&port),
                             SPA_PARAM_ROUTE_props, SPA_POD_OPT_Pod(&props)) < 0) return;
    if (port < 0 || port >= 32) return;
    ((Object *)data)->route_index[port] = route;
    set_level(&((Object *)data)->routes[port], parse_level(props));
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
    if (!strcmp(type, PW_TYPE_INTERFACE_Link)) {
        const char *from = spa_dict_lookup(props, PW_KEY_LINK_OUTPUT_NODE), *to = spa_dict_lookup(props, PW_KEY_LINK_INPUT_NODE);
        Link *k = from && to ? calloc(1, sizeof *k) : NULL;
        if (!k) return;
        *k = (Link){A.links, id, (uint32_t)(int)bs_strtol(from, NULL, 10), (uint32_t)(int)bs_strtol(to, NULL, 10)};
        A.links = k;
        A.dirty = 1;
        return;
    }
    v = spa_dict_lookup(props, PW_KEY_MEDIA_CLASS);
    int node = !strcmp(type, PW_TYPE_INTERFACE_Node), kind = node ? kind_of(v) : 0;
    if (!kind && !(v && !strcmp(type, PW_TYPE_INTERFACE_Device) && !strcmp(v, "Audio/Device"))) return;
    Object *o = calloc(1, sizeof *o);
    if (!o) return;
    o->n = (AudioNode){.id = id, .kind = kind};
    o->port = -1;
    if ((v = spa_dict_lookup(props, PW_KEY_OBJECT_SERIAL))) snprintf(o->serial, sizeof o->serial, "%s", v);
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
    for (Link **at = &A.links; *at; at = &(*at)->next) {
        if ((*at)->id != id) continue;
        Link *k = *at;
        *at = k->next;
        free(k);
        A.dirty = 1;
        return;
    }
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

// -------------------------------------------------------------------- how loud it sounds

// It arrives in our own loop: the thread for the sound only leaves the samples ready.
static void ear_process(void *data) {
    Ear *e = data;
    struct pw_buffer *b;
    int loud = 0;
    while ((b = p_pw_stream_dequeue_buffer(e->stream))) {
        struct spa_data *d = &b->buffer->datas[0];
        const float *at = d->data ? SPA_PTROFF(d->data, d->chunk->offset, const float) : NULL;
        size_t n = at && e->channels ? d->chunk->size / sizeof(float) : 0;
        if (d->chunk->offset + (size_t)d->chunk->size > d->maxsize) n = 0;
        for (size_t i = 0; i < n; i++) {
            float v = fabsf(at[i]), *peak = &e->peak[i % (size_t)e->channels];
            if (v > *peak) *peak = v;
            if (v > 0.0f) loud = 1;
        }
        if (n) e->fresh = 1, e->idle = 0;
        p_pw_stream_queue_buffer(e->stream, b);
    }
    if (loud) {
        atomic_store(&A.ear_loud, 1);
        if (atomic_load(&A.ear_disarmed) && A.loop && A.ear_event) pw_loop_signal_event(A.loop, A.ear_event);
    }
}
static void ear_format(void *data, uint32_t id, const struct spa_pod *param) {
    struct spa_audio_info_raw info = {0};
    if (id != SPA_PARAM_Format || !param || spa_format_audio_raw_parse(param, &info) < 0) return;
    ((Ear *)data)->channels = info.channels <= CHANNELS ? (int32_t)info.channels : 0;
}
static const struct pw_stream_events ear_events = {PW_VERSION_STREAM_EVENTS, .param_changed = ear_format, .process = ear_process};

static void ear_arm(void) {
    if (!A.ear_clock || !atomic_load(&A.ear_disarmed)) return;
    struct timespec every = {0, 150000000};
    pw_loop_update_timer(A.loop, A.ear_clock, &every, &every, false);
    atomic_store(&A.ear_disarmed, 0);
    A.ear_silent = 0;
}
static void ear_disarm(void) {
    if (!A.ear_clock || atomic_load(&A.ear_disarmed)) return;
    pw_loop_update_timer(A.loop, A.ear_clock, NULL, NULL, false);
    atomic_store(&A.ear_disarmed, 1);
}
static void ear_wake(void *data, uint64_t count) {
    (void)data; (void)count;
    if (atomic_load(&A.ear_loud)) ear_arm();
}
// Something paused stops sending samples, without saying that it is silent: after a while without any, it is.
// Once every listener has been silent for two rounds, the timer sleeps until sound arrives again.
static void ear_tick(void *data, uint64_t times) {
    (void)data; (void)times;
    int heard = atomic_exchange(&A.ear_loud, 0) != 0;
    for (Ear *e = A.ears; e; e = e->next) if (e->idle < 2 && ++e->idle == 2) e->fresh = 1;
    if (heard) A.ear_silent = 0;
    else if (A.ear_silent < 2) A.ear_silent++;
    if (A.ear_silent >= 2 && A.ears) {
        ear_disarm();
        // Sound that arrived while disarming wakes the clock again.
        if (atomic_exchange(&A.ear_loud, 0)) ear_arm();
    }
}

void bs_audio_deafen(uint32_t node) {
    for (Ear **at = &A.ears; *at; at = &(*at)->next) {
        if ((*at)->node != node) continue;
        Ear *e = *at;
        *at = e->next;
        spa_hook_remove(&e->hook);
        p_pw_stream_destroy(e->stream);
        free(e);
        break;
    }
    if (A.ears) return;
    if (A.ear_clock) pw_loop_destroy_source(A.loop, A.ear_clock);
    if (A.ear_event) pw_loop_destroy_source(A.loop, A.ear_event);
    A.ear_clock = NULL;
    A.ear_event = NULL;
    atomic_store(&A.ear_disarmed, 0);
    atomic_store(&A.ear_loud, 0);
    A.ear_silent = 0;
    if (A.ear_core) p_pw_core_disconnect(A.ear_core);
    if (A.ear_context) p_pw_context_destroy(A.ear_context);
    A.ear_core = NULL;
    A.ear_context = NULL;
}
static Object *node_by_id(uint32_t id) {
    for (Object *o = A.objects; o; o = o->next) if (o->n.kind && o->n.id == id) return o;
    return NULL;
}
// 0 if it started. Listening twice to the same node is the same thing.
int32_t bs_audio_listen(uint32_t node) {
    for (Ear *e = A.ears; e; e = e->next) if (e->node == node) return 0;
    Object *o = node_by_id(node);
    if (!o || !A.loop) return -1;
    if (!A.ear_context && !(A.ear_context = p_pw_context_new(A.loop, NULL, 0))) return -1;
    if (!A.ear_core && !(A.ear_core = p_pw_context_connect(A.ear_context, NULL, 0))) goto fail;
    if (!A.ear_clock) {
        struct timespec every = {0, 150000000};
        if (!(A.ear_clock = pw_loop_add_timer(A.loop, ear_tick, NULL))) goto fail;
        pw_loop_update_timer(A.loop, A.ear_clock, &every, &every, false);
        if (!(A.ear_event = pw_loop_add_event(A.loop, ear_wake, NULL))) goto fail;
    }
    A.ear_silent = 0;
    if (atomic_load(&A.ear_disarmed)) ear_arm();
    Ear *e = calloc(1, sizeof *e);
    if (!e) goto fail;
    e->node = node;
    // It does not count as recording, so nobody shows the microphone as in use.
    struct pw_properties *props = p_pw_properties_new(PW_KEY_MEDIA_TYPE, "Audio", PW_KEY_MEDIA_CATEGORY, "Monitor", PW_KEY_NODE_NAME, "bloodshell-level",
        PW_KEY_APP_NAME, "bloodshell", PW_KEY_STREAM_MONITOR, "true", PW_KEY_NODE_DONT_RECONNECT, "true", PW_KEY_TARGET_OBJECT, o->serial,
        PW_KEY_STREAM_CAPTURE_SINK, o->n.kind == KIND_SINK ? "true" : "false", PW_KEY_NODE_LATENCY, "1024/48000", NULL);
    if (!(e->stream = p_pw_stream_new(A.ear_core, "level", props))) { free(e); goto fail; }
    p_pw_stream_add_listener(e->stream, &e->hook, &ear_events, e);
    e->next = A.ears;
    A.ears = e;
    uint8_t space[512];
    struct spa_pod_builder b = SPA_POD_BUILDER_INIT(space, sizeof space);
    struct spa_audio_info_raw want = SPA_AUDIO_INFO_RAW_INIT(.format = SPA_AUDIO_FORMAT_F32);
    const struct spa_pod *params[1] = {spa_format_audio_raw_build(&b, SPA_PARAM_EnumFormat, &want)};
    if (p_pw_stream_connect(e->stream, PW_DIRECTION_INPUT, PW_ID_ANY, PW_STREAM_FLAG_AUTOCONNECT | PW_STREAM_FLAG_MAP_BUFFERS, params, 1) < 0) {
        bs_audio_deafen(node);
        return -1;
    }
    return 0;
fail:
    bs_audio_deafen(0);
    return -1;
}
// The loudest of each channel since the last time, from 0 to 1. How many there are; 0 if nothing new, -1 if the node left.
int32_t bs_audio_peaks(uint32_t node, float *out, size_t cap) {
    if (!node_by_id(node)) return -1;
    for (Ear *e = A.ears; e; e = e->next) {
        if (e->node != node || !e->fresh || cap < CHANNELS) continue;
        memcpy(out, e->peak, sizeof e->peak);
        memset(e->peak, 0, sizeof e->peak);
        e->fresh = 0;
        return e->channels;
    }
    return 0;
}

void bs_audio_close(void) {
    if (!A.loop) return;
    while (A.ears) bs_audio_deafen(A.ears->node);
    while (A.links) {
        Link *k = A.links;
        A.links = k->next;
        free(k);
    }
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

// Where the volume of a node is: on the output of its card, if it has one, and otherwise on itself.
static Object *card_of(const Object *o) {
    if (o->port >= 0 && o->port < 32)
        for (Object *d = A.objects; d; d = d->next) if (!d->n.kind && d->n.id == o->device && d->routes[o->port].known) return d;
    return NULL;
}
static Level level_of(const Object *o) {
    Object *d = card_of(o);
    return d ? d->routes[o->port] : o->level;
}

static Object *node_at(int32_t i) {
    for (Object *o = A.objects; o; o = o->next) if (o->n.kind && i-- == 0) return o;
    return NULL;
}
int32_t bs_audio_node(int32_t i, AudioNode *out) {
    Object *o = node_at(i);
    if (!o) return 0;
    Level l = level_of(o);
    *out = o->n;
    out->volume = l.volume;
    out->muted = l.muted;
    return 1;
}
// The volume of each channel, on the scale of the controls. How many there are.
int32_t bs_audio_channels(int32_t i, float *out, size_t cap) {
    Object *o = node_at(i);
    if (!o || cap < CHANNELS) return 0;
    Level l = level_of(o);
    memcpy(out, l.each, sizeof l.each);
    return l.count;
}
// Volumes on the scale of the controls (none if `n` is 0) and the mute (-1 to leave it). 0 if it was asked.
static int32_t change(Object *o, const float *volumes, size_t n, int32_t mute) {
    float raw[CHANNELS];
    for (size_t i = 0; i < n; i++) raw[i] = volumes[i] * volumes[i] * volumes[i];
    uint8_t space[1024];
    struct spa_pod_builder b = SPA_POD_BUILDER_INIT(space, sizeof space);
    struct spa_pod_frame whole, props;
    Object *card = card_of(o);
    if (card) {
        spa_pod_builder_push_object(&b, &whole, SPA_TYPE_OBJECT_ParamRoute, SPA_PARAM_Route);
        spa_pod_builder_add(&b, SPA_PARAM_ROUTE_index, SPA_POD_Int(card->route_index[o->port]), SPA_PARAM_ROUTE_device, SPA_POD_Int(o->port), 0);
        spa_pod_builder_prop(&b, SPA_PARAM_ROUTE_props, 0);
    }
    spa_pod_builder_push_object(&b, &props, SPA_TYPE_OBJECT_Props, SPA_PARAM_Props);
    if (n) spa_pod_builder_add(&b, SPA_PROP_channelVolumes, SPA_POD_Array(sizeof(float), SPA_TYPE_Float, (uint32_t)n, raw), 0);
    if (mute >= 0) spa_pod_builder_add(&b, SPA_PROP_mute, SPA_POD_Bool(mute != 0), 0);
    struct spa_pod *pod = spa_pod_builder_pop(&b, &props);
    if (!card) return pod && pw_node_set_param((struct pw_node *)o->proxy, SPA_PARAM_Props, 0, pod) >= 0 ? 0 : -1;
    // So that the card keeps it for the next time.
    spa_pod_builder_add(&b, SPA_PARAM_ROUTE_save, SPA_POD_Bool(true), 0);
    pod = spa_pod_builder_pop(&b, &whole);
    return pod && pw_device_set_param((struct pw_device *)card->proxy, SPA_PARAM_Route, 0, pod) >= 0 ? 0 : -1;
}
// There must be as many as it has.
int32_t bs_audio_set_channels(uint32_t id, const float *volumes, size_t n) {
    Object *o = node_by_id(id);
    return o && n && n <= CHANNELS && (int32_t)n == level_of(o).count ? change(o, volumes, n, -1) : -1;
}
// Each channel keeps its part, so the balance is not lost.
int32_t bs_audio_set_volume(uint32_t id, float volume) {
    Object *o = node_by_id(id);
    Level l = o ? level_of(o) : (Level){0};
    if (!l.count) return -1;
    for (int32_t i = 0; i < l.count; i++) l.each[i] = l.volume > 0.001f ? l.each[i] / l.volume * volume : volume;
    return change(o, l.each, (size_t)l.count, -1);
}
int32_t bs_audio_set_muted(uint32_t id, int32_t on) {
    Object *o = node_by_id(id);
    return o ? change(o, NULL, 0, on != 0) : -1;
}
// The session manager reads what the user prefers from here, remembers it and moves the sound.
int32_t bs_audio_set_default(uint32_t id) {
    Object *o = node_by_id(id);
    if (!o || !A.meta || !o->text[TEXT_NAME] || o->n.kind > KIND_SOURCE || strpbrk(o->text[TEXT_NAME], "\"\\")) return -1;
    char value[600];
    if (snprintf(value, sizeof value, "{\"name\":\"%s\"}", o->text[TEXT_NAME]) >= (int)sizeof value) return -1;
    const char *key = o->n.kind == KIND_SINK ? "default.configured.audio.sink" : "default.configured.audio.source";
    return pw_metadata_set_property((struct pw_metadata *)A.meta, 0, key, "Spa:String:JSON", value) >= 0 ? 0 : -1;
}
// The `k`-th different node that node number `i` is connected to, or 0.
uint32_t bs_audio_link(int32_t i, int32_t k) {
    Object *o = node_at(i);
    for (Link *a = A.links; o && a; a = a->next) {
        uint32_t other = a->from == o->n.id ? a->to : a->to == o->n.id ? a->from : 0;
        // One link per channel: only the first of each pair counts.
        for (Link *b = A.links; other && b != a; b = b->next) if (b->from == a->from && b->to == a->to) other = 0;
        if (other && node_by_id(other) && k-- == 0) return other;
    }
    return 0;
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
