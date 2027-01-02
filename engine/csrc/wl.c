// Thin layer over libwayland. It turns the callbacks into a queue of flat events that
// Blood reads with bs_wl_next. It decides nothing: sizes, damage and when to draw belong to Blood.
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <errno.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#include <wayland-client.h>
#include <xkbcommon/xkbcommon-compose.h>
#include <xkbcommon/xkbcommon.h>

#include "gen/cursor-shape-v1.h"
#include "gen/ext-session-lock-v1.h"
#include "gen/fractional-scale-v1.h"
#include "gen/hyprland-focus-grab-v1.h"
#include "gen/hyprland-surface-v1.h"
#include "gen/idle-inhibit-unstable-v1.h"
#include "gen/viewporter.h"
#include "gen/alpha-modifier-v1.h"
#include "gen/ext-background-effect-v1.h"
#include "gen/wlr-layer-shell-unstable-v1.h"
#include "gen/keyboard-shortcuts-inhibit-unstable-v1.h"
#include "gen/xdg-decoration-unstable-v1.h"
#include "gen/xdg-output-unstable-v1.h"
#include "gen/xdg-shell.h"
#include "wl.h"

enum {
    EV_OUTPUT = 1,     // id, a=width, b=height (logical), c=whole scale, text=name
    EV_OUTPUT_GONE,    // id
    EV_CONFIGURE,      // id=surface, a=width, b=height (logical), c=state of a normal window, d=y of a menu from its parent
    EV_CLOSED,         // id=surface
    EV_SCALE,          // id=surface, a=scale*120
    EV_FRAME,          // id=surface, a=milliseconds
    EV_RELEASE,        // id=buffer
    EV_POINTER_ENTER,  // id=surface, x, y
    EV_POINTER_LEAVE,  // id=surface
    EV_POINTER_MOVE,   // x, y
    EV_BUTTON,         // a=button, b=1 pressed
    EV_SCROLL,         // x, y (wheel steps; positive downwards)
    EV_KEY,            // a=keysym, b=1 pressed, c=modifiers, text=utf8
    EV_KEY_FOCUS,      // id=surface, b=1 enters
    EV_REPEAT_INFO,    // a=per second, b=delay in ms
    EV_GRAB_CLEARED,
    // From 17 on they belong to the services: they are in wl.h.
};

typedef struct {
    uint32_t kind, id;
    int32_t a, b, c, d;
    double x, y;
} Event;

typedef struct { Event ev; char text[64]; } Slot;

#define QUEUE 512
static Slot queue[QUEUE];
static uint32_t q_head, q_tail;
static Slot current;

static Slot *push(uint32_t kind, uint32_t id) {
    if (q_tail - q_head == QUEUE) {
        // It does not fill up: Blood empties the queue on every turn. If it does, do not lose the descriptor.
        Slot *old = &queue[q_tail % QUEUE];
        if (old->ev.kind == EV_CLIPBOARD_SEND && old->ev.a >= 0) close(old->ev.a);
        q_head++;
    }
    Slot *s = &queue[q_tail++ % QUEUE];
    memset(s, 0, sizeof *s);
    s->ev.kind = kind;
    s->ev.id = id;
    return s;
}

#define MAX_OUTPUTS 16
#define MAX_SURFACES 64
#define MAX_BUFFERS 192

typedef struct {
    struct wl_output *out;
    struct zxdg_output_v1 *logical;
    int32_t x, y, lw, lh;  // logical
    uint32_t name;
    int32_t w, h, scale, transform, refresh;
    char label[64], make[64], model[64], desc[128];
} Output;
typedef struct {
    struct wl_surface *surf;
    struct zwlr_layer_surface_v1 *layer;
    struct xdg_surface *xdg;
    struct xdg_popup *popup;
    struct xdg_toplevel *top;
    struct zxdg_toplevel_decoration_v1 *border;
    struct zwp_keyboard_shortcuts_inhibitor_v1 *shortcuts;
    int32_t state;  // of a normal window: 1 focused, 2 maximized, 4 full screen
    int32_t out;    // output id it is on, for integer scaling without fractional-scale
    struct wp_viewport *viewport;
    struct wp_fractional_scale_v1 *frac;
    struct wl_callback *frame;
    struct zwp_idle_inhibitor_v1 *inhibit;
    struct ext_background_effect_surface_v1 *effect;
    struct hyprland_surface_v1 *fade;
    struct wp_alpha_modifier_surface_v1 *alpha;
    struct ext_session_lock_surface_v1 *lock;
    int32_t pw, ph, py;
} Surface;
typedef struct { struct wl_buffer *buf; uint32_t *px; size_t len; int32_t w, h; int busy; } Buffer;

static struct wl_display *dpy;
static struct wl_registry *registry;
static struct wl_compositor *compositor;
static struct wl_shm *shm;
static struct wl_seat *seat;
static struct wl_pointer *pointer;
static struct wl_keyboard *keyboard;
static struct wl_touch *touch;
static struct zwlr_layer_shell_v1 *layer_shell;
static struct xdg_wm_base *wm_base;
static struct zxdg_decoration_manager_v1 *border_mgr;
static struct zwp_keyboard_shortcuts_inhibit_manager_v1 *shortcuts_mgr;
static struct zxdg_output_manager_v1 *output_mgr;
static struct wp_viewporter *viewporter;
static struct wp_fractional_scale_manager_v1 *frac_mgr;
static struct wp_cursor_shape_manager_v1 *cursor_mgr;
static struct wp_cursor_shape_device_v1 *cursor_dev;
static struct zwp_idle_inhibit_manager_v1 *inhibit_mgr;
static struct hyprland_focus_grab_manager_v1 *grab_mgr;
static struct ext_background_effect_manager_v1 *effect_mgr;
static uint32_t fade_name, alpha_name;  // of the globals: they are bound with the first window that asks for it
static struct hyprland_focus_grab_v1 *grab;
static struct ext_session_lock_manager_v1 *lock_mgr;
static struct ext_session_lock_v1 *lock;
static int lock_held;  // the compositor confirmed the lock
static uint32_t pointer_serial, input_serial;
uint32_t bs_buf_new(int32_t w, int32_t h);
void bs_buf_free(uint32_t id);
static Output outputs[MAX_OUTPUTS];
static Surface surfaces[MAX_SURFACES];
static Buffer buffers[MAX_BUFFERS];
static struct xkb_context *xkb;
static struct xkb_keymap *keymap;
static struct xkb_state *xkb_state;
static struct xkb_compose_state *compose;
// Indices in the current keymap, so a key does not search for its modifier by name.
static const char *const mod_names[4] = {XKB_MOD_NAME_SHIFT, XKB_MOD_NAME_CTRL, XKB_MOD_NAME_ALT, XKB_MOD_NAME_LOGO};
static xkb_mod_index_t mod_idx[4] = {XKB_MOD_INVALID, XKB_MOD_INVALID, XKB_MOD_INVALID, XKB_MOD_INVALID};
static xkb_mod_index_t mod_caps = XKB_MOD_INVALID;
static int compose_tried;

// Where the pointer and the keyboard are, and where and when the last click or key was.
static uint32_t pointer_on, keyboard_on, input_on;
static time_t input_at;
static time_t seconds(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec; }
static void touched(uint32_t serial, uint32_t on) { input_serial = serial; input_on = on; input_at = seconds(); }

static uint32_t surface_id(struct wl_surface *s) {
    if (!s) return 0;
    for (uint32_t i = 1; i < MAX_SURFACES; i++) if (surfaces[i].surf == s) return i;
    return 0;
}

