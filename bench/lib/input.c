// Virtual pointer and keyboard to test without hands. Reads commands from the input, one per line:
//   size WIDTH HEIGHT   logical size of the screen (default 1536 960)
//   move X Y            down|up|click [left|right|middle]     wheel STEPS
//   key [ctrl+|shift+|alt+]NAME        type TEXT      sleep MS
// Answers "ok" after each one, once the compositor has received it.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#include <wayland-client.h>
#include <xkbcommon/xkbcommon.h>

#include "virtual-keyboard.h"
#include "wlr-virtual-pointer.h"

static struct wl_seat *seat;
static struct zwlr_virtual_pointer_manager_v1 *pm;
static struct zwp_virtual_keyboard_manager_v1 *km;
static struct zwlr_virtual_pointer_v1 *ptr;
static struct zwp_virtual_keyboard_v1 *kbd;
static struct xkb_keymap *map;

static void global(void *d, struct wl_registry *r, uint32_t name, const char *i, uint32_t v) {
    if (!strcmp(i, wl_seat_interface.name)) seat = wl_registry_bind(r, name, &wl_seat_interface, 1);
    else if (!strcmp(i, zwlr_virtual_pointer_manager_v1_interface.name)) pm = wl_registry_bind(r, name, &zwlr_virtual_pointer_manager_v1_interface, 1);
    else if (!strcmp(i, zwp_virtual_keyboard_manager_v1_interface.name)) km = wl_registry_bind(r, name, &zwp_virtual_keyboard_manager_v1_interface, 1);
}
static void gone(void *d, struct wl_registry *r, uint32_t name) {}
static const struct wl_registry_listener listener = {global, gone};

static uint32_t now(void) {
    struct timespec t;
    clock_gettime(CLOCK_MONOTONIC, &t);
    return (uint32_t)(t.tv_sec * 1000 + t.tv_nsec / 1000000);
}

static void press(xkb_keysym_t sym, uint32_t mods) {
    for (xkb_keycode_t k = xkb_keymap_min_keycode(map); k <= xkb_keymap_max_keycode(map); k++) {
        for (xkb_level_index_t level = 0; level < xkb_keymap_num_levels_for_key(map, k, 0); level++) {
            const xkb_keysym_t *syms;
            if (xkb_keymap_key_get_syms_by_level(map, k, 0, level, &syms) != 1 || syms[0] != sym || level > 1) continue;
            uint32_t m = mods | (level == 1 ? 1u : 0u);  // us keymap: 1 shift, 4 control, 8 alt
            zwp_virtual_keyboard_v1_modifiers(kbd, m, 0, 0, 0);
            zwp_virtual_keyboard_v1_key(kbd, now(), k - 8, 1);
            zwp_virtual_keyboard_v1_key(kbd, now(), k - 8, 0);
            zwp_virtual_keyboard_v1_modifiers(kbd, 0, 0, 0, 0);
            return;
        }
    }
    fprintf(stderr, "input: there is no key for %#x\n", sym);
}

static void button(const char *name, int down) {
    uint32_t b = !strcmp(name, "right") ? 0x111 : !strcmp(name, "middle") ? 0x112 : 0x110;
    zwlr_virtual_pointer_v1_button(ptr, now(), b, (uint32_t)down);
    zwlr_virtual_pointer_v1_frame(ptr);
}

int main(void) {
    struct wl_display *dpy = wl_display_connect(NULL);
    if (!dpy) return 1;
    wl_registry_add_listener(wl_display_get_registry(dpy), &listener, NULL);
    wl_display_roundtrip(dpy);
    if (!seat || !pm || !km) { fprintf(stderr, "input: the compositor does not accept virtual input\n"); return 1; }
    ptr = zwlr_virtual_pointer_manager_v1_create_virtual_pointer(pm, seat);
    kbd = zwp_virtual_keyboard_manager_v1_create_virtual_keyboard(km, seat);
    const char *layout = getenv("INPUT_LAYOUT");
    map = xkb_keymap_new_from_names(xkb_context_new(0), &(struct xkb_rule_names){.layout = layout ? layout : "us"}, 0);
    char *text = xkb_keymap_get_as_string(map, XKB_KEYMAP_FORMAT_TEXT_V1);
    size_t size = strlen(text) + 1;
    int fd = memfd_create("keymap", MFD_CLOEXEC);
    if (ftruncate(fd, (off_t)size) || write(fd, text, size) != (ssize_t)size) return 1;
    zwp_virtual_keyboard_v1_keymap(kbd, 1, fd, (uint32_t)size);
    wl_display_roundtrip(dpy);

    char line[512];
    unsigned w = 1536, h = 960;
    while (fgets(line, sizeof line, stdin)) {
        line[strcspn(line, "\n")] = 0;
        char *arg = strchr(line, ' ');
        if (arg) *arg++ = 0; else arg = "";
        double x, y;
        if (!strcmp(line, "size")) sscanf(arg, "%u %u", &w, &h);
        else if (!strcmp(line, "move") && sscanf(arg, "%lf %lf", &x, &y) == 2) {
            zwlr_virtual_pointer_v1_motion_absolute(ptr, now(), (uint32_t)(x * 16), (uint32_t)(y * 16), w * 16, h * 16);
            zwlr_virtual_pointer_v1_frame(ptr);
        } else if (!strcmp(line, "down")) button(arg, 1);
        else if (!strcmp(line, "up")) button(arg, 0);
        else if (!strcmp(line, "click")) { button(arg, 1); button(arg, 0); }
        else if (!strcmp(line, "wheel")) {
            int n = atoi(arg);
            zwlr_virtual_pointer_v1_axis_source(ptr, 0);
            zwlr_virtual_pointer_v1_axis_discrete(ptr, now(), 0, wl_fixed_from_int(n * 15), n);
            zwlr_virtual_pointer_v1_frame(ptr);
        } else if (!strcmp(line, "key")) {
            uint32_t mods = 0;
            for (char *p; (p = strchr(arg, '+')) && p[1]; arg = p + 1)
                mods |= !strncmp(arg, "ctrl", 4) ? 4u : !strncmp(arg, "alt", 3) ? 8u : 1u;
            press(xkb_keysym_from_name(arg, 0), mods);
        } else if (!strcmp(line, "type")) for (; *arg; arg++) press(xkb_utf32_to_keysym((unsigned char)*arg), 0);
        else if (!strcmp(line, "sleep")) usleep((useconds_t)atoi(arg) * 1000);
        wl_display_roundtrip(dpy);
        puts("ok");
        fflush(stdout);
    }
    return 0;
}
