// A linear buffer for small updates. Blood paints into its own canvas as usual. The
// compositor samples this buffer as a texture, without a second render pass or upload.
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <dlfcn.h>
#include <errno.h>
#include <fcntl.h>
#include <linux/dma-buf.h>
#include <linux/udmabuf.h>
#include <poll.h>
#include <stddef.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>
#include "gen/linux-dmabuf-v1.h"
#include "wl.h"

// The buffer comes from ordinary memory that /dev/udmabuf wraps as a dma-buf. That needs no graphics driver in
// this process, which is most of what drawing with the card takes. Where it is missing or the compositor refuses
// it, libgbm allocates it, on the driver that OpenGL already loaded.
#define ARGB8888 0x34325241u // DRM_FORMAT_ARGB8888
#define ROW 256u             // the row alignment that every card accepts
static struct zwp_linux_dmabuf_v1 *manager;
static struct wl_event_queue *queue;
static int linear, unusable, no_udmabuf;
static void format(void *d, struct zwp_linux_dmabuf_v1 *m, uint32_t f) {}
static void modifier(void *d, struct zwp_linux_dmabuf_v1 *m, uint32_t f, uint32_t hi, uint32_t lo) {
    if (f == ARGB8888 && !hi && !lo) linear = 1; // DRM_FORMAT_MOD_LINEAR
}
static const struct zwp_linux_dmabuf_v1_listener formats = {format, modifier};
static void created(void *d, struct zwp_linux_buffer_params_v1 *p, struct wl_buffer *b) {
    *(struct wl_buffer **)d = b;
    wl_proxy_set_queue((struct wl_proxy *)b, NULL); // releases belong to the normal event loop
}
static void failed(void *d, struct zwp_linux_buffer_params_v1 *p) {}
static const struct zwp_linux_buffer_params_v1_listener result = {created, failed};

static int init(struct wl_registry *registry, uint32_t name) {
    if (!(queue = wl_display_create_queue(bs_shared_display()))) return 0;
    if (!(manager = wl_registry_bind(registry, name, &zwp_linux_dmabuf_v1_interface, 3))) return 0;
    wl_proxy_set_queue((struct wl_proxy *)manager, queue);
    zwp_linux_dmabuf_v1_add_listener(manager, &formats, NULL);
    return wl_display_roundtrip_queue(bs_shared_display(), queue) >= 0 && linear;
}

static int from_memory(int w, int h, Direct *out) {
    static int maker = -1;
    if (maker < 0 && (maker = open("/dev/udmabuf", O_RDWR | O_CLOEXEC)) < 0) return 0;
    size_t page = (size_t)sysconf(_SC_PAGESIZE);
    uint32_t stride = ((uint32_t)w * 4 + ROW - 1) / ROW * ROW;
    size_t len = ((size_t)stride * (size_t)h + page - 1) / page * page;
    int memory = memfd_create("bloodshell", MFD_CLOEXEC | MFD_ALLOW_SEALING), fd = -1;
    if (memory < 0) return 0;
    void *px = MAP_FAILED;
    if (!ftruncate(memory, (off_t)len) && !fcntl(memory, F_ADD_SEALS, F_SEAL_SHRINK)) {
        struct udmabuf_create ask = {.memfd = (uint32_t)memory, .flags = UDMABUF_FLAGS_CLOEXEC, .size = len};
        fd = ioctl(maker, UDMABUF_CREATE, &ask);
        if (fd >= 0) px = mmap(NULL, len, PROT_READ | PROT_WRITE, MAP_SHARED | MAP_POPULATE, memory, 0);
    }
    close(memory);
    if (px == MAP_FAILED) { if (fd >= 0) close(fd); return 0; }
    *out = (Direct){.fd = fd, .px = px, .len = len, .stride = stride};
    return 1;
}

#if __has_include(<gbm.h>)
#include <gbm.h>
#define FUNCTIONS(X) X(gbm_create_device) X(gbm_device_destroy) X(gbm_bo_create) X(gbm_bo_destroy) \
    X(gbm_bo_get_modifier) X(gbm_bo_get_stride) X(gbm_bo_get_fd) X(gbm_bo_get_plane_count) X(gbm_bo_get_offset)
#define DECLARE(f) static __typeof__(f) *p_##f;
FUNCTIONS(DECLARE)
static struct gbm_device *device;
static int node = -1;
static void *library;

