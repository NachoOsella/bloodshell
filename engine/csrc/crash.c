// Opens the shell again when it crashes. Nothing runs meanwhile: it is a signal handler, and the process replaces
// itself with a new one, with the same number, arguments and environment.
#ifndef _GNU_SOURCE
#define _GNU_SOURCE
#endif
#include <fcntl.h>
#include <signal.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <time.h>
#include <unistd.h>

#include "plain.h"

#define NOTE "BLOODSHELL_CRASHED="
// If it crashes before this, it would do it again: it ends, as any other program does.
enum { TRAP = 101, YOUNG = 10, MAX_ENV = 4096, MAX_ARGS = 64 };

int bs_locked(void);              // wl.c
int32_t bs_secret_erase(int32_t); // auth.c

static const int fatal[] = {SIGILL, SIGABRT, SIGBUS, SIGFPE, SIGSEGV};
static struct sigaction before[sizeof fatal / sizeof *fatal];
static time_t born;
static int guarded;
static time_t seconds(void) { struct timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return t.tv_sec; }

// What was there before us: Blood's own handler, which writes where it was and ends with the same signal.
static void report(int sig, siginfo_t *info, void *context) {
    for (size_t i = 0; i < sizeof fatal / sizeof *fatal; i++) {
        sigaction(fatal[i], &before[i], NULL);
        if (fatal[i] != sig) continue;
        if (before[i].sa_flags & SA_SIGINFO) before[i].sa_sigaction(sig, info, context);
        else if (before[i].sa_handler != SIG_DFL && before[i].sa_handler != SIG_IGN) before[i].sa_handler(sig);
    }
    signal(sig, SIG_DFL);
    sigset_t one;
    sigemptyset(&one);
    sigaddset(&one, sig);
    sigprocmask(SIG_UNBLOCK, &one, NULL);
    raise(sig);
    _exit(128 + sig);
}

// From here on, only calls that are allowed in a signal handler, and no memory that is not already ours.

// If another thread is already on it, this one ends with it. Returns whether the session was locked.
static int alone(void) {
    static atomic_flag busy = ATOMIC_FLAG_INIT;
    if (atomic_flag_test_and_set(&busy)) for (;;) pause();
    int locked = bs_locked();
    bs_secret_erase(1);
    return locked;
}

// Turns into a new one. Returns only if it could not.
static void again(int locked) {
    static char args[4096], note[] = NOTE "?", *argv[MAX_ARGS + 1], *env[MAX_ENV + 2];
    int fd = open("/proc/self/cmdline", O_RDONLY | O_CLOEXEC), n = 0, k = 0;
    ssize_t len = fd >= 0 ? read(fd, args, sizeof args - 1) : 0;
    for (ssize_t at = 0; at < len && n < MAX_ARGS; at += (ssize_t)strlen(args + at) + 1) argv[n++] = args + at;
    // Too many to know them all: better not to start with others.
    if (n == 0 || n == MAX_ARGS || len == (ssize_t)sizeof args - 1) return;
    for (char **e = environ; *e && k < MAX_ENV; e++) env[k++] = *e;
    note[sizeof note - 2] = locked ? '2' : '1';
    env[k] = note;
    sigset_t none;
    sigemptyset(&none);
    sigprocmask(SIG_SETMASK, &none, NULL);
    execve("/proc/self/exe", argv, env);
}

static void crashed(int sig, siginfo_t *info, void *context) {
    int locked = alone();
    if (seconds() - born < YOUNG) report(sig, info, context);

    // Lets go of the compositor and of the ipc socket, before there are two that have them.
    syscall(SYS_close_range, 3, ~0u, 0);
    // A copy writes the report and leaves the core dump, if they are on; this one does not wait for it. It is not
    // `fork`, which takes locks that whoever crashed may have.
    long copy = syscall(SYS_clone, SIGCHLD, 0, 0, 0, 0);
    if (copy == 0) report(sig, info, context);

    again(locked);
    if (copy < 0) report(sig, info, context);
    _exit(128 + sig);
}

// An index out of range, an overflow and the like are not signals: Blood writes where it was and calls this with 101.
// Being in the program, it takes the place of the one in libc.
void _exit(int code) {
    if (code == TRAP && guarded && seconds() - born >= YOUNG) {
        int locked = alone();
        syscall(SYS_close_range, 3, ~0u, 0);
        again(locked);
    }
    for (;;) syscall(SYS_exit_group, code);
}

// From here on, a crash opens it again. Returns 0, or 1 if it comes from a crash, or 2 if the session was also locked.
int32_t bs_crash_guard(void) {
    born = seconds();
    guarded = 1;
    struct sigaction ours = {.sa_sigaction = crashed, .sa_flags = SA_SIGINFO | SA_ONSTACK};
    sigfillset(&ours.sa_mask);
    for (size_t i = 0; i < sizeof fatal / sizeof *fatal; i++) sigaction(fatal[i], &ours, &before[i]);
    char name[] = NOTE;
    name[sizeof name - 2] = 0;
    const char *from = getenv(name);
    int32_t was = !from ? 0 : from[0] == '2' ? 2 : 1;
    unsetenv(name);
    return was;
}

// A child that the process already had when it started: the one that writes the report, and the programs that were
// opened before the crash. `n` counts from 0. Returns -1 if there are no more.
int32_t bs_crash_child(int32_t n) {
    char path[64], text[4096];
    snprintf(path, sizeof path, "/proc/self/task/%d/children", (int)getpid());
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    ssize_t len = fd >= 0 ? read(fd, text, sizeof text - 1) : 0;
    if (fd >= 0) close(fd);
    if (len <= 0) return -1;
    text[len] = 0;
    char *at = text, *end;
    for (;; n--) {
        long pid = bs_strtol(at, &end, 10);
        if (end == at) return -1;
        if (n == 0) return (int32_t)pid;
        at = end;
    }
}
