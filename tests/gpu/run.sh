#!/usr/bin/env bash
# `--gpu` gives the same picture as the CPU, and without a card, or when it stops working, the CPU takes over.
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
export BLOODSHELL_ARGS=
start "$root/tests/gpu"
check "the CPU, unless told otherwise" "drawing: CPU" "$(drawing)"
for n in 0 1 2 3 7; do call step $n; shot "cpu-$n"; done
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
#include <string.h>
#include <unistd.h>
static unsigned (*real_error)(void);
static unsigned error(void) { return access("/proc/self/cwd/reset", F_OK) == 0 ? 0x0507 : real_error(); }
void *dlsym(void *lib, const char *name) {
    static void *(*real)(void *, const char *);
    if (!real) real = dlvsym(RTLD_NEXT, "dlsym", "GLIBC_2.34");
    if (!real) real = dlvsym(RTLD_NEXT, "dlsym", "GLIBC_2.2.5");
    if (strcmp(name, "gbm_bo_create") == 0) return NULL;
    void *f = real(lib, name);
    if (strcmp(name, "glGetError") != 0) return f;
    real_error = (unsigned (*)(void))f;
    return (void *)error;
}
C
cc -shared -fPIC -o "$XDG_RUNTIME_DIR/broken.so" "$XDG_RUNTIME_DIR/broken.c"
cd "$XDG_RUNTIME_DIR" || exit
export LD_PRELOAD=$XDG_RUNTIME_DIR/broken.so
start "$root/tests/gpu" 1
unset LD_PRELOAD
check "it starts on the card" "drawing: GPU, *" "$(drawing)"
check "without GBM the strip also uses GL" 0 "$(direct)"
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
finish
