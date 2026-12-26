// Waits for a pixel on the screen to take a color, watching what the compositor composes.
// Usage: pixelwait X Y RRGGBB MAX_MS [different]
// Prints "ready" once it is already watching, then the instant (CLOCK_MONOTONIC, ns) when it saw it.
// It is the same for any program: it does not depend on what the program says about itself.
#define _GNU_SOURCE
#include <poll.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#include <wayland-client.h>
#include "wlr-screencopy.h"

static struct wl_shm *shm;
static struct wl_output *output;
static struct zwlr_screencopy_manager_v1 *mgr;
static struct wl_buffer *buffer;
static uint32_t *pixels, format;
static int done, failed, want_copy;
static int64_t now(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec * 1000000000LL + t.tv_nsec; }

static void on_buffer(void *d, struct zwlr_screencopy_frame_v1 *f, uint32_t fmt, uint32_t w, uint32_t h, uint32_t stride) {
    if (!buffer) {
        int fd = memfd_create("pixelwait", MFD_CLOEXEC);
        size_t n = stride * h;
        if (ftruncate(fd, (off_t)n)) exit(1);
        pixels = mmap(NULL, n, PROT_READ, MAP_SHARED, fd, 0);
        struct wl_shm_pool *p = wl_shm_create_pool(shm, fd, (int32_t)n);
        buffer = wl_shm_pool_create_buffer(p, 0, (int32_t)w, (int32_t)h, (int32_t)stride, fmt);
        format = fmt;
    }
    want_copy = 1;
}
/* The pixel as RRGGBB. When the card composes, the red and the blue can come the other way round. */
static uint32_t pixel(void) {
    uint32_t v = pixels[0] & 0xffffff;
    if (format == WL_SHM_FORMAT_XBGR8888 || format == WL_SHM_FORMAT_ABGR8888) v = (v & 0xff) << 16 | (v & 0xff00) | v >> 16;
    return v;
}
static void on_flags(void *d, struct zwlr_screencopy_frame_v1 *f, uint32_t v) {}
static void on_ready(void *d, struct zwlr_screencopy_frame_v1 *f, uint32_t a, uint32_t b, uint32_t c) { done = 1; }
static void on_failed(void *d, struct zwlr_screencopy_frame_v1 *f) { done = failed = 1; }
static void on_damage(void *d, struct zwlr_screencopy_frame_v1 *f, uint32_t x, uint32_t y, uint32_t w, uint32_t h) {}
static void on_dmabuf(void *d, struct zwlr_screencopy_frame_v1 *f, uint32_t a, uint32_t w, uint32_t h) {}
static void on_done(void *d, struct zwlr_screencopy_frame_v1 *f) {}
static const struct zwlr_screencopy_frame_v1_listener fl = {on_buffer, on_flags, on_ready, on_failed, on_damage, on_dmabuf, on_done};

static void on_global(void *d, struct wl_registry *r, uint32_t name, const char *i, uint32_t v) {
    if (!strcmp(i, "wl_shm")) shm = wl_registry_bind(r, name, &wl_shm_interface, 1);
    if (!strcmp(i, "wl_output") && !output) output = wl_registry_bind(r, name, &wl_output_interface, 1);
    if (!strcmp(i, "zwlr_screencopy_manager_v1")) mgr = wl_registry_bind(r, name, &zwlr_screencopy_manager_v1_interface, 2);
}
static void on_gone(void *d, struct wl_registry *r, uint32_t n) {}
static const struct wl_registry_listener rl = {on_global, on_gone};

int main(int argc, char **argv) {
    if (argc < 5) return 2;
    int x = atoi(argv[1]), y = atoi(argv[2]), other = argc > 5;
    uint32_t want = (uint32_t)strtoul(argv[3], NULL, 16);
    int64_t limit = now() + atoll(argv[4]) * 1000000LL;
    struct wl_display *dpy = wl_display_connect(NULL);
    if (!dpy) return 2;
    struct wl_registry *r = wl_display_get_registry(dpy);
    wl_registry_add_listener(r, &rl, NULL);
    wl_display_roundtrip(dpy);
    if (!mgr || !output || !shm) return 2;
    for (int first = 1;; first = 0) {
        done = failed = want_copy = 0;
        struct zwlr_screencopy_frame_v1 *f = zwlr_screencopy_manager_v1_capture_output_region(mgr, 0, output, x, y, 1, 1);
        zwlr_screencopy_frame_v1_add_listener(f, &fl, NULL);
        while (!want_copy && !done) if (wl_display_dispatch(dpy) < 0) return 2;
        if (want_copy) {
            // The first copy is immediate; the others wait for something to change on screen.
            if (first) zwlr_screencopy_frame_v1_copy(f, buffer);
            else zwlr_screencopy_frame_v1_copy_with_damage(f, buffer);
        }
        while (!done) {
            while (wl_display_prepare_read(dpy)) wl_display_dispatch_pending(dpy);
            wl_display_flush(dpy);
            int64_t left = (limit - now()) / 1000000;
            struct pollfd p = {wl_display_get_fd(dpy), POLLIN, 0};
            if (left <= 0 || poll(&p, 1, (int)left) <= 0) { puts("never"); return 1; }
            wl_display_read_events(dpy);
            wl_display_dispatch_pending(dpy);
        }
        zwlr_screencopy_frame_v1_destroy(f);
        int hit = !failed && ((pixel() == want) != other);
        if (hit && !first) { printf("%lld\n", (long long)now()); return 0; }
        if (first) { puts(hit ? "already there" : "ready"); fflush(stdout); if (hit) return 1; }
    }
}
