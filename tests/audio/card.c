// A fake sound card for PipeWire: one output (Route) with its volume and its mute, like the ones in
// ALSA. It is used to test that the volume is read from the card and that wpctl changes it there.
#include <pipewire/impl.h>
#include <pipewire/pipewire.h>
#include <spa/monitor/device.h>
#include <spa/monitor/utils.h>
#include <spa/param/param.h>
#include <spa/param/props.h>
#include <spa/param/route.h>
#include <spa/param/audio/raw.h>
#include <spa/pod/builder.h>
#include <spa/pod/iter.h>
#include <spa/pod/parser.h>

static struct { struct spa_device device; struct spa_hook_list hooks; float volume[2]; bool mute; uint32_t flags; } P;
static struct spa_param_info params[] = {{SPA_PARAM_Route, SPA_PARAM_INFO_READWRITE}, {SPA_PARAM_EnumRoute, SPA_PARAM_INFO_READ}};

static void tell(void) {
    struct spa_dict_item items[] = {{PW_KEY_DEVICE_NAME, "card"}, {PW_KEY_MEDIA_CLASS, "Audio/Device"}, {PW_KEY_DEVICE_API, "test"}};
    struct spa_dict dict = SPA_DICT_INIT_ARRAY(items);
    struct spa_device_info info = SPA_DEVICE_INFO_INIT();
    info.change_mask = SPA_DEVICE_CHANGE_MASK_PROPS | SPA_DEVICE_CHANGE_MASK_PARAMS;
    info.props = &dict;
    info.params = params;
    info.n_params = 2;
    spa_device_emit_info(&P.hooks, &info);
}

static int add_listener(void *o, struct spa_hook *h, const struct spa_device_events *e, void *data) {
    struct spa_hook_list save;
    spa_hook_list_isolate(&P.hooks, &save, h, e, data);
    tell();
    spa_hook_list_join(&P.hooks, &save);
    return 0;
}
static int synchronize(void *o, int seq) { spa_device_emit_result(&P.hooks, seq, 0, 0, NULL); return 0; }

static int enum_params(void *o, int seq, uint32_t id, uint32_t start, uint32_t num, const struct spa_pod *filter) {
    uint8_t buf[1024];
    struct spa_pod_builder b = SPA_POD_BUILDER_INIT(buf, sizeof buf);
    struct spa_pod_frame f[2];
    if ((id != SPA_PARAM_Route && id != SPA_PARAM_EnumRoute) || start > 0) return 0;
    spa_pod_builder_push_object(&b, &f[0], SPA_TYPE_OBJECT_ParamRoute, id);
    spa_pod_builder_add(&b, SPA_PARAM_ROUTE_index, SPA_POD_Int(0), SPA_PARAM_ROUTE_direction, SPA_POD_Id(SPA_DIRECTION_OUTPUT),
                        SPA_PARAM_ROUTE_name, SPA_POD_String("speakers"), SPA_PARAM_ROUTE_available, SPA_POD_Id(SPA_PARAM_AVAILABILITY_yes),
                        SPA_PARAM_ROUTE_device, SPA_POD_Int(0), 0);
    if (id == SPA_PARAM_Route) {
        spa_pod_builder_prop(&b, SPA_PARAM_ROUTE_props, 0);
        spa_pod_builder_add_object(&b, SPA_TYPE_OBJECT_Props, id, SPA_PROP_mute, SPA_POD_Bool(P.mute),
                                   SPA_PROP_channelVolumes, SPA_POD_Array(sizeof(float), SPA_TYPE_Float, 2, P.volume));
    }
    struct spa_result_device_params r = {.id = id, .index = 0, .next = 1, .param = spa_pod_builder_pop(&b, &f[0])};
    spa_device_emit_result(&P.hooks, seq, 0, SPA_RESULT_TYPE_DEVICE_PARAMS, &r);
    return 0;
}

static int set_param(void *o, uint32_t id, uint32_t flags, const struct spa_pod *param) {
    struct spa_pod *props = NULL;
    const struct spa_pod_prop *p;
    if (id != SPA_PARAM_Route || !param) return 0;
    spa_pod_parse_object(param, SPA_TYPE_OBJECT_ParamRoute, NULL, SPA_PARAM_ROUTE_props, SPA_POD_OPT_Pod(&props));
    if (!props) return 0;
    SPA_POD_OBJECT_FOREACH((struct spa_pod_object *)props, p) {
        if (p->key == SPA_PROP_mute) spa_pod_get_bool(&p->value, &P.mute);
        // One value alone is for every channel: that is how WirePlumber gives its default volume.
        if (p->key == SPA_PROP_channelVolumes && spa_pod_copy_array(&p->value, SPA_TYPE_Float, P.volume, 2) == 1) P.volume[1] = P.volume[0];
    }
    params[0].flags ^= SPA_PARAM_INFO_SERIAL;  // says it changed
    tell();
    return 0;
}

static const struct spa_device_methods methods = {SPA_VERSION_DEVICE_METHODS, .add_listener = add_listener, .sync = synchronize,
                                                  .enum_params = enum_params, .set_param = set_param};

int main(int argc, char **argv) {
    pw_init(&argc, &argv);
    struct pw_main_loop *loop = pw_main_loop_new(NULL);
    struct pw_context *context = pw_context_new(pw_main_loop_get_loop(loop), NULL, 0);
    struct pw_core *core = pw_context_connect(context, NULL, 0);
    if (!core) return 1;
    P.volume[0] = P.volume[1] = 0.125f;  // 50% on the scale of the controls
    spa_hook_list_init(&P.hooks);
    P.device.iface = SPA_INTERFACE_INIT(SPA_TYPE_INTERFACE_Device, SPA_VERSION_DEVICE, &methods, &P);
    struct pw_properties *props = pw_properties_new(PW_KEY_DEVICE_NAME, "card", PW_KEY_MEDIA_CLASS, "Audio/Device", NULL);
    if (!pw_core_export(core, SPA_TYPE_INTERFACE_Device, &props->dict, &P.device, 0)) return 1;
    return pw_main_loop_run(loop);
}
