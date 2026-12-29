// Copies an output to a PPM file, or an output or a foreign window to a small picture that is renewed when
// what it shows changes. It uses ext-image-copy-capture and, if the compositor lacks it, wlr-screencopy, or
// hyprland-toplevel-export for windows. It is in C because they all report through callbacks, like the rest of
// libwayland, and because shrinking a whole screen ten times per second has to be cheap.
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#include "gen/ext-foreign-toplevel-list-v1.h"
#include "gen/ext-image-capture-source-v1.h"
#include "gen/ext-image-copy-capture-v1.h"
#include "gen/hyprland-toplevel-export-v1.h"
#include "gen/wlr-screencopy-unstable-v1.h"
#include "wl.h"

static struct ext_output_image_capture_source_manager_v1 *sources;
static struct ext_image_copy_capture_manager_v1 *copier;
static struct zwlr_screencopy_manager_v1 *screencopy;
// Those for windows connect the first time a window is shown.
static struct wl_registry *registry;
static uint32_t names_name, window_name, export_name;
static struct ext_foreign_toplevel_image_capture_source_manager_v1 *window_sources;
static struct hyprland_toplevel_export_manager_v1 *exporter;

void bs_capture_global(struct wl_registry *r, uint32_t name, const char *iface, uint32_t v) {
    if (!strcmp(iface, ext_output_image_capture_source_manager_v1_interface.name))
        sources = wl_registry_bind(r, name, &ext_output_image_capture_source_manager_v1_interface, 1);
    else if (!strcmp(iface, ext_image_copy_capture_manager_v1_interface.name))
        copier = wl_registry_bind(r, name, &ext_image_copy_capture_manager_v1_interface, 1);
    else if (!strcmp(iface, zwlr_screencopy_manager_v1_interface.name))
        screencopy = wl_registry_bind(r, name, &zwlr_screencopy_manager_v1_interface, v < 3 ? v : 3);
    else if (!strcmp(iface, ext_foreign_toplevel_list_v1_interface.name)) names_name = name;
    else if (!strcmp(iface, ext_foreign_toplevel_image_capture_source_manager_v1_interface.name)) window_name = name;
    else if (!strcmp(iface, hyprland_toplevel_export_manager_v1_interface.name) && v >= 2) export_name = name;
    registry = r;
}

typedef struct Job {
    struct Job *next;  // only the pictures
    uint32_t id;
    int live, box_w, box_h, cover, asked, resized, shown;
    uint8_t *small;
    int32_t small_w, small_h;
    uint32_t window;
    int32_t output;
    struct hyprland_toplevel_export_frame_v1 *hypr;
    char path[512];
    struct ext_image_capture_source_v1 *source;
    struct ext_image_copy_capture_session_v1 *session;
    struct ext_image_copy_capture_frame_v1 *frame;
    struct zwlr_screencopy_frame_v1 *wlr;
    struct wl_buffer *buf;
    uint8_t *px;
    size_t len;
    int32_t w, h, stride, transform;
    uint32_t format;
    int has_format, flipped, started;
} Job;
static uint32_t next_id;

// 4-byte formats we know how to read: where the red is and whether the blue comes first.
static int known(uint32_t f) {
    return f == WL_SHM_FORMAT_XRGB8888 || f == WL_SHM_FORMAT_ARGB8888 || f == WL_SHM_FORMAT_XBGR8888 || f == WL_SHM_FORMAT_ABGR8888;
}

// Where in the buffer is the point `x`, `y` of the picture, which measures `w` by `h`.
static inline const uint8_t *point(const Job *j, int w, int h, int x, int y) {
    int sx = x, sy = y;
    switch (j->transform) {  // as wl_output numbers them
        case 1: sx = y; sy = j->h - 1 - x; break;
        case 2: sx = w - 1 - x; sy = h - 1 - y; break;
        case 3: sx = j->w - 1 - y; sy = x; break;
        case 4: sx = w - 1 - x; break;
        case 5: sx = y; sy = x; break;
        case 6: sy = h - 1 - y; break;
        case 7: sx = j->w - 1 - y; sy = j->h - 1 - x; break;
    }
    if (j->flipped) sy = j->h - 1 - sy;
    return j->px + (size_t)sy * (size_t)j->stride + (size_t)sx * 4;
}
static int red_at(const Job *j) { return j->format == WL_SHM_FORMAT_XBGR8888 || j->format == WL_SHM_FORMAT_ABGR8888 ? 0 : 2; }