static int open_device(void) {
    const char *path = bs_gpu_node();
    if (!path || !(library = dlopen("libgbm.so.1", RTLD_NOW | RTLD_LOCAL))) return 0;
#define LOAD(f) if (!(p_##f = (__typeof__(p_##f))dlsym(library, #f))) return 0;
    FUNCTIONS(LOAD)
    node = open(path, O_RDWR | O_CLOEXEC);
    return node >= 0 && (device = p_gbm_create_device(node));
}

void bs_direct_close(void) {
    if (device) p_gbm_device_destroy(device);
    if (node >= 0) close(node);
    if (library) dlclose(library);
    device = NULL; node = -1; library = NULL;
}
int bs_direct_driver(void) { return device != NULL; }

static int from_driver(int w, int h, Direct *out) {
    if (!device && !open_device()) { bs_direct_close(); return 0; }
    struct gbm_bo *bo = p_gbm_bo_create(device, (uint32_t)w, (uint32_t)h, GBM_FORMAT_ARGB8888, GBM_BO_USE_LINEAR);
    if (!bo) return 0;
    uint32_t stride = p_gbm_bo_get_stride(bo);
    int fd = -1;
    if (!p_gbm_bo_get_modifier(bo) && p_gbm_bo_get_plane_count(bo) == 1 &&
        !p_gbm_bo_get_offset(bo, 0) && stride >= (size_t)w * 4) fd = p_gbm_bo_get_fd(bo);
    p_gbm_bo_destroy(bo);
    if (fd < 0) return 0;
    size_t len = (size_t)stride * (size_t)h;
    if (lseek(fd, 0, SEEK_END) < (off_t)len) { close(fd); return 0; }
    void *px = mmap(NULL, len, PROT_WRITE, MAP_SHARED, fd, 0);
    if (px == MAP_FAILED) { close(fd); return 0; }
    *out = (Direct){.fd = fd, .px = px, .len = len, .stride = stride, .slow = 1};
    return 1;
}
#else
void bs_direct_close(void) {}
int bs_direct_driver(void) { return 0; }
static int from_driver(int w, int h, Direct *out) { return 0; }
#endif

// A rejected import is a recoverable event with create, a protocol error with create_immed.
// Only dispatch our private queue while waiting, never unrelated surface callbacks.
static struct wl_buffer *import(int w, int h, Direct *map) {
    struct wl_buffer *b = NULL;
    struct zwp_linux_buffer_params_v1 *p = zwp_linux_dmabuf_v1_create_params(manager);
    if (p) {
        zwp_linux_buffer_params_v1_add_listener(p, &result, &b);
        zwp_linux_buffer_params_v1_add(p, map->fd, 0, 0, map->stride, 0, 0);
        zwp_linux_buffer_params_v1_create(p, w, h, ARGB8888, 0);
        wl_display_roundtrip_queue(bs_shared_display(), queue);
        zwp_linux_buffer_params_v1_destroy(p);
    }
    if (!b) { munmap(map->px, map->len); close(map->fd); }
    return b;
}

// NULL if there is no such buffer here. It is worth asking again once OpenGL is loaded.
struct wl_buffer *bs_direct_new(struct wl_registry *registry, uint32_t name, int w, int h, Direct *out) {
    if (!name || unusable || w <= 0 || h <= 0 || (int64_t)w * h > 1048576) return NULL;
    if (!manager && !init(registry, name)) { unusable = 1; return NULL; }
    struct wl_buffer *b = NULL;
    if (!no_udmabuf && !(from_memory(w, h, out) && (b = import(w, h, out)))) no_udmabuf = 1;
    if (!b && from_driver(w, h, out)) b = import(w, h, out);
    return b;
}

// A wl_buffer release lets us reuse it, but an implicit GPU read fence can still
// be pending. Never write through an outstanding fence, or wait indefinitely for it.
int bs_direct_sync(int fd, int end) {
    if (!end) {
        struct pollfd p = {.fd = fd, .events = POLLOUT};
        if (poll(&p, 1, 5) <= 0 || p.revents != POLLOUT) return -1;
    }
    struct dma_buf_sync sync = {.flags = DMA_BUF_SYNC_WRITE | (end ? DMA_BUF_SYNC_END : DMA_BUF_SYNC_START)};
    int rc;
    do rc = ioctl(fd, DMA_BUF_IOCTL_SYNC, &sync); while (rc < 0 && (errno == EINTR || errno == EAGAIN));
    return rc;
}
