// System calls that Blood's std does not offer without blocking: processes with pipes and pidfd,
// Unix sockets, inotify and the wall clock. Everything returns descriptors for the same epoll.
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <errno.h>
#include <fcntl.h>
#ifdef __GLIBC__
#include <malloc.h>
#endif
#include <pthread.h>
#include <pwd.h>
#include <signal.h>
#include <spawn.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/inotify.h>
#include <sys/mman.h>
#include <sys/prctl.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/syscall.h>
#include <sys/timerfd.h>
#include <sys/un.h>
#include <sys/wait.h>
#include <unistd.h>

#define LARGE (1 << 20)

extern char **environ;

typedef struct { int32_t pid, pidfd, in, out, err; } Child;
enum { WANT_IN = 1, WANT_OUT = 2, WANT_ERR = 4 };

static void nonblock(int fd) { fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK); }
static void close_pair(int p[2]) { for (int i = 0; i < 2; i++) if (p[i] >= 0) close(p[i]); }

// `argv` holds the arguments separated by NUL. What is not requested goes to /dev/null, except stderr,
// which is inherited. The child gets its own session so it can outlive the bar if needed.
// What the next program has in its environment besides ours, as NAME=value.
static char *extra;
void bs_spawn_with(const uint8_t *text, size_t n) {
    free(extra);
    extra = n ? strndup((const char *)text, n) : NULL;
}
// Our environment with `extra` in it, in memory that has to be freed.
static char **surroundings(void) {
    size_t n = 0, k = 0, name = strcspn(extra, "=") + 1;
    while (environ[n]) n++;
    char **out = malloc((n + 2) * sizeof *out);
    if (!out) return NULL;
    for (size_t i = 0; i < n; i++) if (strncmp(environ[i], extra, name)) out[k++] = environ[i];
    out[k++] = extra;
    out[k] = NULL;
    return out;
}

int32_t bs_spawn(const uint8_t *argv, size_t len, int32_t want, Child *out) {
    char *copy = malloc(len + 1);
    char *args[256];
    int n = 0, pipes[3][2] = {{-1, -1}, {-1, -1}, {-1, -1}}, failed = 0;
    if (!copy) return -ENOMEM;
    memcpy(copy, argv, len);
    copy[len] = 0;
    for (size_t at = 0; at < len && n < 255; at += strlen(copy + at) + 1) args[n++] = copy + at;
    args[n] = NULL;
    if (n == 0) { free(copy); return -EINVAL; }
    for (int i = 0; i < 3; i++) if (want & 1 << i) failed |= pipe2(pipes[i], O_CLOEXEC);
    pid_t pid = -1;
    int rc = failed ? errno : 0;
    if (!failed) {
        posix_spawn_file_actions_t fa;
        posix_spawnattr_t at;
        posix_spawn_file_actions_init(&fa);
        posix_spawnattr_init(&at);
        for (int i = 0; i < 3; i++) {
            if (want & 1 << i) posix_spawn_file_actions_adddup2(&fa, pipes[i][i == 0 ? 0 : 1], i);
            else if (i < 2) posix_spawn_file_actions_addopen(&fa, i, "/dev/null", i == 0 ? O_RDONLY : O_WRONLY, 0);
        }
        sigset_t none, dfl;
        sigemptyset(&none);
        sigemptyset(&dfl);
        sigaddset(&dfl, SIGPIPE);
        posix_spawnattr_setsigmask(&at, &none);
        posix_spawnattr_setsigdefault(&at, &dfl);
        posix_spawnattr_setflags(&at, POSIX_SPAWN_SETSID | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_SETSIGDEF);
        char **around = extra ? surroundings() : NULL;
        rc = posix_spawnp(&pid, args[0], &fa, &at, args, around ? around : environ);
        free(around);
        bs_spawn_with(NULL, 0);
        posix_spawn_file_actions_destroy(&fa);
        posix_spawnattr_destroy(&at);
    }
    free(copy);
    if (rc) { for (int i = 0; i < 3; i++) close_pair(pipes[i]); return -rc; }
    if (pipes[0][0] >= 0) close(pipes[0][0]);
    for (int i = 1; i < 3; i++) if (pipes[i][1] >= 0) close(pipes[i][1]);
    out->pid = pid;
    out->pidfd = (int)syscall(SYS_pidfd_open, pid, 0);
    out->in = pipes[0][1];
    out->out = pipes[1][0];
    out->err = pipes[2][0];
    if (out->in >= 0) nonblock(out->in);
    if (out->out >= 0) nonblock(out->out);
    if (out->err >= 0) nonblock(out->err);
    return 0;
}

