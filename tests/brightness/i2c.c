// A monitor on /dev/i2c-7 that speaks DDC/CI, for a program that has this loaded before the C library.
#define _GNU_SOURCE
#include <dlfcn.h>
#include <fcntl.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/eventfd.h>
#include <unistd.h>

static int wire = -1, tries;
static unsigned char asked;
static char *state(void) { static char p[256]; snprintf(p, sizeof p, "%s/monitor", getenv("XDG_RUNTIME_DIR")); return p; }
static unsigned char sum(unsigned char start, const unsigned char *b, size_t n) { for (size_t i = 0; i < n; i++) start ^= b[i]; return start; }

int open(const char *path, int flags, ...) {
    va_list a;
    va_start(a, flags);
    mode_t mode = va_arg(a, mode_t);
    va_end(a);
    if (!strcmp(path, "/dev/i2c-7")) return wire = eventfd(0, 0);
    return ((int (*)(const char *, int, ...))dlsym(RTLD_NEXT, "open"))(path, flags, mode);
}
int ioctl(int fd, unsigned long what, ...) {
    va_list a;
    va_start(a, what);
    void *arg = va_arg(a, void *);
    va_end(a);
    if (fd == wire && what == 0x0703) return (long)arg == 0x37 ? 0 : -1;
    return ((int (*)(int, unsigned long, ...))dlsym(RTLD_NEXT, "ioctl"))(fd, what, arg);
}
ssize_t write(int fd, const void *data, size_t n) {
    const unsigned char *b = data;
    if (fd != wire || n < 5) return ((ssize_t (*)(int, const void *, size_t))dlsym(RTLD_NEXT, "write"))(fd, data, n);
    if (sum(0x6e, b, n - 1) != b[n - 1]) return -1;
    asked = b[2] == 1;
    if (b[2] == 3 && b[3] == 0x10) {
        FILE *f = fopen(state(), "a");
        fprintf(f, "%d\n", b[4] << 8 | b[5]);
        fclose(f);
    }
    return (ssize_t)n;
}
ssize_t read(int fd, void *data, size_t n) {
    if (fd != wire) return ((ssize_t (*)(int, void *, size_t))dlsym(RTLD_NEXT, "read"))(fd, data, n);
    int now = 0, v;
    FILE *f = fopen(state(), "r");
    while (f && fscanf(f, "%d", &v) == 1) now = v;
    if (f) fclose(f);
    unsigned char b[11] = {0x6e, 0x88, 2, 0, 0x10, 0, 0, 80, (unsigned char)(now >> 8), (unsigned char)now};
    b[10] = sum(0x50, b, 10);
    // The first time it answers nonsense, as if it were waking up.
    if (!asked || n < 11 || tries++ == 0) b[10] ^= 1;
    memcpy(data, b, 11);
    return 11;
}