// --- monitors ---
static void out_geometry(void *d, struct wl_output *o, int32_t x, int32_t y, int32_t pw, int32_t ph,
                         int32_t sp, const char *mk, const char *md, int32_t t) {
    Output *out = d;
    out->transform = t;
    if (!out->logical) { out->x = x; out->y = y; }
    strncpy(out->make, mk, sizeof out->make - 1);
    strncpy(out->model, md, sizeof out->model - 1);
}
static void out_mode(void *d, struct wl_output *o, uint32_t flags, int32_t w, int32_t h, int32_t r) {
    if (flags & WL_OUTPUT_MODE_CURRENT) { ((Output *)d)->w = w; ((Output *)d)->h = h; ((Output *)d)->refresh = r; }
}
static void out_done(void *d, struct wl_output *wo) {
    Output *o = d;
    if (output_mgr && !o->lw) return;  // the logical size is missing: it comes with another event
    Slot *s = push(EV_OUTPUT, (uint32_t)(o - outputs));
    s->ev.a = o->lw ? o->lw : o->w / o->scale; s->ev.b = o->lh ? o->lh : o->h / o->scale; s->ev.c = o->scale;
    memcpy(s->text, o->label, sizeof s->text);
}
static void out_scale(void *d, struct wl_output *o, int32_t f) {
    Output *out = d;
    out->scale = f;
    if (viewporter && !frac_mgr) {
        uint32_t at = (uint32_t)(out - outputs);
        for (uint32_t i = 1; i < MAX_SURFACES; i++)
            if (surfaces[i].surf && surfaces[i].out == (int32_t)at) push(EV_SCALE, i)->ev.a = f * 120;
    }
}
static void out_name(void *d, struct wl_output *o, const char *n) { strncpy(((Output *)d)->label, n, 63); }
static void out_desc(void *d, struct wl_output *o, const char *n) { strncpy(((Output *)d)->desc, n, sizeof(((Output *)d)->desc) - 1); }
static const struct wl_output_listener output_listener = {out_geometry, out_mode, out_done, out_scale, out_name, out_desc};

static void logical_position(void *d, struct zxdg_output_v1 *o, int32_t x, int32_t y) { ((Output *)d)->x = x; ((Output *)d)->y = y; }
static void logical_size(void *d, struct zxdg_output_v1 *o, int32_t w, int32_t h) { ((Output *)d)->lw = w; ((Output *)d)->lh = h; }
static void logical_done(void *d, struct zxdg_output_v1 *o) {}
static void logical_name(void *d, struct zxdg_output_v1 *o, const char *n) {}
static const struct zxdg_output_v1_listener logical_listener = {
    logical_position, logical_size, logical_done, logical_name, logical_name};
static void watch_logical(Output *o) {
    if (!output_mgr || !o->out || o->logical) return;
    o->logical = zxdg_output_manager_v1_get_xdg_output(output_mgr, o->out);
    zxdg_output_v1_add_listener(o->logical, &logical_listener, o);
}

// Position, hertz times 1000 and size in pixels, as it is mounted. Without that output it writes nothing.
void bs_output_info(uint32_t id, int32_t *out, size_t n) {
    if (id >= MAX_OUTPUTS || !outputs[id].out || n < 5) return;
    Output *o = &outputs[id];
    int turned = o->transform & 1;
    out[0] = o->x; out[1] = o->y; out[2] = o->refresh;
    out[3] = turned ? o->h : o->w; out[4] = turned ? o->w : o->h;
}
// `which`: 0 maker, 1 model, 2 description. Length of the text.
int32_t bs_output_text(uint32_t id, int32_t which, uint8_t *out, size_t cap) {
    if (id >= MAX_OUTPUTS || !outputs[id].out) return 0;
    const char *t = which == 0 ? outputs[id].make : which == 1 ? outputs[id].model : outputs[id].desc;
    size_t n = strlen(t);
    if (n > cap) n = cap;
    memcpy(out, t, n);
    return (int32_t)n;
}

// --- click outside the menus, without Hyprland's grab ---
// A transparent one-pixel surface, stretched, per output. It goes on the bar's layer: menus
// are drawn above it, and with an exclusive zone of 0 the compositor places it without covering the bars.
typedef struct { struct wl_surface *surf; struct zwlr_layer_surface_v1 *layer; struct wp_viewport *viewport; } Outside;
static Outside outside[MAX_OUTPUTS];
static uint32_t outside_buf;
static int outside_layer = -1, over_outside;
static void outside_drop(Outside *o) {
    if (!o->surf) return;
    zwlr_layer_surface_v1_destroy(o->layer);
    wp_viewport_destroy(o->viewport);
    wl_surface_destroy(o->surf);
    memset(o, 0, sizeof *o);
}
static void outside_configure(void *d, struct zwlr_layer_surface_v1 *l, uint32_t serial, uint32_t w, uint32_t h) {
    Outside *o = d;
    zwlr_layer_surface_v1_ack_configure(l, serial);
    if (!w || !h) return;
    wp_viewport_set_destination(o->viewport, (int32_t)w, (int32_t)h);
    wl_surface_attach(o->surf, buffers[outside_buf].buf, 0, 0);
    wl_surface_damage_buffer(o->surf, 0, 0, 1, 1);
    wl_surface_commit(o->surf);
}
static void outside_release(void) {
    if (!outside_buf) return;
    bs_buf_free(outside_buf);
    outside_buf = 0;
}
static void outside_closed(void *d, struct zwlr_layer_surface_v1 *l) {
    outside_drop(d);
    for (int i = 1; i < MAX_OUTPUTS; i++) if (outside[i].surf) return;
    outside_release();
}
static const struct zwlr_layer_surface_v1_listener outside_listener = {outside_configure, outside_closed};
// With `layer` from 0 to 3 it starts waiting for a click outside; with -1 it stops.
void bs_outside(int32_t layer) {
    if (layer == outside_layer) return;
    for (int i = 1; i < MAX_OUTPUTS; i++) outside_drop(&outside[i]);
    if (layer < 0) outside_release();
    outside_layer = layer;
    over_outside = 0;
    if (layer < 0 || !viewporter) return;
    if (!outside_buf) outside_buf = bs_buf_new(1, 1);
    if (!outside_buf) return;
    for (int i = 1; i < MAX_OUTPUTS; i++) if (outputs[i].out) {
        Outside *o = &outside[i];
        o->surf = wl_compositor_create_surface(compositor);
        o->viewport = wp_viewporter_get_viewport(viewporter, o->surf);
        o->layer = zwlr_layer_shell_v1_get_layer_surface(layer_shell, o->surf, outputs[i].out, (uint32_t)layer, "bloodshell:outside");
        zwlr_layer_surface_v1_add_listener(o->layer, &outside_listener, o);
        zwlr_layer_surface_v1_set_anchor(o->layer, 15);
        wl_surface_commit(o->surf);
    }
}