// Exit code, 128 + signal if it was killed, or -1 if it is still running.
int32_t bs_pidfd(int32_t pid) { return (int32_t)syscall(SYS_pidfd_open, pid, 0); }
int32_t bs_reap(int32_t pid) {
    int st;
    pid_t r = waitpid(pid, &st, WNOHANG);
    if (r == 0) return -1;
    if (r < 0) return 127;
    return WIFEXITED(st) ? WEXITSTATUS(st) : 128 + WTERMSIG(st);
}
int32_t bs_kill(int32_t pid, int32_t sig) { return pid > 1 ? kill(pid, sig) : -1; }

// Bytes moved, 0 at the end, -1 if it has to wait and -2 if it failed.
static int32_t moved(ssize_t n) { return n >= 0 ? (int32_t)n : errno == EAGAIN || errno == EINTR ? -1 : -2; }
int32_t bs_read(int32_t fd, uint8_t *out, size_t cap) { return moved(read(fd, out, cap)); }
int32_t bs_write(int32_t fd, const uint8_t *src, size_t len) { return moved(write(fd, src, len)); }
// Writes a secret and erases the copy it received, even if it did not go through.
int32_t bs_write_secret(int32_t fd, uint8_t *src, size_t len) {
    int32_t n = moved(write(fd, src, len));
    explicit_bzero(src, len);
    return n;
}
void bs_close(int32_t fd) { if (fd >= 0) close(fd); }

static int address(struct sockaddr_un *a, const uint8_t *path, size_t len) {
    if (len == 0 || len >= sizeof a->sun_path) return -1;
    memset(a, 0, sizeof *a);
    a->sun_family = AF_UNIX;
    memcpy(a->sun_path, path, len);
    if (a->sun_path[0] == '@') a->sun_path[0] = 0;  // abstract namespace
    return (int)(offsetof(struct sockaddr_un, sun_path) + len + (a->sun_path[0] ? 1 : 0));
}
int32_t bs_unix_connect(const uint8_t *path, size_t len) {
    struct sockaddr_un a;
    int size = address(&a, path, len), fd = size < 0 ? -1 : socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
    if (fd < 0) return -1;
    if (connect(fd, (struct sockaddr *)&a, (socklen_t)size) < 0) { close(fd); return -1; }
    nonblock(fd);
    return fd;
}
// -2 if another process is already serving there. An orphaned socket is replaced.
int32_t bs_unix_listen(const uint8_t *path, size_t len) {
    struct sockaddr_un a;
    int size = address(&a, path, len);
    if (size < 0) return -1;
    int probe = bs_unix_connect(path, len);
    if (probe >= 0) { close(probe); return -2; }
    unlink(a.sun_path);
    int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC | SOCK_NONBLOCK, 0);
    if (fd < 0) return -1;
    mode_t old = umask(0177);
    int rc = bind(fd, (struct sockaddr *)&a, (socklen_t)size);
    umask(old);
    if (rc < 0 || listen(fd, 16) < 0) { close(fd); return -1; }
    return fd;
}
int32_t bs_accept(int32_t fd) { return accept4(fd, NULL, NULL, SOCK_CLOEXEC | SOCK_NONBLOCK); }

int32_t bs_inotify(void) { return inotify_init1(IN_CLOEXEC | IN_NONBLOCK); }
int32_t bs_inotify_add(int32_t fd, const uint8_t *path, size_t len, uint32_t mask) {
    char p[4096];
    if (len >= sizeof p) return -1;
    memcpy(p, path, len);
    p[len] = 0;
    return inotify_add_watch(fd, p, mask);
}
void bs_inotify_rm(int32_t fd, int32_t wd) { inotify_rm_watch(fd, wd); }

// Fires when the wall clock reaches `at` (seconds), and also if someone changes it or the
// machine comes back from suspend.
int32_t bs_clock_fd(void) { return timerfd_create(CLOCK_REALTIME, TFD_CLOEXEC | TFD_NONBLOCK); }
void bs_clock_set(int32_t fd, int64_t at) {
    struct itimerspec t = {.it_value = {.tv_sec = at}};
    timerfd_settime(fd, TFD_TIMER_ABSTIME | TFD_TIMER_CANCEL_ON_SET, &t, NULL);
}

