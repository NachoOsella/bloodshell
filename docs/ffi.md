# C layers

Everything that makes a decision is in Blood. C keeps only what Blood cannot express or what already exists as a
library. Blood sees these layers in `engine/sys/native.blood`.

| File | Library | Why it is in C |
| --- | --- | --- |
| `engine/csrc/wl.c` | libwayland-client, xkbcommon | libwayland reports through tables of callbacks and variadic functions, which Blood's FFI cannot express. It translates everything into a queue of flat events that Blood reads one at a time. It also creates the buffers' `memfd`s. With `ext-session-lock` it requests the lock and creates its surfaces; `bs_lock_end`, which unlocks, is called from a single place in `engine/app/lock.blood`. |
| `engine/csrc/text.c` | FreeType, HarfBuzz, fontconfig | They are large structs with internal pointers. It exposes opening a font, measuring, shaping a line and copying a glyph. |
| `engine/csrc/sys.c` | libc | Creating processes with pipes and `pidfd`, Unix sockets, `inotify`, wall-clock `timerfd`, disk space, a user's name (NSS), and writing a password while wiping the copy (`explicit_bzero`: an ordinary wipe can be optimized away by the compiler). They are system calls with C structs and macros; descriptors and numbers are returned. Who waits for them and what is done with them is decided in Blood. |
| `engine/csrc/net.c` | libc | Kernel notification when an interface, an address or a route changes (`rtnetlink`), and the IPv4 address of an interface: `socket`, `bind` and `ioctl` with C structs. What gets published is decided in Blood. |
| `engine/csrc/capture.c` | libwayland-client | Copies a monitor or a window, with `ext-image-copy-capture`, `wlr-screencopy` or `hyprland-toplevel-export`. It is in C because of the callbacks, and because writing six million pixels to a file, or shrinking them ten times per second for a `preview`, is a plain loop over memory the compositor fills. |
| `engine/csrc/audio.c` | libpipewire | Its API is made of macros, tables of callbacks and its own binary format (SPA). It stores the audio nodes, their volume and their links, and Blood reads them one at a time. With `audio.listen` it also reads the samples to find the loudest one: that connection, with its own thread, exists only meanwhile. It is opened with `dlopen` when the config reads `audio`: nobody else pays for its memory, and the engine starts without PipeWire. Building it needs its headers. |
| `engine/csrc/gpu.c` | EGL, OpenGL ES 3, libwayland-egl (`dlopen`) | Only with `--gpu`. EGL needs libwayland's own pointers, and OpenGL is hundreds of C macros and functions that the driver hands out at run time. It has the shader and one call that draws a list of boxes; which boxes, in what order, what is repainted and what is kept in each texture is decided in `engine/ui/gpu.blood`. Without `--gpu` nobody loads a driver. Building it needs the headers of `libglvnd`. |
| `engine/csrc/direct.c` | libgbm (`dlopen`), linux-dmabuf-v1 | Allocates linear buffers on EGL's render node and negotiates import with the compositor. It waits for read fences and synchronizes CPU writes with the kernel. Blood chooses the surfaces and damaged regions. Without GBM headers the allocator returns unavailable. |
| `engine/csrc/clipboard.c` | libwayland-client | `wlr-data-control`: the same callbacks as `wl.c`. It passes descriptors; Blood reads and writes them without blocking. It connects to the protocol only when someone reads or copies. |
| `engine/csrc/session.c` | libwayland-client | `ext-idle-notify` and `hyprland-global-shortcuts`, for the same reason. Each one connects the first time the config uses it. |
| `engine/csrc/windows.c` | libwayland-client | `wlr-foreign-toplevel-management`, for the same reason. It keeps the title, program, state and monitors of each foreign window while someone reads `windows`. |
| `engine/csrc/spaces.c` | libwayland-client | `ext-workspace-v1`, for the same reason: the workspaces of the compositors that have no socket of their own. |
| `engine/csrc/auth.c` | libpam (`dlopen`) | The lock password and the code that checks it. It is in C for two reasons: PAM asks with a callback and structs with pointers, and in Blood every text is copied and released without being erased. Here the letters go from the key to a fixed page (`mlock`, outside the core dumps), from there to the pipe, and are overwritten with zeros; Blood sees only how many there are. `bs_auth_run` runs in another process. The PAM ABI is declared in the file, so building does not need its headers. |
| `engine/csrc/gen/` | wayland-scanner | Code generated from `protocols/*.xml` with `protocols/generate.sh`. |

Rules: no C function keeps pointers to Blood memory, texts travel with their length, and errors come back as numbers.
Drawing, tree comparison and damage belong to Blood.