// --- pointer ---
static double scroll_x, scroll_y;
static int scroll_discrete;
static void p_enter(void *d, struct wl_pointer *p, uint32_t serial, struct wl_surface *s, wl_fixed_t x, wl_fixed_t y) {
    pointer_serial = serial;
    over_outside = 0;
    for (int i = 1; i < MAX_OUTPUTS; i++) if (s && outside[i].surf == s) over_outside = 1;
    if (over_outside && cursor_dev) wp_cursor_shape_device_v1_set_shape(cursor_dev, serial, WP_CURSOR_SHAPE_DEVICE_V1_SHAPE_DEFAULT);
    pointer_on = surface_id(s);
    Slot *e = push(EV_POINTER_ENTER, pointer_on);
    e->ev.x = wl_fixed_to_double(x); e->ev.y = wl_fixed_to_double(y);
}
static void p_leave(void *d, struct wl_pointer *p, uint32_t serial, struct wl_surface *s) { push(EV_POINTER_LEAVE, surface_id(s)); }
static void p_motion(void *d, struct wl_pointer *p, uint32_t t, wl_fixed_t x, wl_fixed_t y) {
    Slot *last = q_tail != q_head ? &queue[(q_tail - 1) % QUEUE] : NULL;
    Slot *e = last && last->ev.kind == EV_POINTER_MOVE ? last : push(EV_POINTER_MOVE, 0);
    e->ev.x = wl_fixed_to_double(x); e->ev.y = wl_fixed_to_double(y);
}
static void p_button(void *d, struct wl_pointer *p, uint32_t serial, uint32_t t, uint32_t b, uint32_t st) {
    touched(serial, pointer_on);
    if (over_outside && st == WL_POINTER_BUTTON_STATE_PRESSED) push(EV_GRAB_CLEARED, 0);
    Slot *e = push(EV_BUTTON, 0);
    e->ev.a = (int32_t)b; e->ev.b = st == WL_POINTER_BUTTON_STATE_PRESSED;
}
static void p_axis(void *d, struct wl_pointer *p, uint32_t t, uint32_t axis, wl_fixed_t v) {
    if (scroll_discrete) return;
    double steps = wl_fixed_to_double(v) / 15.0;
    if (axis == WL_POINTER_AXIS_VERTICAL_SCROLL) scroll_y += steps; else scroll_x += steps;
}
static void p_frame(void *d, struct wl_pointer *p) {
    if (scroll_x != 0 || scroll_y != 0) {
        Slot *e = push(EV_SCROLL, 0);
        e->ev.x = scroll_x; e->ev.y = scroll_y;
    }
    scroll_x = scroll_y = 0; scroll_discrete = 0;
}
static void p_source(void *d, struct wl_pointer *p, uint32_t s) {}
static void p_stop(void *d, struct wl_pointer *p, uint32_t t, uint32_t a) {}
static void p_discrete(void *d, struct wl_pointer *p, uint32_t axis, int32_t n) {}
static void p_value120(void *d, struct wl_pointer *p, uint32_t axis, int32_t v) {
    if (!scroll_discrete) { scroll_x = scroll_y = 0; scroll_discrete = 1; }
    if (axis == WL_POINTER_AXIS_VERTICAL_SCROLL) scroll_y += v / 120.0; else scroll_x += v / 120.0;
}
static void p_direction(void *d, struct wl_pointer *p, uint32_t axis, uint32_t dir) {}
static const struct wl_pointer_listener pointer_listener = {
    p_enter, p_leave, p_motion, p_button, p_axis, p_frame, p_source, p_stop, p_discrete, p_value120, p_direction};

// --- touch screen ---
// Only the first finger: what it means belongs to Blood.
static int32_t finger = -1;
static uint32_t finger_on;
static Slot *finger_event(int32_t what) {
    Slot *e = push(EV_TOUCH, finger_on);
    e->ev.a = what;
    return e;
}
static void t_down(void *d, struct wl_touch *t, uint32_t serial, uint32_t time, struct wl_surface *s, int32_t id, wl_fixed_t x, wl_fixed_t y) {
    if (finger >= 0) return;
    for (int i = 1; i < MAX_OUTPUTS; i++) if (s && outside[i].surf == s) { push(EV_GRAB_CLEARED, 0); return; }
    finger = id;
    finger_on = surface_id(s);
    touched(serial, finger_on);
    Slot *e = finger_event(0);
    e->ev.x = wl_fixed_to_double(x); e->ev.y = wl_fixed_to_double(y);
}
static void t_up(void *d, struct wl_touch *t, uint32_t serial, uint32_t time, int32_t id) {
    if (id != finger) return;
    touched(serial, finger_on);
    finger_event(2);
    finger = -1;
}
static void t_motion(void *d, struct wl_touch *t, uint32_t time, int32_t id, wl_fixed_t x, wl_fixed_t y) {
    if (id != finger) return;
    Slot *last = q_tail != q_head ? &queue[(q_tail - 1) % QUEUE] : NULL;
    Slot *e = last && last->ev.kind == EV_TOUCH && last->ev.a == 1 ? last : finger_event(1);
    e->ev.x = wl_fixed_to_double(x); e->ev.y = wl_fixed_to_double(y);
}
static void t_frame(void *d, struct wl_touch *t) {}
static void t_cancel(void *d, struct wl_touch *t) {
    if (finger >= 0) finger_event(3);
    finger = -1;
}
static void t_shape(void *d, struct wl_touch *t, int32_t id, wl_fixed_t major, wl_fixed_t minor) {}
static void t_orientation(void *d, struct wl_touch *t, int32_t id, wl_fixed_t angle) {}
static const struct wl_touch_listener touch_listener = {t_down, t_up, t_motion, t_frame, t_cancel, t_shape, t_orientation};

// --- keyboard ---
static void k_keymap(void *d, struct wl_keyboard *k, uint32_t fmt, int32_t fd, uint32_t size) {
    char *map = mmap(NULL, size, PROT_READ, MAP_PRIVATE, fd, 0);
    close(fd);
    if (map == MAP_FAILED) return;
    if (!xkb) xkb = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
    struct xkb_keymap *km = xkb_keymap_new_from_string(xkb, map, XKB_KEYMAP_FORMAT_TEXT_V1, 0);
    munmap(map, size);
    if (!km) return;
    if (xkb_state) xkb_state_unref(xkb_state);
    if (keymap) xkb_keymap_unref(keymap);
    keymap = km;
    xkb_state = xkb_state_new(km);
    for (int i = 0; i < 4; i++) mod_idx[i] = xkb_keymap_mod_get_index(km, mod_names[i]);
    mod_caps = xkb_keymap_mod_get_index(km, XKB_MOD_NAME_CAPS);
}
static void k_enter(void *d, struct wl_keyboard *k, uint32_t serial, struct wl_surface *s, struct wl_array *a) {
    if (compose) xkb_compose_state_reset(compose);
    keyboard_on = surface_id(s);
    push(EV_KEY_FOCUS, keyboard_on)->ev.b = 1;
}
static void k_leave(void *d, struct wl_keyboard *k, uint32_t serial, struct wl_surface *s) {
    push(EV_KEY_FOCUS, surface_id(s));
    keyboard_on = 0;
}
// Dead keys («´» then «a») and Compose. The table is loaded with the first one: it weighs about 1 MB and
// is never used on many keyboards. Returns 0 if the key is waiting for the next one.
static int compose_key(xkb_keysym_t *sym, char *text, size_t cap) {
    int dead = (*sym >= 0xfe50 && *sym <= 0xfe93) || *sym == XKB_KEY_Multi_key;
    if (!compose) {
        if (!dead || compose_tried) return 1;
        compose_tried = 1;
        const char *names[] = {getenv("LC_ALL"), getenv("LC_CTYPE"), getenv("LANG"), "en_US.UTF-8"};
        struct xkb_compose_table *t = NULL;
        for (int i = 0; i < 4 && !t; i++)
            if (names[i] && names[i][0] && strstr(names[i], "UTF-8")) t = xkb_compose_table_new_from_locale(xkb, names[i], 0);
        if (!t) t = xkb_compose_table_new_from_locale(xkb, "en_US.UTF-8", 0);
        if (!t) return 1;
        compose = xkb_compose_state_new(t, 0);
        xkb_compose_table_unref(t);
        if (!compose) return 1;
    }
    if (xkb_compose_state_feed(compose, *sym) == XKB_COMPOSE_FEED_IGNORED) return 1;
    switch (xkb_compose_state_get_status(compose)) {
    case XKB_COMPOSE_COMPOSING: return 0;
    case XKB_COMPOSE_CANCELLED: xkb_compose_state_reset(compose); return 0;
    case XKB_COMPOSE_COMPOSED:
        *sym = xkb_compose_state_get_one_sym(compose);
        xkb_compose_state_get_utf8(compose, text, cap);
        xkb_compose_state_reset(compose);
        return 1;
    default: return 1;
    }
}
static void k_key(void *d, struct wl_keyboard *k, uint32_t serial, uint32_t t, uint32_t key, uint32_t st) {
    touched(serial, keyboard_on);
    if (!xkb_state) return;
    xkb_keysym_t sym = xkb_state_key_get_one_sym(xkb_state, key + 8);
    char text[sizeof(((Slot *)0)->text)] = "";
    xkb_state_key_get_utf8(xkb_state, key + 8, text, sizeof text);
    if (st == WL_KEYBOARD_KEY_STATE_PRESSED && !compose_key(&sym, text, sizeof text)) return;
    Slot *e = push(EV_KEY, 0);
    e->ev.a = (int32_t)sym;
    e->ev.x = key;  // on release it can have a different name: because of an accent or Shift
    e->ev.b = st == WL_KEYBOARD_KEY_STATE_PRESSED;
    if (st == WL_KEYBOARD_KEY_STATE_PRESSED) e->ev.d = xkb_keymap_key_repeats(keymap, key + 8);
    for (int i = 0; i < 4; i++)
        if (mod_idx[i] != XKB_MOD_INVALID && xkb_state_mod_index_is_active(xkb_state, mod_idx[i], XKB_STATE_MODS_EFFECTIVE) > 0) e->ev.c |= 1 << i;
    memcpy(e->text, text, sizeof text);
    explicit_bzero(text, sizeof text);
}
static int caps_lock;
static void k_mods(void *d, struct wl_keyboard *k, uint32_t s, uint32_t dep, uint32_t lat, uint32_t lock, uint32_t grp) {
    if (!xkb_state) return;
    xkb_state_update_mask(xkb_state, dep, lat, lock, 0, 0, grp);
    int caps = mod_caps != XKB_MOD_INVALID && xkb_state_mod_index_is_active(xkb_state, mod_caps, XKB_STATE_MODS_LOCKED) > 0;
    if (caps != caps_lock) {
        caps_lock = caps;
        push(EV_MODS, 0)->ev.a = caps;
    }
}
int32_t bs_wl_caps_lock(void) { return caps_lock; }
void bs_wl_compose_reset(void) { if (compose) xkb_compose_state_reset(compose); }
static void k_repeat(void *d, struct wl_keyboard *k, int32_t rate, int32_t delay) {
    Slot *e = push(EV_REPEAT_INFO, 0);
    e->ev.a = rate; e->ev.b = delay;
}
static const struct wl_keyboard_listener keyboard_listener = {k_keymap, k_enter, k_leave, k_key, k_mods, k_repeat};

