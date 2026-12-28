// The brightness of a monitor on a cable: DDC/CI, which goes over the I2C wires of the connector. The standard makes one
// wait 50 ms between a question and its answer, so it is done in a thread and the answer is left in a pipe.
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/ioctl.h>
#include <time.h>
#include <unistd.h>

int32_t bs_apart(void *(*run)(void *), void *arg);

// From <linux/i2c-dev.h>, which is not always installed.
#define I2C_SLAVE 0x0703
enum { MONITOR = 0x37, BRIGHTNESS = 0x10, TRIES = 4 };

typedef struct { int32_t out, value; char path[64]; } Work;

static void rest(void) { nanosleep(&(struct timespec){0, 50000000}, NULL); }

// `data` has the length and the command. The checksum counts the address, which is not sent.
static int say(int fd, const uint8_t *data, size_t n) {
    uint8_t all[16] = {0x51};
    memcpy(all + 1, data, n);
    all[n + 1] = MONITOR << 1;
    for (size_t i = 0; i <= n; i++) all[n + 1] ^= all[i];
    return write(fd, all, n + 2) == (ssize_t)n + 2 ? 0 : -1;
}
static int ask(int fd, int *now, int *max) {
    uint8_t b[11], sum = 0x50;
    if (say(fd, (const uint8_t[]){0x82, 0x01, BRIGHTNESS}, 3) < 0) return -1;
    rest();
    if (read(fd, b, sizeof b) != sizeof b) return -1;
    for (size_t i = 0; i < 10; i++) sum ^= b[i];
    if (sum != b[10] || b[1] != 0x88 || b[2] != 0x02 || b[3] || b[4] != BRIGHTNESS) return -1;
    *max = b[6] << 8 | b[7];
    *now = b[8] << 8 | b[9];
    return *max > 0 ? 0 : -1;
}
static void *talk(void *d) {
    Work *w = d;
    int now = -1, max = 0, fd = open(w->path, O_RDWR | O_CLOEXEC);
    int ok = fd >= 0 && ioctl(fd, I2C_SLAVE, MONITOR) >= 0 ? 0 : -1;
    if (!ok && w->value >= 0) {
        uint8_t set[] = {0x84, 0x03, BRIGHTNESS, (uint8_t)(w->value >> 8), (uint8_t)w->value};
        ok = -1;
        for (int i = 0; i < TRIES && ok; i++) { ok = say(fd, set, sizeof set); rest(); }
        now = w->value;
    } else if (!ok) {
        ok = -1;
        // A monitor that is waking up, or busy, answers nonsense.
        for (int i = 0; i < TRIES && ok; i++) if ((ok = ask(fd, &now, &max))) rest();
    }
    if (fd >= 0) close(fd);
    char text[32];
    int n = snprintf(text, sizeof text, "%d %d", now, max);
    if (!ok && write(w->out, text, (size_t)n) < 0) {}
    close(w->out);
    free(w);
    return NULL;
}
// Reads the brightness, or with `value` from 0 on, sets it. Returns a descriptor that gives "NOW MAX", or nothing if the
// monitor did not answer.
int32_t bs_ddc(const uint8_t *path, size_t len, int32_t value) {
    int p[2];
    Work *w = len < sizeof w->path ? calloc(1, sizeof *w) : NULL;
    if (!w) return -1;
    if (pipe2(p, O_CLOEXEC) < 0) { free(w); return -1; }
    memcpy(w->path, path, len);
    w->out = p[1];
    w->value = value;
    if (bs_apart(talk, w) < 0) { close(p[0]); close(p[1]); free(w); return -1; }
    fcntl(p[0], F_SETFL, O_NONBLOCK);
    return p[0];
}
