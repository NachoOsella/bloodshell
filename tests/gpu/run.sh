#!/usr/bin/env bash
# Drawing with the graphics card gives the same picture as the CPU, and without a card, or when it stops working, the CPU takes over.
# shellcheck disable=SC2317  # until_is calls the functions
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
python3 -c 'import sys
sys.stdout.buffer.write(b"P6\n64 48\n255\n" + bytes(v for y in range(48) for x in range(64) for v in (x * 4, y * 5, 128)))' > "$XDG_RUNTIME_DIR/picture.ppm"
out=${BENCH_HYPR:+BENCH}; out=${out:-HEADLESS-1}
shot() { sleep 0.3; grim -o "$out" -t ppm "$XDG_RUNTIME_DIR/$1.ppm"; }
direct() { "$bs" stats | grep -c '^direct: strip@' || true; }
drawing() { "$bs" stats | grep '^drawing'; }
# The largest difference between two captures, from 0 to 255, and how much of them is not background.
apart() { python3 -c 'import sys
a, b = (open(p, "rb").read().split(b"\n", 3)[3] for p in sys.argv[1:])
print("same" if max(abs(x - y) for x, y in zip(a, b)) <= 3 else "different", "drawn" if len(set(a[i:i + 3] for i in range(0, len(a), 3))) > 1000 else "empty")' "$XDG_RUNTIME_DIR/$1.ppm" "$XDG_RUNTIME_DIR/$2.ppm"; }
stop() { "$bs" quit; wait "$pid"; }
export BLOODSHELL_ARGS=--cpu
start "$root/tests/gpu"
check "--cpu draws on the CPU" "drawing: CPU" "$(drawing)"
check "and loads no driver" 0 "$(grep -cE 'libEGL|libvulkan' "/proc/$pid/maps")"
for n in 0 1 2 3 7; do call step $n; shot "cpu-$n"; done
stop

# Without options, a real card draws immediately (Vulkan 1.1, falling back to OpenGL ES 3). A software driver falls back to CPU.
BLOODSHELL_ARGS=
start "$root/tests/gpu" 1
if [[ -n ${BENCH_GPU:-} ]]; then check "the card, unless told otherwise" "drawing: GPU, *" "$(drawing)"
else check "the CPU if there is only a software driver" "drawing: CPU" "$(drawing)"; fi
for n in 0 1 2 3 7; do
  call step $n
  shot "default-$n"
  check "the default draws the same, step $n" "same drawn" "$(apart "cpu-$n" "default-$n")"
done
stop

BLOODSHELL_ARGS=--gpu
start "$root/tests/gpu" 1
check "--gpu uses the card" "drawing: GPU, *" "$(drawing)"
# Switch to an opaque background, update just part of it, then return to transparency.
for n in 0 1 2 3 7; do
  call step $n
  shot "gpu-$n"
  check "the same picture, step $n" "same drawn" "$(apart "cpu-$n" "gpu-$n")"
done
images() { drawing | awk '{print $(NF - 1)}'; }
# A moving wipe changes only the clip of drawn-apart content: its cached texture must be reused.
call wipe 0.6; sleep 0.3
before=$(images)
for n in 60 65 70 75 80 85 90 95; do call wipe "0.$n"; sleep 0.05; done
sleep 0.3
after=$(images)
check "an animating wipe reuses apart textures" yes "$( ((after <= before + 4)) && echo yes || echo "$after > $before") )"
call wipe -1; sleep 0.2
before=$(images)
larger() { (( $(images) > before + 1024 )) && echo yes; }
call photo on
until_is "a large picture has a texture" yes larger
call photo off
until_is "the texture goes away with the picture" "$before" images
call step 3
shot restored
check "the first draw after dropping another surface" "same drawn" "$(apart cpu-3 restored)"
stop

export __EGL_VENDOR_LIBRARY_FILENAMES=/dev/null VK_ICD_FILENAMES=/dev/null VK_DRIVER_FILES=/dev/null
BLOODSHELL_ARGS=--gpu
start "$root/tests/gpu"
unset __EGL_VENDOR_LIBRARY_FILENAMES VK_ICD_FILENAMES VK_DRIVER_FILES
check "without a driver it says so" "*cannot draw with the graphics card*" "$(cat "$XDG_RUNTIME_DIR/bs.log")"
shot none
check "and it draws the same" "same drawn" "$(apart cpu-0 none)"
stop

# A driver that stops working while the bar runs, as after the card resets: from then on every call fails.
cat > "$XDG_RUNTIME_DIR/broken.c" <<'C'
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <linux/udmabuf.h>
#include <stdarg.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <unistd.h>
static unsigned (*real_error)(void);
static unsigned error(void) { return access("/proc/self/cwd/reset", F_OK) == 0 ? 0x0507 : real_error(); }
static int (*real_present)(void *, const void *);
static int fake_present(void *q, const void *pi) { return access("/proc/self/cwd/reset", F_OK) == 0 ? -4 : real_present(q, pi); }
static void *(*real_gdpa)(void *, const char *);
static void *fake_gdpa(void *d, const char *name) {
    void *f = real_gdpa(d, name);
    if (f && strcmp(name, "vkQueuePresentKHR") == 0) { real_present = (int (*)(void *, const void *))f; return (void *)fake_present; }
    return f;
}
static void *(*real_gipa)(void *, const char *);
static void *fake_gipa(void *inst, const char *name) {
    void *f = real_gipa(inst, name);
    if (f && strcmp(name, "vkGetDeviceProcAddr") == 0) { real_gdpa = (void *(*)(void *, const char *))f; return (void *)fake_gdpa; }
    return f;
}
int ioctl(int fd, unsigned long what, ...) {
    va_list rest;
    va_start(rest, what);
    void *arg = va_arg(rest, void *);
    va_end(rest);
    if (what == UDMABUF_CREATE) { errno = EINVAL; return -1; }
    return (int)syscall(SYS_ioctl, fd, what, arg);
}
void *dlsym(void *lib, const char *name) {
    static void *(*real)(void *, const char *);
    if (!real) real = dlvsym(RTLD_NEXT, "dlsym", "GLIBC_2.34");
    if (!real) real = dlvsym(RTLD_NEXT, "dlsym", "GLIBC_2.2.5");
    if (!getenv("WITH_GBM") && strcmp(name, "gbm_bo_create") == 0) return NULL;
    void *f = real(lib, name);
    if (strcmp(name, "glGetError") == 0) { real_error = (unsigned (*)(void))f; return (void *)error; }
    if (strcmp(name, "vkGetInstanceProcAddr") == 0) { real_gipa = (void *(*)(void *, const char *))f; return (void *)fake_gipa; }
    return f;
}
C
cc -shared -fPIC -o "$XDG_RUNTIME_DIR/broken.so" "$XDG_RUNTIME_DIR/broken.c"
cd "$XDG_RUNTIME_DIR" || exit
export LD_PRELOAD=$XDG_RUNTIME_DIR/broken.so
BLOODSHELL_ARGS=--gpu
start "$root/tests/gpu" 1
unset LD_PRELOAD
check "it starts on the card" "drawing: GPU, *" "$(drawing)"
shot no-gbm
check "the same picture on GPU" "same drawn" "$(apart cpu-0 no-gbm)"
touch reset
call step 3
until_is "the card stops working" "drawing: CPU" drawing
shot after
check "and nothing is lost" "same drawn" "$(apart cpu-3 after)"
call step 7
shot later
check "it goes on" "same drawn" "$(apart cpu-7 later)"
: > "$XDG_RUNTIME_DIR/bs.log"

"$bs" run --unknown 2> /dev/null
check "an option that does not exist" 2 $?
"$bs" run --cpu --gpu 2> /dev/null
check "--cpu and --gpu together" 2 $?
finish