static int want_keyboard, has_keyboard;
static void drop_keyboard(void) {
    if (!keyboard) return;
    if (wl_keyboard_get_version(keyboard) >= 3) wl_keyboard_release(keyboard);
    else wl_keyboard_destroy(keyboard);
    keyboard = NULL;
}
static void bind_keyboard(void) {
    if (keyboard || !seat || !want_keyboard || !has_keyboard) return;
    keyboard = wl_seat_get_keyboard(seat);
    wl_keyboard_add_listener(keyboard, &keyboard_listener, NULL);
}
static void seat_caps(void *d, struct wl_seat *s, uint32_t caps) {
    has_keyboard = (caps & WL_SEAT_CAPABILITY_KEYBOARD) != 0;
    if (!has_keyboard) drop_keyboard();
    bind_keyboard();
    if ((caps & WL_SEAT_CAPABILITY_POINTER) && !pointer) {
        pointer = wl_seat_get_pointer(s);
        wl_pointer_add_listener(pointer, &pointer_listener, NULL);
        if (cursor_mgr) cursor_dev = wp_cursor_shape_manager_v1_get_pointer(cursor_mgr, pointer);
    }
    if ((caps & WL_SEAT_CAPABILITY_TOUCH) && !touch) {
        touch = wl_seat_get_touch(s);
        wl_touch_add_listener(touch, &touch_listener, NULL);
    } else if (!(caps & WL_SEAT_CAPABILITY_TOUCH) && touch) {
        t_cancel(NULL, touch);
        if (wl_touch_get_version(touch) >= 3) wl_touch_release(touch); else wl_touch_destroy(touch);
        touch = NULL;
    }
}
static void seat_name(void *d, struct wl_seat *s, const char *n) {}
static const struct wl_seat_listener seat_listener = {seat_caps, seat_name};

static void wm_ping(void *d, struct xdg_wm_base *b, uint32_t serial) { xdg_wm_base_pong(b, serial); }
static const struct xdg_wm_base_listener wm_listener = {wm_ping};

// The compositor says whether it blurs. If it does not, what is asked has no effect.
static void effect_can(void *d, struct ext_background_effect_manager_v1 *m, uint32_t flags) {}
static const struct ext_background_effect_manager_v1_listener effect_listener = {effect_can};

static uint32_t least(uint32_t a, uint32_t b) { return a < b ? a : b; }
static void reg_global(void *d, struct wl_registry *r, uint32_t name, const char *iface, uint32_t v) {
#define IS(x) (strcmp(iface, x##_interface.name) == 0)
#define BIND(x, max) wl_registry_bind(r, name, &x##_interface, least(v, max))
    if (IS(wl_compositor)) compositor = BIND(wl_compositor, 5);
    else if (IS(wl_shm)) shm = BIND(wl_shm, 1);
    else if (IS(zwlr_layer_shell_v1)) layer_shell = BIND(zwlr_layer_shell_v1, 4);
    else if (IS(xdg_wm_base)) { wm_base = BIND(xdg_wm_base, 3); xdg_wm_base_add_listener(wm_base, &wm_listener, NULL); }
    else if (IS(zwp_keyboard_shortcuts_inhibit_manager_v1)) shortcuts_mgr = BIND(zwp_keyboard_shortcuts_inhibit_manager_v1, 1);
    else if (IS(zxdg_decoration_manager_v1)) border_mgr = BIND(zxdg_decoration_manager_v1, 1);
    else if (IS(zxdg_output_manager_v1) && v >= 3) { output_mgr = BIND(zxdg_output_manager_v1, 3); for (int i = 1; i < MAX_OUTPUTS; i++) watch_logical(&outputs[i]); }
    else if (IS(wp_viewporter)) viewporter = BIND(wp_viewporter, 1);
    else if (IS(wp_fractional_scale_manager_v1)) frac_mgr = BIND(wp_fractional_scale_manager_v1, 1);
    else if (IS(wp_cursor_shape_manager_v1)) cursor_mgr = BIND(wp_cursor_shape_manager_v1, 1);
    else if (IS(zwp_idle_inhibit_manager_v1)) inhibit_mgr = BIND(zwp_idle_inhibit_manager_v1, 1);
    else if (IS(ext_session_lock_manager_v1)) lock_mgr = BIND(ext_session_lock_manager_v1, 1);
    else if (IS(hyprland_focus_grab_manager_v1)) grab_mgr = BIND(hyprland_focus_grab_manager_v1, 1);
    else if (IS(ext_background_effect_manager_v1)) { effect_mgr = BIND(ext_background_effect_manager_v1, 1); ext_background_effect_manager_v1_add_listener(effect_mgr, &effect_listener, NULL); }
    else if (IS(hyprland_surface_manager_v1)) fade_name = name;
    else if (IS(wp_alpha_modifier_v1)) alpha_name = name;
    else if (IS(wl_seat) && !seat) { seat = BIND(wl_seat, 8); wl_seat_add_listener(seat, &seat_listener, NULL); }
    else if (IS(wl_output)) {
        for (int i = 1; i < MAX_OUTPUTS; i++) if (!outputs[i].out) {
            memset(&outputs[i], 0, sizeof outputs[i]);
            outputs[i].scale = 1;
            outputs[i].name = name;
            outputs[i].out = BIND(wl_output, 4);
            wl_output_add_listener(outputs[i].out, &output_listener, &outputs[i]);
            watch_logical(&outputs[i]);
            break;
        }
    }
    else {
        bs_capture_global(r, name, iface, v);
        bs_clipboard_global(r, name, iface, v);
        bs_session_global(r, name, iface, v);
        bs_windows_global(r, name, iface, v);
        bs_spaces_global(r, name, iface, v);
    }
}
static void reg_remove(void *d, struct wl_registry *r, uint32_t name) {
    for (uint32_t i = 1; i < MAX_OUTPUTS; i++) if (outputs[i].out && outputs[i].name == name) {
        push(EV_OUTPUT_GONE, i);
        if (outputs[i].logical) zxdg_output_v1_destroy(outputs[i].logical);
        wl_output_release(outputs[i].out);
        outputs[i].out = NULL; outputs[i].logical = NULL;
    }
}
static const struct wl_registry_listener registry_listener = {reg_global, reg_remove};