static int save(Job *j) {
    // A turn of 90 or 270 degrees swaps width and height.
    int turned = j->transform & 1, w = turned ? j->h : j->w, h = turned ? j->w : j->h;
    int red = red_at(j);
    size_t row_len = (size_t)w * 3;
    // Row by row: a whole 4K picture would take 24 MB.
    uint8_t *row = malloc(row_len);
    if (!row) return 0;
    ptrdiff_t right = w > 1 ? point(j, w, h, 1, 0) - point(j, w, h, 0, 0) : 0;
    FILE *f = fopen(j->path, "wbe");
    int ok = f && fprintf(f, "P6\n%d %d\n255\n", w, h) > 0;
    for (int y = 0; ok && y < h; y++) {
        const uint8_t *s = point(j, w, h, 0, y);
        uint8_t *p = row;
        for (int x = 0; x < w; x++, s += right, p += 3) { p[0] = s[red]; p[1] = s[1]; p[2] = s[2 - red]; }
        ok = fwrite(row, 1, row_len, f) == row_len;
    }
    if (f && fclose(f) != 0) ok = 0;
    free(row);
    return ok;
}

// Shrinks what arrived to the size it is shown at. Each pixel is the average of up to 16 of the original.
static int shrink(Job *j, int *full_w, int *full_h) {
    int turned = j->transform & 1, w = turned ? j->h : j->w, h = turned ? j->w : j->h;
    float kx = (float)j->box_w / (float)w, ky = (float)j->box_h / (float)h;
    float k = j->cover ? (kx > ky ? kx : ky) : (kx < ky ? kx : ky);
    int sw = (int)((float)w * k + 0.5f), sh = (int)((float)h * k + 0.5f);
    if (sw < 1) sw = 1;
    if (sh < 1) sh = 1;
    if (sw != j->small_w || sh != j->small_h || !j->small) {
        free(j->small);
        j->small = malloc((size_t)sw * (size_t)sh * 4);
        j->small_w = sw; j->small_h = sh;
        if (!j->small) return 0;
    }
    // From one point to the next there is always the same distance, whichever way the monitor is turned.
    const uint8_t *zero = point(j, w, h, 0, 0);
    ptrdiff_t right = w > 1 ? point(j, w, h, 1, 0) - zero : 0, down = h > 1 ? point(j, w, h, 0, 1) - zero : 0;
    int red = red_at(j), clear = j->format == WL_SHM_FORMAT_ARGB8888 || j->format == WL_SHM_FORMAT_ABGR8888;
    int nx = w / sw, ny = h / sh;
    nx = nx < 1 ? 1 : nx > 4 ? 4 : nx;
    ny = ny < 1 ? 1 : ny > 4 ? 4 : ny;
    size_t count = (size_t)sw * (size_t)nx;
    // A preview is made many times a second: keep the offsets on the stack when they fit.
    ptrdiff_t stack_at[4096], *at = count <= sizeof stack_at / sizeof *stack_at ? stack_at : malloc(count * sizeof *at);
    if (!at) return 0;
    for (int64_t i = 0; i < (int64_t)count; i++) at[i] = (ptrdiff_t)((i * 2 + 1) * w / (2 * sw * nx)) * right;
    uint8_t *p = j->small;
    for (int y = 0; y < sh; y++) {
        const uint8_t *row[4];
        for (int v = 0; v < ny; v++) row[v] = zero + (ptrdiff_t)(((int64_t)(y * ny + v) * 2 + 1) * h / (2 * sh * ny)) * down;
        for (int x = 0; x < sw; x++) {
            uint32_t r = 0, g = 0, b = 0, a = 0;
            for (int v = 0; v < ny; v++)
                for (int u = 0; u < nx; u++) {
                    const uint8_t *s = row[v] + at[x * nx + u];
                    r += s[red]; g += s[1]; b += s[2 - red]; a += s[3];
                }
            uint32_t n = (uint32_t)(nx * ny);
            if (!clear) a = 255 * n;
            // The buffer brings its colors already multiplied by the alpha, and Blood wants them loose.
            uint32_t d = a ? a : 1;
#define LOOSE(c) (uint8_t)((c) * 255 / d > 255 ? 255 : (c) * 255 / d)
            *p++ = LOOSE(r); *p++ = LOOSE(g); *p++ = LOOSE(b); *p++ = (uint8_t)(a / n);
#undef LOOSE
        }
    }
    if (at != stack_at) free(at);
    *full_w = w; *full_h = h;
    return 1;
}

