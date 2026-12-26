// The windows of other programs, with wlr-foreign-toplevel-management. It keeps the last thing the
// compositor said about each one; Blood reads them one at a time when EV_WINDOWS arrives.
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <stdlib.h>
#include <string.h>

#include "gen/wlr-foreign-toplevel-management-unstable-v1.h"
#include "wl.h"

typedef struct zwlr_foreign_toplevel_handle_v1 Handle;
typedef struct zwlr_foreign_toplevel_manager_v1 Manager;
typedef struct Win {
    struct Win *next;
    Handle *handle;
    uint32_t id;
    uint32_t states;  // a bit per zwlr_foreign_toplevel_handle_v1_state
    int32_t ready;
    Handle *parent;
    char *title, *app;
    struct wl_output *outs[8];
} Win;

// Who offers it. It connects only when needed: so nobody gets notifications it did not ask for.
static struct wl_registry *registry;
static uint32_t global, version;
void bs_windows_global(struct wl_registry *r, uint32_t name, const char *iface, uint32_t v) {
    if (strcmp(iface, zwlr_foreign_toplevel_manager_v1_interface.name)) return;
    registry = r;
    global = name;
    version = v < 3 ? v : 3;
}

static Manager *mgr;
static Win *list;  // in the order they appeared
static uint32_t last_id;
static int told;  // an event Blood has not read yet: a program that retitles a lot stops piling up

static void tell(void) {
    if (!told) bs_shared_event(EV_WINDOWS, 0, 0);
    told = 1;
}
static void set(char **to, const char *text) {
    free(*to);
    *to = strdup(text);
}
static void w_title(void *d, Handle *h, const char *t) { set(&((Win *)d)->title, t); }
static void w_app(void *d, Handle *h, const char *t) { set(&((Win *)d)->app, t); }
static void w_enter(void *d, Handle *h, struct wl_output *o) {
    Win *w = d;
    for (int i = 0; i < 8; i++) if (!w->outs[i]) { w->outs[i] = o; return; }
}
static void w_leave(void *d, Handle *h, struct wl_output *o) {
    Win *w = d;
    int n = 0;
    for (int i = 0; i < 8; i++) if (w->outs[i] && w->outs[i] != o) w->outs[n++] = w->outs[i];
    while (n < 8) w->outs[n++] = NULL;
}
static void w_state(void *d, Handle *h, struct wl_array *states) {
    uint32_t *s;
    ((Win *)d)->states = 0;
    wl_array_for_each(s, states) if (*s < 32) ((Win *)d)->states |= 1u << *s;
}
static void w_done(void *d, Handle *h) {
    ((Win *)d)->ready = 1;
    tell();
}
static void drop(Win *w) {
    for (Win **p = &list; *p; p = &(*p)->next) if (*p == w) { *p = w->next; break; }
    for (Win *o = list; o; o = o->next) if (o->parent == w->handle) o->parent = NULL;
    zwlr_foreign_toplevel_handle_v1_destroy(w->handle);
    free(w->title);
    free(w->app);
    free(w);
}
static void w_closed(void *d, Handle *h) {
    drop(d);
    tell();
}
static void w_parent(void *d, Handle *h, Handle *p) { ((Win *)d)->parent = p; }
static const struct zwlr_foreign_toplevel_handle_v1_listener win_listener = {w_title, w_app, w_enter, w_leave, w_state, w_done, w_closed, w_parent};

static void m_toplevel(void *d, Manager *m, Handle *h) {
    Win *w = m == mgr ? calloc(1, sizeof *w) : NULL;
    if (!w) { zwlr_foreign_toplevel_handle_v1_destroy(h); return; }  // it arrived after watching stopped
    w->handle = h;
    w->id = ++last_id;
    Win **end = &list;
    while (*end) end = &(*end)->next;
    *end = w;
    zwlr_foreign_toplevel_handle_v1_add_listener(h, &win_listener, w);
}
static void m_finished(void *d, Manager *m) {
    zwlr_foreign_toplevel_manager_v1_destroy(m);
    if (m == mgr) mgr = NULL;
}
static const struct zwlr_foreign_toplevel_manager_v1_listener mgr_listener = {m_toplevel, m_finished};