// Connects and puts the monitors in the queue. Returns the descriptor, or -1.
int32_t bs_wl_connect(void) {
    dpy = wl_display_connect(NULL);
    if (!dpy) return -1;
    registry = wl_display_get_registry(dpy);
    wl_registry_add_listener(registry, &registry_listener, NULL);
    if (wl_display_roundtrip(dpy) < 0 || !compositor || !shm || !layer_shell) return -2;
    return wl_display_get_fd(dpy);
}

// Reads what is available without blocking and fills the queue. Returns -1 if the connection was cut.
int32_t bs_wl_pump(void) {
    while (wl_display_prepare_read(dpy) != 0)
        if (wl_display_dispatch_pending(dpy) < 0) return -1;
    if (wl_display_flush(dpy) < 0 && errno != EAGAIN) { wl_display_cancel_read(dpy); return -1; }
    // libwayland reads with MSG_DONTWAIT: with nothing to read it just leaves the queue empty.
    if (wl_display_read_events(dpy) < 0) return -1;
    return wl_display_dispatch_pending(dpy) < 0 ? -1 : 0;
}

// Sends what is pending. Returns -1 if the connection was cut, or 1 if there are events to look at before
// sleeping: a graphics driver reads from the same connection while it swaps, and may leave some of ours behind.
int32_t bs_wl_flush(void) {
    if (wl_display_dispatch_pending(dpy) < 0 || (wl_display_flush(dpy) < 0 && errno != EAGAIN)) return -1;
    return q_head != q_tail;
}
static int want_release;
void bs_wl_want_release(int32_t on) { want_release = on != 0; }
// The names of all that the compositor offers, one per line. For `bloodshell doctor`: nobody else needs to know.
typedef struct { uint8_t *out; size_t cap, at; } Names;
static void name_global(void *d, struct wl_registry *r, uint32_t name, const char *iface, uint32_t version) {
    Names *n = d;
    size_t len = strlen(iface);
    if (n->at + len + 1 > n->cap) return;
    memcpy(n->out + n->at, iface, len);
    n->out[n->at + len] = '\n';
    n->at += len + 1;
}
static void name_gone(void *d, struct wl_registry *r, uint32_t name) {}
int32_t bs_wl_globals(uint8_t *out, size_t cap) {
    static const struct wl_registry_listener listener = {name_global, name_gone};
    Names n = {out, cap, 0};
    if (!dpy) return 0;
    struct wl_registry *r = wl_display_get_registry(dpy);
    wl_registry_add_listener(r, &listener, &n);
    wl_display_roundtrip(dpy);
    wl_registry_destroy(r);
    return (int32_t)n.at;
}
void bs_wl_close(void) { if (dpy) wl_display_disconnect(dpy); dpy = NULL; }

struct wl_display *bs_shared_display(void) { return dpy; }
struct wl_seat *bs_shared_seat(void) { return seat; }
struct wl_surface *bs_shared_surface(uint32_t id) { return id < MAX_SURFACES ? surfaces[id].surf : NULL; }
uint32_t bs_shared_input(struct wl_surface **on) {
    if (!input_serial || seconds() - input_at > 5) return 0;
    *on = input_on ? surfaces[input_on].surf : NULL;
    return input_serial;
}
struct wl_shm *bs_shared_shm(void) { return shm; }
struct wl_output *bs_shared_output(int32_t id, int32_t *transform) {
    if (id <= 0 || id >= MAX_OUTPUTS) return NULL;
    *transform = outputs[id].transform;
    return outputs[id].out;
}
const char *bs_shared_output_name(struct wl_output *out) {
    for (int i = 1; i < MAX_OUTPUTS; i++) if (outputs[i].out && outputs[i].out == out) return outputs[i].label;
    return "";
}
void bs_shared_event(uint32_t kind, uint32_t id, int32_t a) { push(kind, id)->ev.a = a; }

int32_t bs_wl_next(Event *out) {
    // Empty: it starts again from the beginning, so only the first pages of `queue` are ever written.
    if (q_head == q_tail) { q_head = q_tail = 0; return 0; }
    Slot *s = &queue[q_head++ % QUEUE];
    current = *s;
    explicit_bzero(s, sizeof *s);  // it may be a letter of a password
    *out = current.ev;
    return 1;
}
// Text of the last event delivered.
int32_t bs_wl_text(uint8_t *out, size_t cap) {
    size_t n = strnlen(current.text, sizeof current.text);
    if (n > cap) n = cap;
    memcpy(out, current.text, n);
    return (int32_t)n;
}
char *bs_shared_text(void) { return current.text; }
// Bits: 1 Hyprland focus grab, 2 fractional scale, 4 idle-inhibit, 8 session lock. Without
// a viewporter there is no lock: a surface of another size cuts the connection and leaves everything locked.
int32_t bs_wl_features(void) { return (grab_mgr ? 1 : 0) | (frac_mgr && viewporter ? 2 : 0) | (inhibit_mgr ? 4 : 0) | (lock_mgr && viewporter ? 8 : 0); }

// --- surfaces ---
static void frac_scale(void *d, struct wp_fractional_scale_v1 *f, uint32_t s) {
    push(EV_SCALE, (uint32_t)(uintptr_t)d)->ev.a = (int32_t)s;
}
static const struct wp_fractional_scale_v1_listener frac_listener = {frac_scale};
static int32_t output_of(struct wl_output *o) {
    for (int i = 1; i < MAX_OUTPUTS; i++) if (outputs[i].out == o) return i;
    return 0;
}
static void surf_enter(void *d, struct wl_surface *s, struct wl_output *o) {
    uint32_t id = (uint32_t)(uintptr_t)d;
    int32_t out = output_of(o);
    if (!surfaces[id].surf || !out) return;
    surfaces[id].out = out;
    if (viewporter && !frac_mgr) push(EV_SCALE, id)->ev.a = outputs[out].scale * 120;
}
static void surf_leave(void *d, struct wl_surface *s, struct wl_output *o) {
    uint32_t id = (uint32_t)(uintptr_t)d;
    int32_t out = output_of(o);
    if (surfaces[id].surf && surfaces[id].out == out) surfaces[id].out = 0;
}
static const struct wl_surface_listener surface_listener = {.enter = surf_enter, .leave = surf_leave};
static void integer_scale(uint32_t id) {
    Surface *s = &surfaces[id];
    if (viewporter && !frac_mgr && s->out > 0 && s->out < MAX_OUTPUTS) push(EV_SCALE, id)->ev.a = outputs[s->out].scale * 120;
}

static uint32_t surface_new(void) {
    for (uint32_t i = 1; i < MAX_SURFACES; i++) if (!surfaces[i].surf) {
        Surface *s = &surfaces[i];
        memset(s, 0, sizeof *s);
        s->surf = wl_compositor_create_surface(compositor);
        wl_surface_add_listener(s->surf, &surface_listener, (void *)(uintptr_t)i);
        if (viewporter) {
            s->viewport = wp_viewporter_get_viewport(viewporter, s->surf);
            if (frac_mgr) {
                s->frac = wp_fractional_scale_manager_v1_get_fractional_scale(frac_mgr, s->surf);
                wp_fractional_scale_v1_add_listener(s->frac, &frac_listener, (void *)(uintptr_t)i);
            }
        }
        return i;
    }
    return 0;
}

