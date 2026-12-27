#!/usr/bin/env bash
# Drawing with the graphics card gives the same picture as the CPU, and without a card, or when it stops working, the CPU takes over.
# shellcheck disable=SC2317  # until_is calls the functions
# shellcheck source=tests/lib.sh
source "$(dirname "$0")/../lib.sh"
python3 -c 'import sys
sys.stdout.buffer.write(b"P6\n64 48\n255\n" + bytes(v for y in range(48) for x in range(64) for v in (x * 4, y * 5, 128)))' > "$XDG_RUNTIME_DIR/picture.ppm"
shot() { sleep 0.3; grim -o HEADLESS-1 -t ppm "$XDG_RUNTIME_DIR/$1.ppm"; }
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
check "and loads no driver" 0 "$(grep -c libEGL "/proc/$pid/maps")"
for n in 0 1 2 3 7; do call step $n; shot "cpu-$n"; done
stop

# Without options, a real card draws. A driver that works in software is not worth it: the CPU does.
BLOODSHELL_ARGS=
start "$root/tests/gpu" 1
if [[ -n ${BENCH_GPU:-} ]]; then check "the card, unless told otherwise" "drawing: GPU, *" "$(drawing)"
else check "the CPU if there is only a software driver" "drawing: CPU" "$(drawing)"; fi
for n in 0 1 2 3 7; do
  call step $n
  shot "default-$n"
  check "the default draws the same, step $n" "same drawn" "$(apart "cpu-$n" "default-$n")"
done
if [[ -n ${REQUIRE_DIRECT:-} ]]; then
  check "small windows load no driver" "drawing: GPU, driver not loaded 0" "$(drawing) $(grep -c libEGL "/proc/$pid/maps")"
  call large on
  until_is "a large one does" "drawing: GPU, *images*" drawing
  call large off
  until_is "and it is closed with it" "drawing: GPU, driver not loaded" drawing
  call large on
  until_is "it loads again" "drawing: GPU, *images*" drawing
  call large off
  call step 3
  shot again
  check "and the rest is still there" "same drawn" "$(apart cpu-3 again)"
fi
stop

BLOODSHELL_ARGS=--gpu
start "$root/tests/gpu" 1
check "--gpu uses the card" "drawing: GPU, *" "$(drawing)"
# Switch to an opaque background, update just part of it, then return to transparency.
for n in 0 1 2 3 7; do
  call step $n
  shot "gpu-$n"
  check "the same picture, step $n" "same drawn" "$(apart "cpu-$n" "gpu-$n")"
  if [[ $n == 7 ]]; then check "graphs stay on GL" 0 "$(direct)"
  elif [[ -n ${REQUIRE_DIRECT:-} ]]; then check "the strip uses a linear GPU buffer, step $n" 1 "$(direct)"; fi
done
images() { drawing | awk '{print $(NF - 1)}'; }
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

export __EGL_VENDOR_LIBRARY_FILENAMES=/dev/null
BLOODSHELL_ARGS=--gpu
start "$root/tests/gpu"
unset __EGL_VENDOR_LIBRARY_FILENAMES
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
    if (strcmp(name, "glGetError") != 0) return f;
    real_error = (unsigned (*)(void))f;
    return (void *)error;
}
C
cc -shared -fPIC -o "$XDG_RUNTIME_DIR/broken.so" "$XDG_RUNTIME_DIR/broken.c"
cd "$XDG_RUNTIME_DIR" || exit
export LD_PRELOAD=$XDG_RUNTIME_DIR/broken.so
if [[ -n ${REQUIRE_DIRECT:-} ]]; then
  BLOODSHELL_ARGS=
  WITH_GBM=1 start "$root/tests/gpu" 1
  check "without udmabuf the driver makes the buffer" "1 drawing: GPU, *images*" "$(direct) $(drawing)"
  shot no-udmabuf
  check "the same picture without udmabuf" "same drawn" "$(apart cpu-0 no-udmabuf)"
  stop
fi
BLOODSHELL_ARGS=--gpu
start "$root/tests/gpu" 1
unset LD_PRELOAD
check "it starts on the card" "drawing: GPU, *" "$(drawing)"
check "without udmabuf or GBM the strip also uses GL" 0 "$(direct)"
shot no-gbm
check "the same picture without GBM" "same drawn" "$(apart cpu-0 no-gbm)"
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