static void drop_buffer(Job *j) {
    if (j->buf) wl_buffer_destroy(j->buf);
    if (j->px) munmap(j->px, j->len);
    j->buf = NULL;
    j->px = NULL;
}
static void drop_frame(Job *j) {
    if (j->frame) ext_image_copy_capture_frame_v1_destroy(j->frame);
    if (j->wlr) zwlr_screencopy_frame_v1_destroy(j->wlr);
    if (j->hypr) hyprland_toplevel_export_frame_v1_destroy(j->hypr);
    j->frame = NULL;
    j->wlr = NULL;
    j->hypr = NULL;
}

static void finish(Job *j, int ok) {
    if (j->live) {
        // It stays open, with its buffer, waiting for bs_live_next.
        int w = 0, h = 0;
        if (ok) ok = shrink(j, &w, &h);
        drop_frame(j);
        j->asked = 0;
        j->shown |= ok;
        bs_shared_event(EV_LIVE, j->id, ok ? w : 0);
        return;
    }
    if (ok) ok = save(j);
    drop_frame(j);
    if (j->session) ext_image_copy_capture_session_v1_destroy(j->session);
    if (j->source) ext_image_capture_source_v1_destroy(j->source);
    drop_buffer(j);
    bs_shared_event(EV_CAPTURE, j->id, ok);
    free(j);
}

