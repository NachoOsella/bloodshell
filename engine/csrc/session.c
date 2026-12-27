// What the compositor knows about the whole session and not about one window: how long nobody has touched
// anything (ext-idle-notify), the keys it was told to pass on (hyprland-global-shortcuts), and who may take the
// focus (xdg-activation).
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <poll.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

#include "gen/ext-idle-notify-v1.h"
#include "gen/hyprland-global-shortcuts-v1.h"
#include "gen/xdg-activation-v1.h"
#include "wl.h"

// Who offers them. Each one connects the first time it is used.
static struct wl_registry *registry;
static uint32_t idle_name, idle_version, keys_name, activation_name;
static struct ext_idle_notifier_v1 *notifier;
static struct hyprland_global_shortcuts_manager_v1 *keys;
void bs_session_global(struct wl_registry *r, uint32_t name, const char *iface, uint32_t v) {
    if (!strcmp(iface, ext_idle_notifier_v1_interface.name)) { idle_name = name; idle_version = v < 2 ? v : 2; }
    else if (!strcmp(iface, hyprland_global_shortcuts_manager_v1_interface.name)) keys_name = name;
    else if (!strcmp(iface, xdg_activation_v1_interface.name)) activation_name = name;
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

typedef struct { uint8_t *out; size_t cap; int32_t len; int done; } Permit;
static void permitted(void *d, struct xdg_activation_token_v1 *t, const char *text) {
    Permit *p = d;
    size_t n = strlen(text);
    if (n <= p->cap) { memcpy(p->out, text, n); p->len = (int32_t)n; }
    p->done = 1;
}
static const struct xdg_activation_token_v1_listener permit_listener = {permitted};

// The permission that a program needs to take the focus when it opens, or to bring its window to the front. It is given
// only for a click or a key of just now. It is answered at once: it waits for it, with a queue of its own so nothing
// else happens meanwhile, and never for more than 50 ms. Returns the length of the text, or 0 if there is none.
int32_t bs_permit(uint8_t *out, size_t cap) {
    static struct xdg_activation_v1 *activation;
    struct wl_display *dpy = bs_shared_display();
    struct wl_surface *on = NULL;
    uint32_t serial = activation_name && bs_shared_seat() ? bs_shared_input(&on) : 0;
    if (!serial) return 0;
    if (!activation) activation = wl_registry_bind(registry, activation_name, &xdg_activation_v1_interface, 1);
    struct wl_event_queue *q = wl_display_create_queue(dpy);
    struct xdg_activation_v1 *here = q ? wl_proxy_create_wrapper(activation) : NULL;
    if (!here) { if (q) wl_event_queue_destroy(q); return 0; }
    wl_proxy_set_queue((struct wl_proxy *)here, q);
    struct xdg_activation_token_v1 *t = xdg_activation_v1_get_activation_token(here);
    Permit p = {out, cap, 0, 0};
    xdg_activation_token_v1_add_listener(t, &permit_listener, &p);
    xdg_activation_token_v1_set_serial(t, serial, bs_shared_seat());
    if (on) xdg_activation_token_v1_set_surface(t, on);
    xdg_activation_token_v1_commit(t);
    struct timespec start, now;
    clock_gettime(CLOCK_MONOTONIC, &start);
    for (int left = 50; !p.done && left > 0;) {
        if (wl_display_prepare_read_queue(dpy, q) != 0) { if (wl_display_dispatch_queue_pending(dpy, q) < 0) break; continue; }
        wl_display_flush(dpy);
        struct pollfd f = {.fd = wl_display_get_fd(dpy), .events = POLLIN};
        if (poll(&f, 1, left) > 0) { if (wl_display_read_events(dpy) < 0) break; }
        else wl_display_cancel_read(dpy);
        if (wl_display_dispatch_queue_pending(dpy, q) < 0) break;
        clock_gettime(CLOCK_MONOTONIC, &now);
        left = 50 - (int)((now.tv_sec - start.tv_sec) * 1000 + (now.tv_nsec - start.tv_nsec) / 1000000);
    }
    xdg_activation_token_v1_destroy(t);
    wl_proxy_wrapper_destroy(here);
    wl_event_queue_destroy(q);
    return p.len;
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