static void layer_configure(void *d, struct zwlr_layer_surface_v1 *l, uint32_t serial, uint32_t w, uint32_t h) {
    zwlr_layer_surface_v1_ack_configure(l, serial);
    Slot *e = push(EV_CONFIGURE, (uint32_t)(uintptr_t)d);
    e->ev.a = (int32_t)w; e->ev.b = (int32_t)h;
}
static void layer_closed(void *d, struct zwlr_layer_surface_v1 *l) { push(EV_CLOSED, (uint32_t)(uintptr_t)d); }
static const struct zwlr_layer_surface_v1_listener layer_listener = {layer_configure, layer_closed};

typedef struct {
    int32_t output, layer, anchor, exclusive, w, h;
    int32_t top, right, bottom, left;
    int32_t keyboard;     // 0 none, 1 exclusive, 2 on demand
    int32_t passthrough;  // 1: clicks pass through; 2: Blood says where with bs_surf_input
} LayerSpec;

static void layer_state(Surface *s, const LayerSpec *o) {
    zwlr_layer_surface_v1_set_size(s->layer, (uint32_t)o->w, (uint32_t)o->h);
    zwlr_layer_surface_v1_set_anchor(s->layer, (uint32_t)o->anchor);
    zwlr_layer_surface_v1_set_exclusive_zone(s->layer, o->exclusive);
    zwlr_layer_surface_v1_set_margin(s->layer, o->top, o->right, o->bottom, o->left);
    zwlr_layer_surface_v1_set_keyboard_interactivity(s->layer, (uint32_t)o->keyboard);
    if (o->passthrough != 2) {
        struct wl_region *r = o->passthrough ? wl_compositor_create_region(compositor) : NULL;
        wl_surface_set_input_region(s->surf, r);
        if (r) wl_region_destroy(r);
    }
    wl_surface_commit(s->surf);
}
uint32_t bs_surf_layer(const LayerSpec *o, const uint8_t *ns, size_t ns_len) {
    char name[128];
    if (ns_len > 127) ns_len = 127;
    memcpy(name, ns, ns_len); name[ns_len] = 0;
    uint32_t id = surface_new();
    if (!id) return 0;
    Surface *s = &surfaces[id];
    struct wl_output *out = o->output > 0 && o->output < MAX_OUTPUTS ? outputs[o->output].out : NULL;
    if (out) s->out = o->output;
    s->layer = zwlr_layer_shell_v1_get_layer_surface(layer_shell, s->surf, out, (uint32_t)o->layer, name);
    zwlr_layer_surface_v1_add_listener(s->layer, &layer_listener, (void *)(uintptr_t)id);
    layer_state(s, o);
    integer_scale(id);
    return id;
}
void bs_surf_layer_apply(uint32_t id, const LayerSpec *o) {
    Surface *s = &surfaces[id];
    if (!s->layer) return;
    if (zwlr_layer_surface_v1_get_version(s->layer) >= 2) zwlr_layer_surface_v1_set_layer(s->layer, (uint32_t)o->layer);
    layer_state(s, o);
}

static void xdg_configure(void *d, struct xdg_surface *x, uint32_t serial) {
    xdg_surface_ack_configure(x, serial);
    Surface *s = &surfaces[(uintptr_t)d];
    Slot *e = push(EV_CONFIGURE, (uint32_t)(uintptr_t)d);
    e->ev.a = s->pw; e->ev.b = s->ph; e->ev.c = s->state; e->ev.d = s->py;
}
static const struct xdg_surface_listener xdg_listener = {xdg_configure};
static void popup_configure(void *d, struct xdg_popup *p, int32_t x, int32_t y, int32_t w, int32_t h) {
    surfaces[(uintptr_t)d].pw = w; surfaces[(uintptr_t)d].ph = h; surfaces[(uintptr_t)d].py = y;
}
static void popup_done(void *d, struct xdg_popup *p) { push(EV_CLOSED, (uint32_t)(uintptr_t)d); }
static void popup_moved(void *d, struct xdg_popup *p, uint32_t token) {}
static const struct xdg_popup_listener popup_listener = {popup_configure, popup_done, popup_moved};

typedef struct { int32_t ax, ay, aw, ah, w, h, dx, dy, grab, anchor, gravity, adjust; } PopupSpec;

static struct xdg_positioner *positioner(const PopupSpec *p) {
    struct xdg_positioner *q = xdg_wm_base_create_positioner(wm_base);
    xdg_positioner_set_size(q, p->w, p->h);
    xdg_positioner_set_anchor_rect(q, p->ax, p->ay, p->aw > 0 ? p->aw : 1, p->ah > 0 ? p->ah : 1);
    xdg_positioner_set_anchor(q, (uint32_t)p->anchor);
    xdg_positioner_set_gravity(q, (uint32_t)p->gravity);
    xdg_positioner_set_offset(q, p->dx, p->dy);
    xdg_positioner_set_constraint_adjustment(q, (uint32_t)p->adjust);
    return q;
}
// Popup hanging from a layer surface or from another popup. The anchor is in the parent's logical coordinates.
uint32_t bs_surf_popup(uint32_t parent, const PopupSpec *p) {
    Surface *up = &surfaces[parent];
    if (!wm_base || !(up->layer || up->xdg)) return 0;
    uint32_t id = surface_new();
    if (!id) return 0;
    Surface *s = &surfaces[id];
    s->out = up->out;
    s->xdg = xdg_wm_base_get_xdg_surface(wm_base, s->surf);
    xdg_surface_add_listener(s->xdg, &xdg_listener, (void *)(uintptr_t)id);
    struct xdg_positioner *q = positioner(p);
    s->popup = xdg_surface_get_popup(s->xdg, up->xdg, q);
    xdg_positioner_destroy(q);
    xdg_popup_add_listener(s->popup, &popup_listener, (void *)(uintptr_t)id);
    if (up->layer) zwlr_layer_surface_v1_get_popup(up->layer, s->popup);
    if (p->grab && seat && input_serial) xdg_popup_grab(s->popup, seat, input_serial);
    wl_surface_commit(s->surf);
    integer_scale(id);
    return id;
}
// 0 if the compositor cannot move an open popup (Sway 1.9): it has to be closed and another opened.
int bs_surf_popup_move(uint32_t id, const PopupSpec *p) {
    if (!surfaces[id].popup || xdg_popup_get_version(surfaces[id].popup) < 3) return 0;
    struct xdg_positioner *q = positioner(p);
    xdg_popup_reposition(surfaces[id].popup, q, 0);
    xdg_positioner_destroy(q);
    return 1;
}