static int make_buffer(Job *j) {
    if (!j->has_format || j->w <= 0 || j->h <= 0) return 0;
    j->len = (size_t)j->stride * (size_t)j->h;
    int fd = memfd_create("bloodshell-capture", MFD_CLOEXEC);
    if (fd < 0) return 0;
    if (ftruncate(fd, (off_t)j->len) < 0) { close(fd); return 0; }
    void *px = mmap(NULL, j->len, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (px == MAP_FAILED) { close(fd); return 0; }
    j->px = px;
    struct wl_shm_pool *pool = wl_shm_create_pool(bs_shared_shm(), fd, (int32_t)j->len);
    j->buf = wl_shm_pool_create_buffer(pool, 0, j->w, j->h, j->stride, j->format);
    wl_shm_pool_destroy(pool);
    close(fd);
    return 1;
}

// --- ext-image-copy-capture ---
static void f_transform(void *d, struct ext_image_copy_capture_frame_v1 *f, uint32_t t) { ((Job *)d)->transform = (int32_t)t; }
static void f_damage(void *d, struct ext_image_copy_capture_frame_v1 *f, int32_t x, int32_t y, int32_t w, int32_t h) {}
static void f_time(void *d, struct ext_image_copy_capture_frame_v1 *f, uint32_t a, uint32_t b, uint32_t c) {}
static void f_ready(void *d, struct ext_image_copy_capture_frame_v1 *f) { finish(d, 1); }
static void ask_frame(Job *j);
static void f_failed(void *d, struct ext_image_copy_capture_frame_v1 *f, uint32_t why) {
    Job *j = d;
    // What it shows changed size: the new one was already announced.
    if (j->live && why == EXT_IMAGE_COPY_CAPTURE_FRAME_V1_FAILURE_REASON_BUFFER_CONSTRAINTS && j->resized) { drop_frame(j); ask_frame(j); return; }
    finish(j, 0);
}
static const struct ext_image_copy_capture_frame_v1_listener frame_listener = {f_transform, f_damage, f_time, f_ready, f_failed};

static void s_size(void *d, struct ext_image_copy_capture_session_v1 *s, uint32_t w, uint32_t h) {
    ((Job *)d)->w = (int32_t)w; ((Job *)d)->h = (int32_t)h;
}
static void s_shm(void *d, struct ext_image_copy_capture_session_v1 *s, uint32_t f) {
    Job *j = d;
    if (!j->has_format && known(f)) { j->format = f; j->has_format = 1; }
}
static void s_device(void *d, struct ext_image_copy_capture_session_v1 *s, struct wl_array *a) {}
static void s_dmabuf(void *d, struct ext_image_copy_capture_session_v1 *s, uint32_t f, struct wl_array *a) {}
static void s_done(void *d, struct ext_image_copy_capture_session_v1 *s) {
    Job *j = d;
    j->resized = j->started;
    if (j->started) return;
    j->started = 1;
    ask_frame(j);
}
static void ask_frame(Job *j) {
    if (j->resized) drop_buffer(j);
    j->resized = 0;
    j->stride = j->w * 4;
    if (!j->buf && !make_buffer(j)) { finish(j, 0); return; }
    j->frame = ext_image_copy_capture_session_v1_create_frame(j->session);
    ext_image_copy_capture_frame_v1_add_listener(j->frame, &frame_listener, j);
    ext_image_copy_capture_frame_v1_attach_buffer(j->frame, j->buf);
    ext_image_copy_capture_frame_v1_damage_buffer(j->frame, 0, 0, j->w, j->h);
    ext_image_copy_capture_frame_v1_capture(j->frame);
}
static void s_stopped(void *d, struct ext_image_copy_capture_session_v1 *s) { finish(d, 0); }
static const struct ext_image_copy_capture_session_v1_listener session_listener = {s_size, s_shm, s_device, s_dmabuf, s_done, s_stopped};

// --- wlr-screencopy ---
static void copy(Job *j) {
    if (j->started) return;
    j->started = 1;
    if (!j->buf && !make_buffer(j)) { finish(j, 0); return; }
    // From the second one on, it answers when something changes.
    if (j->hypr) hyprland_toplevel_export_frame_v1_copy(j->hypr, j->buf, !j->shown);
    else if (j->shown && zwlr_screencopy_frame_v1_get_version(j->wlr) >= 2) zwlr_screencopy_frame_v1_copy_with_damage(j->wlr, j->buf);
    else zwlr_screencopy_frame_v1_copy(j->wlr, j->buf);
}
static void offer(Job *j, uint32_t format, uint32_t w, uint32_t h, uint32_t stride) {
    if (j->has_format || !known(format)) return;
    if (j->buf && (j->w != (int32_t)w || j->h != (int32_t)h || j->stride != (int32_t)stride || j->format != format)) drop_buffer(j);
    j->format = format; j->has_format = 1;
    j->w = (int32_t)w; j->h = (int32_t)h; j->stride = (int32_t)stride;
}
static void w_buffer(void *d, struct zwlr_screencopy_frame_v1 *f, uint32_t format, uint32_t w, uint32_t h, uint32_t stride) {
    Job *j = d;
    offer(j, format, w, h, stride);
    // Before version 3 there is no event saying that the list of formats ended.
    if (zwlr_screencopy_frame_v1_get_version(f) < 3) copy(j);
}
static void w_flags(void *d, struct zwlr_screencopy_frame_v1 *f, uint32_t flags) { ((Job *)d)->flipped = (flags & ZWLR_SCREENCOPY_FRAME_V1_FLAGS_Y_INVERT) != 0; }
static void w_ready(void *d, struct zwlr_screencopy_frame_v1 *f, uint32_t a, uint32_t b, uint32_t c) {
    Job *j = d;
    if (j->live) bs_shared_output(j->output, &j->transform);  // it may have been turned while waiting
    finish(j, 1);
}
static void w_failed(void *d, struct zwlr_screencopy_frame_v1 *f) { finish(d, 0); }
static void w_damage(void *d, struct zwlr_screencopy_frame_v1 *f, uint32_t x, uint32_t y, uint32_t w, uint32_t h) {}
static void w_dmabuf(void *d, struct zwlr_screencopy_frame_v1 *f, uint32_t format, uint32_t w, uint32_t h) {}
static void w_done(void *d, struct zwlr_screencopy_frame_v1 *f) { copy(d); }
static const struct zwlr_screencopy_frame_v1_listener wlr_listener = {w_buffer, w_flags, w_ready, w_failed, w_damage, w_dmabuf, w_done};

// Requests the copy. The result arrives as EV_CAPTURE with the returned number; 0 if it cannot be done.
uint32_t bs_capture(int32_t output, const uint8_t *path, size_t n) {
    int32_t transform = 0;
    struct wl_output *out = bs_shared_output(output, &transform);
    Job *j = out && n < sizeof(((Job *)0)->path) ? calloc(1, sizeof *j) : NULL;
    if (!j) return 0;
    memcpy(j->path, path, n);
    j->id = ++next_id;
    if (sources && copier) {
        j->source = ext_output_image_capture_source_manager_v1_create_source(sources, out);
        j->session = ext_image_copy_capture_manager_v1_create_session(copier, j->source, 0);
        ext_image_copy_capture_session_v1_add_listener(j->session, &session_listener, j);
    } else if (screencopy) {
        j->transform = transform;
        j->wlr = zwlr_screencopy_manager_v1_capture_output(screencopy, 0, out);
        zwlr_screencopy_frame_v1_add_listener(j->wlr, &wlr_listener, j);
    } else {
        free(j);
        return 0;
    }
    return next_id;
}

// --- hyprland-toplevel-export ---
static void h_buffer(void *d, struct hyprland_toplevel_export_frame_v1 *f, uint32_t format, uint32_t w, uint32_t h, uint32_t stride) { offer(d, format, w, h, stride); }
static void h_damage(void *d, struct hyprland_toplevel_export_frame_v1 *f, uint32_t x, uint32_t y, uint32_t w, uint32_t h) {}
static void h_flags(void *d, struct hyprland_toplevel_export_frame_v1 *f, uint32_t flags) { ((Job *)d)->flipped = (flags & HYPRLAND_TOPLEVEL_EXPORT_FRAME_V1_FLAGS_Y_INVERT) != 0; }
static void h_ready(void *d, struct hyprland_toplevel_export_frame_v1 *f, uint32_t a, uint32_t b, uint32_t c) { finish(d, 1); }
static void h_failed(void *d, struct hyprland_toplevel_export_frame_v1 *f) { finish(d, 0); }
static void h_dmabuf(void *d, struct hyprland_toplevel_export_frame_v1 *f, uint32_t format, uint32_t w, uint32_t h) {}
static void h_done(void *d, struct hyprland_toplevel_export_frame_v1 *f) { copy(d); }
static const struct hyprland_toplevel_export_frame_v1_listener hypr_listener = {h_buffer, h_damage, h_flags, h_ready, h_failed, h_dmabuf, h_done};

// --- the list ext-image-copy-capture takes windows from ---
// It has no relation with the one of windows.c: they are paired by title and program and, among equals, by order.
typedef struct Name { struct Name *next; struct ext_foreign_toplevel_handle_v1 *handle; char title[256], app[128]; } Name;
static Name *all_names;
static struct ext_foreign_toplevel_list_v1 *names;
static void n_closed(void *d, struct ext_foreign_toplevel_handle_v1 *h) {
    for (Name **p = &all_names; *p; p = &(*p)->next) if (*p == d) { *p = (*p)->next; break; }
    ext_foreign_toplevel_handle_v1_destroy(h);
    free(d);
}
static void n_done(void *d, struct ext_foreign_toplevel_handle_v1 *h) {}
static void n_title(void *d, struct ext_foreign_toplevel_handle_v1 *h, const char *t) { snprintf(((Name *)d)->title, sizeof ((Name *)d)->title, "%s", t); }
static void n_app(void *d, struct ext_foreign_toplevel_handle_v1 *h, const char *t) { snprintf(((Name *)d)->app, sizeof ((Name *)d)->app, "%s", t); }
static void n_id(void *d, struct ext_foreign_toplevel_handle_v1 *h, const char *t) {}
static const struct ext_foreign_toplevel_handle_v1_listener name_listener = {n_closed, n_done, n_title, n_app, n_id};
static void l_toplevel(void *d, struct ext_foreign_toplevel_list_v1 *l, struct ext_foreign_toplevel_handle_v1 *h) {
    Name *n = calloc(1, sizeof *n), **end = &all_names;
    if (!n) { ext_foreign_toplevel_handle_v1_destroy(h); return; }
    n->handle = h;
    while (*end) end = &(*end)->next;
    *end = n;
    ext_foreign_toplevel_handle_v1_add_listener(h, &name_listener, n);
}
static void l_finished(void *d, struct ext_foreign_toplevel_list_v1 *l) {}
static const struct ext_foreign_toplevel_list_v1_listener names_listener = {l_toplevel, l_finished};

static struct ext_foreign_toplevel_handle_v1 *name_of(uint32_t window) {
    int twin = 0;
    const char *title = bs_windows_name(window, 0, &twin), *app = bs_windows_name(window, 1, &twin);
    if (!title || !app) return NULL;
    for (Name *n = all_names; n; n = n->next) if (!strncmp(n->title, title, sizeof n->title - 1) && !strncmp(n->app, app, sizeof n->app - 1) && twin-- == 0) return n->handle;
    return NULL;
}

// --- pictures ---
static Job *all_live;

// Which are open: a picture of an output (`window` 0) or of a foreign window. The first copy is requested with
// bs_live_next. 0 if there is no way now; for a window it may be found a moment later.
uint32_t bs_live_open(int32_t output, uint32_t window, int32_t w, int32_t h, int32_t cover) {
    int32_t transform = 0;
    struct wl_output *out = window ? NULL : bs_shared_output(output, &transform);
    struct ext_image_capture_source_v1 *source = NULL;
    if (window) {
        if (!bs_windows_handle(window)) return 0;
        if (export_name) {
            if (!exporter) exporter = wl_registry_bind(registry, export_name, &hyprland_toplevel_export_manager_v1_interface, 2);
        } else if (window_name && names_name && copier) {
            if (!names) {
                names = wl_registry_bind(registry, names_name, &ext_foreign_toplevel_list_v1_interface, 1);
                ext_foreign_toplevel_list_v1_add_listener(names, &names_listener, NULL);
                window_sources = wl_registry_bind(registry, window_name, &ext_foreign_toplevel_image_capture_source_manager_v1_interface, 1);
            }
            struct ext_foreign_toplevel_handle_v1 *n = name_of(window);
            if (!n) return 0;
            source = ext_foreign_toplevel_image_capture_source_manager_v1_create_source(window_sources, n);
        } else return 0;
    } else if (!out) return 0;
    else if (sources && copier) source = ext_output_image_capture_source_manager_v1_create_source(sources, out);
    else if (!screencopy) return 0;
    Job *j = calloc(1, sizeof *j);
    if (!j) { if (source) ext_image_capture_source_v1_destroy(source); return 0; }
    *j = (Job){.next = all_live, .id = ++next_id, .live = 1, .box_w = w, .box_h = h, .cover = cover, .window = window, .output = output, .source = source};
    all_live = j;
    return j->id;
}
static Job *live(uint32_t id) {
    Job *j = all_live;
    while (j && j->id != id) j = j->next;
    return j;
}
// Asks for the next copy, which arrives as EV_LIVE when what it shows has changed.
void bs_live_next(uint32_t id) {
    Job *j = live(id);
    if (!j || j->asked) return;
    j->asked = 1;
    if (j->source && !j->session) {
        j->session = ext_image_copy_capture_manager_v1_create_session(copier, j->source, 0);
        ext_image_copy_capture_session_v1_add_listener(j->session, &session_listener, j);
    } else if (j->session) ask_frame(j);
    else {
        j->has_format = j->started = 0;
        if (j->window) {
            struct zwlr_foreign_toplevel_handle_v1 *w = bs_windows_handle(j->window);
            if (!w) { finish(j, 0); return; }
            j->hypr = hyprland_toplevel_export_manager_v1_capture_toplevel_with_wlr_toplevel_handle(exporter, 0, w);
            hyprland_toplevel_export_frame_v1_add_listener(j->hypr, &hypr_listener, j);
        } else {
            struct wl_output *out = bs_shared_output(j->output, &j->transform);
            if (!out) { finish(j, 0); return; }
            j->wlr = zwlr_screencopy_manager_v1_capture_output(screencopy, 0, out);
            zwlr_screencopy_frame_v1_add_listener(j->wlr, &wlr_listener, j);
        }
    }
}
// Width and height of the last copy, already shrunk, and of the original.
void bs_live_size(uint32_t id, int32_t *out, size_t n) {
    Job *j = live(id);
    if (!j || n < 4) return;
    int turned = j->transform & 1;
    out[0] = j->small_w; out[1] = j->small_h;
    out[2] = turned ? j->h : j->w; out[3] = turned ? j->w : j->h;
}
// Its RGBA pixels.
void bs_live_read(uint32_t id, uint8_t *out, size_t n) {
    Job *j = live(id);
    if (j && j->small && n >= (size_t)j->small_w * (size_t)j->small_h * 4) memcpy(out, j->small, (size_t)j->small_w * (size_t)j->small_h * 4);
}
void bs_live_close(uint32_t id) {
    for (Job **p = &all_live; *p; p = &(*p)->next) if ((*p)->id == id) {
        Job *j = *p;
        *p = j->next;
        drop_frame(j);
        if (j->session) ext_image_copy_capture_session_v1_destroy(j->session);
        if (j->source) ext_image_capture_source_v1_destroy(j->source);
        drop_buffer(j);
        free(j->small);
        free(j);
        return;
    }
}
