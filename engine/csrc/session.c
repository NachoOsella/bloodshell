// What the compositor knows about the whole session and not about one window: how long nobody has touched
// anything (ext-idle-notify), and the keys it was told to pass on (hyprland-global-shortcuts).
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <stdlib.h>
#include <string.h>

#include "gen/ext-idle-notify-v1.h"
#include "gen/hyprland-global-shortcuts-v1.h"
#include "wl.h"

// Who offers them. Each one connects the first time it is used.
static struct wl_registry *registry;
static uint32_t idle_name, idle_version, keys_name;
static struct ext_idle_notifier_v1 *notifier;
static struct hyprland_global_shortcuts_manager_v1 *keys;
void bs_session_global(struct wl_registry *r, uint32_t name, const char *iface, uint32_t v) {
    if (!strcmp(iface, ext_idle_notifier_v1_interface.name)) { idle_name = name; idle_version = v < 2 ? v : 2; }
    else if (!strcmp(iface, hyprland_global_shortcuts_manager_v1_interface.name)) keys_name = name;
    else return;
    registry = r;
}

// `id` is the number of the Lua function that wants to know.
typedef struct Wait { struct Wait *next; struct ext_idle_notification_v1 *it; uint32_t id; } Wait;
typedef struct Key { struct Key *next; struct hyprland_global_shortcut_v1 *it; uint32_t id; char name[64]; } Key;
static Wait *waits;
static Key *all_keys;

static void idled(void *d, struct ext_idle_notification_v1 *n) { bs_shared_event(EV_IDLE, ((Wait *)d)->id, 1); }
static void resumed(void *d, struct ext_idle_notification_v1 *n) { bs_shared_event(EV_IDLE, ((Wait *)d)->id, 0); }
static const struct ext_idle_notification_v1_listener wait_listener = {idled, resumed};

// `own`: it looks only at the keyboard and the pointer, even if a program asks for the screen to stay on.
// -1 if the compositor does not offer it.
int32_t bs_idle_add(uint32_t id, uint32_t ms, int32_t own) {
    if (!idle_name || !bs_shared_seat() || (own && idle_version < 2)) return -1;
    if (!notifier) notifier = wl_registry_bind(registry, idle_name, &ext_idle_notifier_v1_interface, idle_version);
    Wait *w = calloc(1, sizeof *w);
    if (!w) return -1;
    w->id = id;
    w->it = own ? ext_idle_notifier_v1_get_input_idle_notification(notifier, ms, bs_shared_seat())
                : ext_idle_notifier_v1_get_idle_notification(notifier, ms, bs_shared_seat());
    ext_idle_notification_v1_add_listener(w->it, &wait_listener, w);
    w->next = waits;
    waits = w;
    return 0;
}
void bs_idle_remove(uint32_t id) {
    for (Wait **p = &waits; *p; p = &(*p)->next) if ((*p)->id == id) {
        Wait *w = *p;
        *p = w->next;
        ext_idle_notification_v1_destroy(w->it);
        free(w);
        return;
    }
}

static void pressed(void *d, struct hyprland_global_shortcut_v1 *s, uint32_t hi, uint32_t lo, uint32_t ns) { bs_shared_event(EV_SHORTCUT, ((Key *)d)->id, 1); }
static void released(void *d, struct hyprland_global_shortcut_v1 *s, uint32_t hi, uint32_t lo, uint32_t ns) { bs_shared_event(EV_SHORTCUT, ((Key *)d)->id, 0); }
static const struct hyprland_global_shortcut_v1_listener key_listener = {pressed, released};

// -1 if the compositor does not offer it, -2 if the name is taken: asking for it twice would end the connection.
int32_t bs_shortcut_add(uint32_t id, const uint8_t *name, size_t n, const uint8_t *about, size_t m) {
    char text[256];
    if (!keys_name) return -1;
    if (!keys) keys = wl_registry_bind(registry, keys_name, &hyprland_global_shortcuts_manager_v1_interface, 1);
    Key *k = calloc(1, sizeof *k);
    if (!k) return -1;
    if (n > sizeof k->name - 1) n = sizeof k->name - 1;
    if (m > sizeof text - 1) m = sizeof text - 1;
    memcpy(k->name, name, n);
    memcpy(text, about, m); text[m] = 0;
    for (Key *o = all_keys; o; o = o->next) if (!strcmp(o->name, k->name)) { free(k); return -2; }
    k->id = id;
    k->it = hyprland_global_shortcuts_manager_v1_register_shortcut(keys, k->name, "bloodshell", text, "");
    hyprland_global_shortcut_v1_add_listener(k->it, &key_listener, k);
    k->next = all_keys;
    all_keys = k;
    return 0;
}

// Forgets everything: the config that asked for it is gone.
void bs_session_clear(void) {
    while (waits) bs_idle_remove(waits->id);
    while (all_keys) {
        Key *k = all_keys;
        all_keys = k->next;
        hyprland_global_shortcut_v1_destroy(k->it);
        free(k);
    }
}