// --- normal windows ---
static void top_configure(void *d, struct xdg_toplevel *t, int32_t w, int32_t h, struct wl_array *states) {
    Surface *s = &surfaces[(uintptr_t)d];
    s->pw = w; s->ph = h; s->state = 0;
    uint32_t *v;
    wl_array_for_each(v, states)
        s->state |= *v == XDG_TOPLEVEL_STATE_ACTIVATED ? 1 : *v == XDG_TOPLEVEL_STATE_MAXIMIZED ? 2 : *v == XDG_TOPLEVEL_STATE_FULLSCREEN ? 4 : 0;
}
static void top_close(void *d, struct xdg_toplevel *t) { push(EV_CLOSED, (uint32_t)(uintptr_t)d); }
static const struct xdg_toplevel_listener top_listener = {.configure = top_configure, .close = top_close};
// Minimum and maximum size, 0 if there is none. It is not seen until bs_surf_commit: before that go its texts.
uint32_t bs_surf_app(const int32_t *limits, size_t n) {
    uint32_t id = wm_base && n >= 4 ? surface_new() : 0;
    if (!id) return 0;
    Surface *s = &surfaces[id];
    s->xdg = xdg_wm_base_get_xdg_surface(wm_base, s->surf);
    xdg_surface_add_listener(s->xdg, &xdg_listener, (void *)(uintptr_t)id);
    s->top = xdg_surface_get_toplevel(s->xdg);
    xdg_toplevel_add_listener(s->top, &top_listener, (void *)(uintptr_t)id);
    xdg_toplevel_set_min_size(s->top, limits[0], limits[1]);
    xdg_toplevel_set_max_size(s->top, limits[2], limits[3]);
    if (border_mgr) {
        s->border = zxdg_decoration_manager_v1_get_toplevel_decoration(border_mgr, s->top);
        zxdg_toplevel_decoration_v1_set_mode(s->border, ZXDG_TOPLEVEL_DECORATION_V1_MODE_SERVER_SIDE);
    }
    return id;
}
// `which`: 0 title, 1 the program it says it is.
void bs_surf_app_text(uint32_t id, int32_t which, const uint8_t *text, size_t n) {
    char t[512];
    if (!surfaces[id].top) return;
    if (n > sizeof t - 1) n = sizeof t - 1;
    memcpy(t, text, n); t[n] = 0;
    if (which == 0) xdg_toplevel_set_title(surfaces[id].top, t); else xdg_toplevel_set_app_id(surfaces[id].top, t);
}
// `what`: 0 maximized, 1 full screen, 2 minimize, 3 move with the pointer, 4 resize from the edge `arg` (as
// xdg_toplevel numbers them), 5 it belongs to the window `arg`.
void bs_surf_app_ask(uint32_t id, int32_t what, int32_t arg) {
    struct xdg_toplevel *t = surfaces[id].top;
    if (!t) return;
    switch (what) {
        case 0: if (arg) xdg_toplevel_set_maximized(t); else xdg_toplevel_unset_maximized(t); break;
        case 1: if (arg) xdg_toplevel_set_fullscreen(t, NULL); else xdg_toplevel_unset_fullscreen(t); break;
        case 2: xdg_toplevel_set_minimized(t); break;
        case 3: if (seat) xdg_toplevel_move(t, seat, input_serial); break;
        case 4: if (seat) xdg_toplevel_resize(t, seat, input_serial, (uint32_t)arg); break;
        case 5: if (arg > 0 && arg < MAX_SURFACES) xdg_toplevel_set_parent(t, surfaces[arg].top); break;
    }
}

// --- session lock ---
static void lock_locked(void *d, struct ext_session_lock_v1 *l) {
    lock_held = 1;
    push(EV_LOCK, 0)->ev.a = 1;
}
static void lock_finished(void *d, struct ext_session_lock_v1 *l) { push(EV_LOCK, 0); }
static const struct ext_session_lock_v1_listener lock_listener = {lock_locked, lock_finished};
// Requests the lock. The answer arrives as EV_LOCK.
void bs_lock(void) {
    if (!lock_mgr || lock) return;
    bs_wl_compose_reset();
    lock_held = 0;
    lock = ext_session_lock_manager_v1_lock(lock_mgr);
    ext_session_lock_v1_add_listener(lock, &lock_listener, NULL);
}
// Releases the lock: if it was confirmed, this UNLOCKS the session. When that may happen is up to Blood.
int bs_locked(void) { return lock != NULL; }
void bs_lock_end(void) {
    if (!lock) return;
    if (lock_held) ext_session_lock_v1_unlock_and_destroy(lock); else ext_session_lock_v1_destroy(lock);
    lock = NULL;
}
static void lock_configure(void *d, struct ext_session_lock_surface_v1 *l, uint32_t serial, uint32_t w, uint32_t h) {
    ext_session_lock_surface_v1_ack_configure(l, serial);
    Slot *e = push(EV_CONFIGURE, (uint32_t)(uintptr_t)d);
    e->ev.a = (int32_t)w; e->ev.b = (int32_t)h;
}
static const struct ext_session_lock_surface_v1_listener lock_surface_listener = {lock_configure};
// At most one per monitor: two on the same one cut the connection.
uint32_t bs_surf_lock(int32_t output) {
    if (!lock || output <= 0 || output >= MAX_OUTPUTS || !outputs[output].out) return 0;
    uint32_t id = surface_new();
    if (!id) return 0;
    surfaces[id].out = output;
    surfaces[id].lock = ext_session_lock_v1_get_lock_surface(lock, surfaces[id].surf, outputs[output].out);
    ext_session_lock_surface_v1_add_listener(surfaces[id].lock, &lock_surface_listener, (void *)(uintptr_t)id);
    integer_scale(id);
    return id;
}

void bs_surf_free(uint32_t id) {
    Surface *s = &surfaces[id];
    if (!s->surf) return;
    if (s->frame) wl_callback_destroy(s->frame);
    if (s->inhibit) zwp_idle_inhibitor_v1_destroy(s->inhibit);
    if (s->frac) wp_fractional_scale_v1_destroy(s->frac);
    if (s->viewport) wp_viewport_destroy(s->viewport);
    if (s->effect) ext_background_effect_surface_v1_destroy(s->effect);
    if (s->fade) hyprland_surface_v1_destroy(s->fade);
    if (s->alpha) wp_alpha_modifier_surface_v1_destroy(s->alpha);
    if (s->shortcuts) zwp_keyboard_shortcuts_inhibitor_v1_destroy(s->shortcuts);
    if (s->popup) xdg_popup_destroy(s->popup);
    if (s->border) zxdg_toplevel_decoration_v1_destroy(s->border);
    if (s->top) xdg_toplevel_destroy(s->top);
    if (s->xdg) xdg_surface_destroy(s->xdg);
    if (s->layer) zwlr_layer_surface_v1_destroy(s->layer);
    if (s->lock) ext_session_lock_surface_v1_destroy(s->lock);
    wl_surface_destroy(s->surf);
    memset(s, 0, sizeof *s);
}

