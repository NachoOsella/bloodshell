// The workspaces of any compositor, with ext-workspace-v1. It keeps the last thing it said about each one;
// Blood reads them one at a time when EV_SPACES arrives.
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <stdlib.h>
#include <string.h>

#include "gen/ext-workspace-v1.h"
#include "wl.h"

typedef struct ext_workspace_manager_v1 Manager;
typedef struct Group {
    struct Group *next;
    struct ext_workspace_group_handle_v1 *handle;
    struct wl_output *outs[8];
} Group;
typedef struct Space {
    struct Space *next;
    struct ext_workspace_handle_v1 *handle;
    uint32_t id, state, place;
    char *name;
    Group *group;
} Space;

// Who offers it. It connects only when needed: so nobody gets notifications it did not ask for.
static struct wl_registry *registry;
static uint32_t global;
void bs_spaces_global(struct wl_registry *r, uint32_t name, const char *iface, uint32_t v) {
    if (strcmp(iface, ext_workspace_manager_v1_interface.name)) return;
    registry = r;
    global = name;
}

static Manager *mgr;
static Space *spaces;  // in the order they appeared
static Group *groups;
static uint32_t last_id;

static void s_id(void *d, struct ext_workspace_handle_v1 *h, const char *id) {}
static void s_name(void *d, struct ext_workspace_handle_v1 *h, const char *name) {
    Space *s = d;
    free(s->name);
    s->name = strdup(name);
}
// The first coordinate is the one that orders them in a row.
static void s_coordinates(void *d, struct ext_workspace_handle_v1 *h, struct wl_array *at) {
    ((Space *)d)->place = at->size >= sizeof(uint32_t) ? *(uint32_t *)at->data : 0;
}
static void s_state(void *d, struct ext_workspace_handle_v1 *h, uint32_t state) { ((Space *)d)->state = state; }
static void s_capabilities(void *d, struct ext_workspace_handle_v1 *h, uint32_t can) {}
static void drop_space(Space *s) {
    for (Space **p = &spaces; *p; p = &(*p)->next) if (*p == s) { *p = s->next; break; }
    ext_workspace_handle_v1_destroy(s->handle);
    free(s->name);
    free(s);
}
static void s_removed(void *d, struct ext_workspace_handle_v1 *h) { drop_space(d); }
static const struct ext_workspace_handle_v1_listener space_listener = {s_id, s_name, s_coordinates, s_state, s_capabilities, s_removed};

static void g_capabilities(void *d, struct ext_workspace_group_handle_v1 *h, uint32_t can) {}
static void g_output_enter(void *d, struct ext_workspace_group_handle_v1 *h, struct wl_output *o) {
    Group *g = d;
    for (int i = 0; i < 8; i++) if (!g->outs[i]) { g->outs[i] = o; return; }
}
static void g_output_leave(void *d, struct ext_workspace_group_handle_v1 *h, struct wl_output *o) {
    Group *g = d;
    int n = 0;
    for (int i = 0; i < 8; i++) if (g->outs[i] && g->outs[i] != o) g->outs[n++] = g->outs[i];
    while (n < 8) g->outs[n++] = NULL;
}
static void g_enter(void *d, struct ext_workspace_group_handle_v1 *h, struct ext_workspace_handle_v1 *w) {
    for (Space *s = spaces; s; s = s->next) if (s->handle == w) s->group = d;
}
static void g_leave(void *d, struct ext_workspace_group_handle_v1 *h, struct ext_workspace_handle_v1 *w) {
    for (Space *s = spaces; s; s = s->next) if (s->handle == w && s->group == d) s->group = NULL;
}
static void drop_group(Group *g) {
    for (Group **p = &groups; *p; p = &(*p)->next) if (*p == g) { *p = g->next; break; }
    for (Space *s = spaces; s; s = s->next) if (s->group == g) s->group = NULL;
    ext_workspace_group_handle_v1_destroy(g->handle);
    free(g);
}
static void g_removed(void *d, struct ext_workspace_group_handle_v1 *h) { drop_group(d); }
static const struct ext_workspace_group_handle_v1_listener group_listener = {g_capabilities, g_output_enter, g_output_leave, g_enter, g_leave, g_removed};

static void m_group(void *d, Manager *m, struct ext_workspace_group_handle_v1 *h) {
    Group *g = m == mgr ? calloc(1, sizeof *g) : NULL;
    if (!g) { ext_workspace_group_handle_v1_destroy(h); return; }  // it arrived after watching stopped
    g->handle = h;
    g->next = groups;
    groups = g;
    ext_workspace_group_handle_v1_add_listener(h, &group_listener, g);
}
static void m_space(void *d, Manager *m, struct ext_workspace_handle_v1 *h) {
    Space *s = m == mgr ? calloc(1, sizeof *s) : NULL;
    if (!s) { ext_workspace_handle_v1_destroy(h); return; }
    s->handle = h;
    s->id = ++last_id;
    Space **end = &spaces;
    while (*end) end = &(*end)->next;
    *end = s;
    ext_workspace_handle_v1_add_listener(h, &space_listener, s);
}
static void m_done(void *d, Manager *m) { if (m == mgr) bs_shared_event(EV_SPACES, 0, 0); }
static void m_finished(void *d, Manager *m) {
    ext_workspace_manager_v1_destroy(m);
    if (m == mgr) mgr = NULL;
}
static const struct ext_workspace_manager_v1_listener mgr_listener = {m_group, m_space, m_done, m_finished};

// -1 if the compositor does not offer it.
int32_t bs_spaces_open(void) {
    if (mgr) return 0;
    if (!registry) return -1;
    mgr = wl_registry_bind(registry, global, &ext_workspace_manager_v1_interface, 1);
    ext_workspace_manager_v1_add_listener(mgr, &mgr_listener, NULL);
    return 0;
}
void bs_spaces_close(void) {
    while (spaces) drop_space(spaces);
    while (groups) drop_group(groups);
    if (mgr) ext_workspace_manager_v1_stop(mgr);  // it is destroyed when `finished` arrives
    mgr = NULL;
}

static Space *at(int32_t i) {
    Space *s = spaces;
    while (s && i-- > 0) s = s->next;
    return s;
}
// The id of workspace number `i`, or 0 if there are not that many. In `out`, its states and its place in the row.
uint32_t bs_spaces_get(int32_t i, uint32_t *out, size_t n) {
    Space *s = at(i);
    if (s && n > 1) { out[0] = s->state; out[1] = s->place; }
    return s ? s->id : 0;
}
// `which`: 0 name, 1 onwards the monitors that share it. Length of the text; 0 if there is none.
int32_t bs_spaces_text(int32_t i, int32_t which, uint8_t *out, size_t cap) {
    Space *s = at(i);
    const char *t = NULL;
    if (s && which == 0) t = s->name;
    else if (s && s->group && which < 9 && s->group->outs[which - 1]) t = bs_shared_output_name(s->group->outs[which - 1]);
    size_t n = t ? strlen(t) : 0;
    if (n > cap) n = cap;
    if (n) memcpy(out, t, n);
    return (int32_t)n;
}
void bs_spaces_focus(uint32_t id) {
    for (Space *s = spaces; s && mgr; s = s->next) if (s->id == id) {
        ext_workspace_handle_v1_activate(s->handle);
        ext_workspace_manager_v1_commit(mgr);
    }
}
