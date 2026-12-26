// Copies an output to a PPM file. It uses ext-image-copy-capture and, if the compositor lacks it,
// wlr-screencopy. It is in C because both report through callbacks, like the rest of libwayland.
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>

#include "gen/ext-image-capture-source-v1.h"
#include "gen/ext-image-copy-capture-v1.h"
#include "gen/wlr-screencopy-unstable-v1.h"
#include "wl.h"

static struct ext_output_image_capture_source_manager_v1 *sources;
static struct ext_image_copy_capture_manager_v1 *copier;
static struct zwlr_screencopy_manager_v1 *screencopy;

void bs_capture_global(struct wl_registry *r, uint32_t name, const char *iface, uint32_t v) {
    if (!strcmp(iface, ext_output_image_capture_source_manager_v1_interface.name))
        sources = wl_registry_bind(r, name, &ext_output_image_capture_source_manager_v1_interface, 1);
    else if (!strcmp(iface, ext_image_copy_capture_manager_v1_interface.name))
        copier = wl_registry_bind(r, name, &ext_image_copy_capture_manager_v1_interface, 1);
    else if (!strcmp(iface, zwlr_screencopy_manager_v1_interface.name))
        screencopy = wl_registry_bind(r, name, &zwlr_screencopy_manager_v1_interface, v < 3 ? v : 3);
}

typedef struct {
    uint32_t id;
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

static int save(Job *j) {
    // A turn of 90 or 270 degrees swaps width and height.
    int turned = j->transform & 1, w = turned ? j->h : j->w, h = turned ? j->w : j->h;
    int red = j->format == WL_SHM_FORMAT_XBGR8888 || j->format == WL_SHM_FORMAT_ABGR8888 ? 0 : 2;
    size_t size = (size_t)w * (size_t)h * 3;
    uint8_t *out = malloc(size), *p = out;
    if (!out) return 0;
    for (int y = 0; y < h; y++)
        for (int x = 0; x < w; x++) {
            int sx = x, sy = y;
            switch (j->transform & 3) {
                case 1: sx = j->w - 1 - y; sy = x; break;
                case 2: sx = w - 1 - x; sy = h - 1 - y; break;
                case 3: sx = y; sy = j->h - 1 - x; break;
            }
            if (j->transform & 4) sx = j->w - 1 - sx;
            if (j->flipped) sy = j->h - 1 - sy;
            const uint8_t *s = j->px + (size_t)sy * (size_t)j->stride + (size_t)sx * 4;
            *p++ = s[red]; *p++ = s[1]; *p++ = s[2 - red];
        }
    FILE *f = fopen(j->path, "wbe");
    int ok = f && fprintf(f, "P6\n%d %d\n255\n", w, h) > 0 && fwrite(out, 1, size, f) == size;
    if (f && fclose(f) != 0) ok = 0;
    free(out);
    return ok;
}

static void finish(Job *j, int ok) {
    if (ok) ok = save(j);
    if (j->frame) ext_image_copy_capture_frame_v1_destroy(j->frame);
    if (j->session) ext_image_copy_capture_session_v1_destroy(j->session);
    if (j->source) ext_image_capture_source_v1_destroy(j->source);
    if (j->wlr) zwlr_screencopy_frame_v1_destroy(j->wlr);
    if (j->buf) wl_buffer_destroy(j->buf);
    if (j->px) munmap(j->px, j->len);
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
static void f_failed(void *d, struct ext_image_copy_capture_frame_v1 *f, uint32_t why) { finish(d, 0); }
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
    if (j->started) return;
    j->started = 1;
    j->stride = j->w * 4;
    if (!make_buffer(j)) { finish(j, 0); return; }
    j->frame = ext_image_copy_capture_session_v1_create_frame(s);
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
    if (!make_buffer(j)) { finish(j, 0); return; }
    zwlr_screencopy_frame_v1_copy(j->wlr, j->buf);
}
static void w_buffer(void *d, struct zwlr_screencopy_frame_v1 *f, uint32_t format, uint32_t w, uint32_t h, uint32_t stride) {
    Job *j = d;
    if (!j->has_format && known(format)) {
        j->format = format; j->has_format = 1;
        j->w = (int32_t)w; j->h = (int32_t)h; j->stride = (int32_t)stride;
    }
    // Before version 3 there is no event saying that the list of formats ended.
    if (zwlr_screencopy_frame_v1_get_version(f) < 3) copy(j);
}
static void w_flags(void *d, struct zwlr_screencopy_frame_v1 *f, uint32_t flags) { ((Job *)d)->flipped = (flags & ZWLR_SCREENCOPY_FRAME_V1_FLAGS_Y_INVERT) != 0; }
static void w_ready(void *d, struct zwlr_screencopy_frame_v1 *f, uint32_t a, uint32_t b, uint32_t c) { finish(d, 1); }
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