static void frame_done(void *d, struct wl_callback *cb, uint32_t ms) {
    uint32_t id = (uint32_t)(uintptr_t)d;
    wl_callback_destroy(cb);
    if (surfaces[id].frame == cb) surfaces[id].frame = NULL;
    push(EV_FRAME, id)->ev.a = (int32_t)ms;
}
static const struct wl_callback_listener frame_listener = {frame_done};
void bs_surf_frame(uint32_t id) {
    Surface *s = &surfaces[id];
    if (!s->surf || s->frame) return;
    s->frame = wl_surface_frame(s->surf);
    wl_callback_add_listener(s->frame, &frame_listener, (void *)(uintptr_t)id);
}
void bs_surf_damage(uint32_t id, int32_t x, int32_t y, int32_t w, int32_t h) {
    wl_surface_damage_buffer(surfaces[id].surf, x, y, w, h);
}
// Declares how much a buffer that is already at the exact scale takes up in logical pixels.
void bs_surf_dest(uint32_t id, int32_t w, int32_t h) {
    if (surfaces[id].viewport) wp_viewport_set_destination(surfaces[id].viewport, w, h);
}
void bs_surf_opaque(uint32_t id, int32_t w, int32_t h) {
    if (w <= 0 || h <= 0) {
        wl_surface_set_opaque_region(surfaces[id].surf, NULL);
        return;
    }
    struct wl_region *r = wl_compositor_create_region(compositor);
    wl_region_add(r, 0, 0, w, h);
    wl_surface_set_opaque_region(surfaces[id].surf, r);
    wl_region_destroy(r);
}
static struct wl_region *region(const int32_t *boxes, uint64_t n) {
    struct wl_region *r = wl_compositor_create_region(compositor);
    for (uint64_t i = 0; i + 3 < n; i += 4) if (boxes[i + 2] > 0 && boxes[i + 3] > 0) wl_region_add(r, boxes[i], boxes[i + 1], boxes[i + 2], boxes[i + 3]);
    return r;
}
// Blurs what is behind these boxes (x, y, width, height), in logical coordinates. It is seen from the next
// commit. Without the protocol it does nothing.
void bs_surf_blur(uint32_t id, const int32_t *boxes, uint64_t n) {
    Surface *s = &surfaces[id];
    if (!s->surf || !effect_mgr) return;
    if (!s->effect) s->effect = ext_background_effect_manager_v1_get_background_effect(effect_mgr, s->surf);
    struct wl_region *r = region(boxes, n);
    ext_background_effect_surface_v1_set_blur_region(s->effect, r);
    wl_region_destroy(r);
}
// How opaque the compositor draws the whole surface, from the next commit on: nothing is painted again. Hyprland's own
// protocol goes first, because it also fades what it blurs behind. Without any of them it does nothing.
void bs_surf_opacity(uint32_t id, double v) {
    static struct hyprland_surface_manager_v1 *fades;
    static struct wp_alpha_modifier_v1 *alphas;
    Surface *s = &surfaces[id];
    if (!s->surf) return;
    v = v >= 0 ? v < 1 ? v : 1 : 0;
    if (fade_name) {
        if (!fades) fades = wl_registry_bind(registry, fade_name, &hyprland_surface_manager_v1_interface, 1);
        if (!s->fade) s->fade = hyprland_surface_manager_v1_get_hyprland_surface(fades, s->surf);
        hyprland_surface_v1_set_opacity(s->fade, wl_fixed_from_double(v));
    } else if (alpha_name) {
        if (!alphas) alphas = wl_registry_bind(registry, alpha_name, &wp_alpha_modifier_v1_interface, 1);
        if (!s->alpha) s->alpha = wp_alpha_modifier_v1_get_surface(alphas, s->surf);
        wp_alpha_modifier_surface_v1_set_multiplier(s->alpha, (uint32_t)(v * UINT32_MAX));
    }
}
// While this surface has the keyboard, the compositor's own shortcuts reach it like any other key.
void bs_surf_shortcuts(uint32_t id, int32_t on) {
    Surface *s = &surfaces[id];
    if (!s->surf || !shortcuts_mgr || !seat || on == (s->shortcuts != NULL)) return;
    if (on) { s->shortcuts = zwp_keyboard_shortcuts_inhibit_manager_v1_inhibit_shortcuts(shortcuts_mgr, s->surf, seat); return; }
    zwp_keyboard_shortcuts_inhibitor_v1_destroy(s->shortcuts);
    s->shortcuts = NULL;
}
// Only these boxes take clicks, from the next commit on.
void bs_surf_input(uint32_t id, const int32_t *boxes, uint64_t n) {
    if (!surfaces[id].surf) return;
    struct wl_region *r = region(boxes, n);
    wl_surface_set_input_region(surfaces[id].surf, r);
    wl_region_destroy(r);
}
void bs_surf_commit(uint32_t id, uint32_t buf) {
    if (buf) { wl_surface_attach(surfaces[id].surf, buffers[buf].buf, 0, 0); buffers[buf].busy = 1; }
    wl_surface_commit(surfaces[id].surf);
}
void bs_surf_inhibit(uint32_t id, int32_t on) {
    Surface *s = &surfaces[id];
    if (on && inhibit_mgr && !s->inhibit && s->surf) s->inhibit = zwp_idle_inhibit_manager_v1_create_inhibitor(inhibit_mgr, s->surf);
    if (!on && s->inhibit) { zwp_idle_inhibitor_v1_destroy(s->inhibit); s->inhibit = NULL; }
}

// --- buffers ---
static void buf_release(void *d, struct wl_buffer *b) {
    uint32_t id = (uint32_t)(uintptr_t)d;
    buffers[id].busy = 0;
    if (want_release) push(EV_RELEASE, id);
}
static const struct wl_buffer_listener buffer_listener = {buf_release};
uint32_t bs_buf_new(int32_t w, int32_t h) {
    for (uint32_t i = 1; i < MAX_BUFFERS; i++) if (!buffers[i].buf) {
        Buffer *b = &buffers[i];
        size_t len = (size_t)w * (size_t)h * 4;
        int fd = memfd_create("bloodshell", MFD_CLOEXEC | MFD_ALLOW_SEALING);
        if (fd < 0) return 0;
        if (ftruncate(fd, (off_t)len) < 0) { close(fd); return 0; }
        void *px = mmap(NULL, len, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
        if (px == MAP_FAILED) { close(fd); return 0; }
        struct wl_shm_pool *pool = wl_shm_create_pool(shm, fd, (int32_t)len);
        *b = (Buffer){.px = px, .len = len, .w = w, .h = h};
        b->buf = wl_shm_pool_create_buffer(pool, 0, w, h, w * 4, WL_SHM_FORMAT_ARGB8888);
        wl_shm_pool_destroy(pool);
        close(fd);
        wl_buffer_add_listener(b->buf, &buffer_listener, (void *)(uintptr_t)i);
        return i;
    }
    return 0;
}
int32_t bs_buf_busy(uint32_t id) { return buffers[id].busy; }
void bs_buf_free(uint32_t id) {
    Buffer *b = &buffers[id];
    if (!b->buf) return;
    wl_buffer_destroy(b->buf);
    munmap(b->px, b->len);
    memset(b, 0, sizeof *b);
}
static int fits(const Buffer *b, int32_t x, int32_t y, int32_t w, int32_t h) {
    return b->buf && x >= 0 && y >= 0 && w > 0 && h > 0 && x + w <= b->w && y + h <= b->h;
}
#define ROW_OF(b, y) ((b)->px + (size_t)(y) * (size_t)(b)->w)
// Copies what was drawn, which is only that rectangle, into its place in the shared buffer.
int32_t bs_buf_upload(uint32_t id, const uint32_t *src, size_t n, int32_t x, int32_t y, int32_t w, int32_t h) {
    Buffer *b = &buffers[id];
    if (!fits(b, x, y, w, h) || n < (size_t)w * (size_t)h) return -1;
    for (int32_t r = 0; r < h; r++) memcpy(ROW_OF(b, y + r) + x, src + (size_t)r * (size_t)w, (size_t)w * 4);
    return 0;
}
// Copies a rectangle from another buffer of the same window. The compositor only reads it, so it can still be using it.
int32_t bs_buf_copy(uint32_t id, uint32_t from, int32_t x, int32_t y, int32_t w, int32_t h) {
    Buffer *b = &buffers[id], *o = &buffers[from];
    if (!fits(b, x, y, w, h) || !o->buf || o->w != b->w || o->h != b->h) return -1;
    for (int32_t r = y; r < y + h; r++) {
        memcpy(ROW_OF(b, r) + x, ROW_OF(o, r) + x, (size_t)w * 4);
    }
    return 0;
}

// --- input ---
void bs_cursor(int32_t shape) { if (cursor_dev) wp_cursor_shape_device_v1_set_shape(cursor_dev, pointer_serial, (uint32_t)shape); }

// The keyboard is requested when a window needs it: the xkb keymap weighs about 1 MB.
void bs_keyboard_enable(void) {
    want_keyboard = 1;
    bind_keyboard();
}
// Gives the keymap, compose table and keyboard back while no surface holds the keyboard.
void bs_keyboard_rest(void) {
    if (keyboard_on) return;
    drop_keyboard();
    want_keyboard = 0;
    if (compose) { xkb_compose_state_unref(compose); compose = NULL; }
    compose_tried = 0;
    if (xkb_state) { xkb_state_unref(xkb_state); xkb_state = NULL; }
    if (keymap) { xkb_keymap_unref(keymap); keymap = NULL; }
    if (xkb) { xkb_context_unref(xkb); xkb = NULL; }
}

static void grab_cleared(void *d, struct hyprland_focus_grab_v1 *g) { push(EV_GRAB_CLEARED, 0); }
static const struct hyprland_focus_grab_v1_listener grab_listener = {grab_cleared};
void bs_grab_add(uint32_t id) {
    if (!grab_mgr || !surfaces[id].surf) return;
    if (!grab) {
        grab = hyprland_focus_grab_manager_v1_create_grab(grab_mgr);
        hyprland_focus_grab_v1_add_listener(grab, &grab_listener, NULL);
    }
    hyprland_focus_grab_v1_add_surface(grab, surfaces[id].surf);
}
void bs_grab_commit(void) { if (grab) hyprland_focus_grab_v1_commit(grab); }
void bs_grab_end(void) { if (grab) { hyprland_focus_grab_v1_destroy(grab); grab = NULL; } }