// The same clock, `ms` from now.
void bs_clock_soon(int32_t fd, int32_t ms) {
    struct itimerspec t = {.it_value = {.tv_sec = ms / 1000, .tv_nsec = ms % 1000 * 1000000L}};
    timerfd_settime(fd, 0, &t, NULL);
}

// Reads a small file in a thread of its own and leaves the content in a pipe. For sensors whose read sleeps inside
// the kernel, which `O_NONBLOCK` and epoll do not avoid in a regular file. Returns the end to read, or -1.
typedef struct { int32_t out; char path[256]; } Later;
static void *read_later(void *d) {
    Later *w = d;
    char buf[256];
    int fd = open(w->path, O_RDONLY | O_CLOEXEC);
    ssize_t n = fd < 0 ? 0 : read(fd, buf, sizeof buf);
    if (fd >= 0) close(fd);
    // It fits whole in the pipe. If nobody waits for it any more there is an EPIPE, with the signal blocked.
    if (n > 0) n = write(w->out, buf, (size_t)n);
    close(w->out);
    free(w);
    return NULL;
}
int32_t bs_read_later(const uint8_t *path, size_t len) {
    int p[2];
    Later *w = len < sizeof w->path ? calloc(1, sizeof *w) : NULL;
    if (!w) return -1;
    if (pipe2(p, O_CLOEXEC) < 0) { free(w); return -1; }
    memcpy(w->path, path, len);
    w->out = p[1];
    sigset_t all, old;
    pthread_attr_t attr;
    pthread_t t;
    pthread_attr_init(&attr);
    pthread_attr_setdetachstate(&attr, PTHREAD_CREATE_DETACHED);
    pthread_attr_setstacksize(&attr, 64 * 1024);
    sigfillset(&all);
    pthread_sigmask(SIG_SETMASK, &all, &old);
    int bad = pthread_create(&t, &attr, read_later, w);
    pthread_sigmask(SIG_SETMASK, &old, NULL);
    pthread_attr_destroy(&attr);
    if (bad) { close(p[0]); close(p[1]); free(w); return -1; }
    nonblock(p[0]);
    return p[0];
}

// Only for this user: what `persist` stores can have a password in it.
int32_t bs_own(const uint8_t *path, size_t len) {
    char p[4096];
    if (len >= sizeof p) return -1;
    memcpy(p, path, len);
    p[len] = 0;
    return chmod(p, 0600);
}

int32_t bs_disk(const uint8_t *path, size_t len, int64_t *out, size_t n) {
    char p[4096];
    struct statvfs s;
    if (len >= sizeof p || n < 2) return -1;
    memcpy(p, path, len);
    p[len] = 0;
    if (statvfs(p, &s) < 0) return -1;
    out[0] = (int64_t)(s.f_blocks * s.f_frsize);
    out[1] = (int64_t)((s.f_blocks - s.f_bfree) * s.f_frsize);
    return 0;
}
int32_t bs_page_size(void) { return (int32_t)sysconf(_SC_PAGESIZE); }
int32_t bs_uid(void) { return (int32_t)getuid(); }
// Length of a user's name, or 0 if it does not exist. It goes through NSS: not all of them are in /etc/passwd.
int32_t bs_user_name(uint32_t uid, uint8_t *out, size_t cap) {
    char buf[4096];
    struct passwd pw, *found = NULL;
    if (getpwuid_r(uid, &pw, buf, sizeof buf, &found) || !found || strlen(pw.pw_name) > cap) return 0;
    memcpy(out, pw.pw_name, strlen(pw.pw_name));
    return (int32_t)strlen(pw.pw_name);
}
void bs_process_setup(void) { signal(SIGPIPE, SIG_IGN); }

// Loading the config goes deep into the stack once, and those pages stay taken: this lets go of the ones below what is
// in use now, leaving some room. It stops where the stack ends.
void bs_stack_rest(void) {
    uintptr_t page = (uintptr_t)sysconf(_SC_PAGESIZE), here = (uintptr_t)__builtin_frame_address(0);
    uintptr_t end = (here - 16384) & ~(page - 1);
    for (uintptr_t at = end - page; end - at <= 1 << 20 && madvise((void *)at, page, MADV_DONTNEED) == 0; at -= page) {}
}

// Pictures and canvases go back to the system as soon as they are freed. Blood raises this limit to 32 MB with its
// first large allocation, and then they would stay on the heap, under whatever was allocated later: call it after that.
void bs_large_apart(void) {
#ifdef __GLIBC__
    mallopt(M_MMAP_THRESHOLD, LARGE);
    mallopt(M_TRIM_THRESHOLD, LARGE);
#endif
}