// -1 if the compositor does not offer it.
int32_t bs_windows_open(void) {
    if (mgr) return 0;
    if (!registry) return -1;
    mgr = wl_registry_bind(registry, global, &zwlr_foreign_toplevel_manager_v1_interface, version);
    zwlr_foreign_toplevel_manager_v1_add_listener(mgr, &mgr_listener, NULL);
    return 0;
}
void bs_windows_close(void) {
    while (list) drop(list);
    if (mgr) zwlr_foreign_toplevel_manager_v1_stop(mgr);  // it is destroyed when `finished` arrives
    mgr = NULL;
}

Handle *bs_windows_handle(uint32_t id) {
    for (Win *w = list; w; w = w->next) if (w->id == id) return w->handle;
    return NULL;
}
// `twin`: how many before it have the same title and program.
const char *bs_windows_name(uint32_t id, int which, int *twin) {
    Win *w = list;
    while (w && w->id != id) w = w->next;
    if (!w) return NULL;
    *twin = 0;
    for (Win *o = list; o != w; o = o->next)
        if (!strcmp(o->title ? o->title : "", w->title ? w->title : "") && !strcmp(o->app ? o->app : "", w->app ? w->app : "")) ++*twin;
    const char *t = which ? w->app : w->title;
    return t ? t : "";
}

static Win *at(int32_t i) {
    Win *w = list;
    for (; w; w = w->next) if (w->ready && i-- == 0) return w;
    return NULL;
}
// The id of window number `i`, or 0 if there are not that many. In `out`, its states and the id of its parent.
uint32_t bs_windows_get(int32_t i, uint32_t *out, size_t n) {
    Win *w = at(i);
    told = 0;
    if (w && n > 1) {
        out[0] = w->states;
        out[1] = 0;
        for (Win *o = list; o && w->parent; o = o->next) if (o->handle == w->parent) out[1] = o->id;
    }
    return w ? w->id : 0;
}
// `which`: 0 title, 1 program, 2 onwards its monitors. Length of the text; 0 if there is none.
int32_t bs_windows_text(int32_t i, int32_t which, uint8_t *out, size_t cap) {
    Win *w = at(i);
    const char *t = NULL;
    if (w && which == 0) t = w->title;
    else if (w && which == 1) t = w->app;
    else if (w && which < 10 && w->outs[which - 2]) t = bs_shared_output_name(w->outs[which - 2]);
    size_t n = t ? strlen(t) : 0;
    if (n > cap) n = cap;
    if (n) memcpy(out, t, n);
    return (int32_t)n;
}
enum { ASK_FOCUS, ASK_CLOSE, ASK_MAXIMIZE, ASK_MINIMIZE, ASK_FULLSCREEN };
void bs_windows_ask(uint32_t id, int32_t what, int32_t on) {
    for (Win *w = list; w; w = w->next) if (w->id == id) {
        Handle *h = w->handle;
        if (what == ASK_CLOSE) zwlr_foreign_toplevel_handle_v1_close(h);
        else if (what == ASK_MAXIMIZE) (on ? zwlr_foreign_toplevel_handle_v1_set_maximized : zwlr_foreign_toplevel_handle_v1_unset_maximized)(h);
        else if (what == ASK_MINIMIZE) (on ? zwlr_foreign_toplevel_handle_v1_set_minimized : zwlr_foreign_toplevel_handle_v1_unset_minimized)(h);
        else if (what == ASK_FULLSCREEN && version >= 2) {
            if (on) zwlr_foreign_toplevel_handle_v1_set_fullscreen(h, NULL);
            else zwlr_foreign_toplevel_handle_v1_unset_fullscreen(h);
        } else if (what == ASK_FOCUS && bs_shared_seat()) zwlr_foreign_toplevel_handle_v1_activate(h, bs_shared_seat());
    }
}
