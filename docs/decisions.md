# Decisions

Each one says what was chosen, what was measured, and what is still to review.

## The parts of a view that change go in `component`

Blood's Lua VM is the main cost: in a 25-element bar with 10 changes per second, about 70% of the instructions
(callgrind) belong to the interpreter, not to drawing. Running the whole bar again cost 0.78% CPU; with the numbers and
the counter in `component`, 0.55%.

## Nodes are not copied

The constructors (`row`, `text`...) mark and return the same table the config wrote, and Blood flattens lists and skips
`false`/`nil` when converting. With that, that bar dropped from 0.55% to 0.51% CPU. The downside: the same table
cannot be used in two places in the tree.

## Its own canvas plus two or three buffers

Drawing goes to a canvas in shared memory, and from there only the rectangles that the free buffer lacks are copied
into it. Reading from shared memory to blend transparencies would force redrawing, in each buffer, what changed in the
previous one. It costs one more buffer of memory per window.

## Drawing with the graphics card is the default

It was an option while the bar submitted OpenGL work for each small change. Since thin bars share
[linear GPU buffers](#thin-bars-can-share-linear-gpu-buffers-with-the-compositor), the default bar takes 32 to 48% less
GPU time, counting the compositor, than drawing into shared memory ([measurements](benchmarks.md#the-new-default)). It used to
cost 34 MB more PSS and 20 ms of startup, until the driver was [loaded only when needed](#the-graphics-driver-is-loaded-only-when-a-window-needs-it).
A driver that draws in software is discarded unless `--gpu` asks for it. To review: other cards, where these figures can change.

The original [Intel Arc measurements](benchmarks.md#conclusion) showed
idle memory going from 20.6 to 50.7 MB and startup from 50 to 83 ms. For large animated surfaces it saved
12 to 20% of the CPU used by the shell and Hyprland together and increased GPU use.

When the first draw is an opaque rectangle covering the damage, both painters can skip clearing it.
If it covers the entire buffer, the compositor also gets the opaque region in surface coordinates.
A rounded, clipped or translucent background still needs a clear wherever it leaves pixels uncovered.
The EGL context, viewport and size uniform stay in place between draws on the same surface.

## The graphics driver is loaded only when a window needs it

At rest, Mesa and LLVM were 37 of the 57 MB of the everyday bar, which did not draw with them: they were there to allocate
its buffers and in case a menu opened. Now:

- **The buffers come from `/dev/udmabuf`**, which wraps ordinary memory as a dma-buf. No driver is needed in this process, and
  the compositor's card reads them as before. If the device is missing or the import is refused, GBM allocates them.
- **Menus, notifications and any window of up to 1,048,576 device pixels** are painted by the CPU into those buffers.
- **OpenGL is for what the CPU would pay for all the time**: larger windows, the lock screen, and a window that repaints more than
  4 million pixels per second for a while. Opening a menu stays below that limit.
- **Two seconds after the last window closes** the driver is closed, if nothing uses it, and the memory that is only needed to
  open something goes back to the system: the free heap, the list of fonts of fontconfig (it reads its cache again in 5 ms if a new font is
  needed) and the pages of the font files. The driver's libraries stay mapped, about 3 MB: not all of them survive `dlclose`.

Everyday bar in headless Sway at scale 1.25, on the Intel Arc machine:

| | Before | After |
| --- | ---: | ---: |
| PSS at rest | 57.5 MB | 8.8 MB |
| PSS after opening six menus | 57.8 MB | 9.4 MB |
| Private memory at rest | 34.0 MB | 8.0 MB |
| Startup | 63.9 ms | 48.8 ms |
| Control center with a shortcut | 17.1 ms | 17.6 ms |
| System menu with a shortcut | 17.2 ms | 17.3 ms |

About 6.5 of those MB were font files that the kernel could already have taken back under pressure. The rest is memory that was
really in use.

**The cost is CPU while a menu fades in or out.** Opening and closing the control center twice a second without stopping, the bar goes from
3.6% to 4.9% of a core, and the GPU, compositor included, from 1.05% to 0.67%. With a menu open and still there is no difference.
Rows of one color are now mixed sixteen pixels at a time, which took a third of that extra CPU away. `--gpu` keeps the driver
loaded and draws menus with it. To review: a card with its own memory, where the compositor reads these buffers over PCIe.

## Thin bars can share linear GPU buffers with the compositor

This describes `--gpu`. By default the same buffers now serve [more windows](#the-graphics-driver-is-loaded-only-when-a-window-needs-it).

Even a small hover animation can submit a GPU job every refresh. For simple layer surfaces with a short edge
of at most 128 device pixels, an aspect ratio of at least 4:1 and at most 524,288 pixels, the CPU painter can
copy just the stale rectangles into a linear dma-buf. The compositor reads that buffer as a texture. The size
limit bounds the canvas and three buffers to 8 MiB of pixels before stride padding. See the
[everyday bar measurements](benchmarks.md#everyday-bar) for the cost on both sides.

Each buffer must be released by Wayland and its read fences must clear before the CPU writes to it.
A failed allocation, import or synchronization triggers a full OpenGL repaint. A graph or canvas also moves
the surface to OpenGL. It stays there until its buffers are replaced on resize, rescale or reopening.
Popups, app windows and lock surfaces always use OpenGL with `--gpu`.

To check buffer lifetime on a machine supporting the direct path, run
`BENCH_GPU=1 bench/lib/session.sh 1.25 tests/open-close.sh 60 bar-monitor`.
The separate `monitor` test also opens GL popups. Its descriptor count varied between samples on both
the old and new builds on Intel Arc, so it cannot isolate changes in the bar's own buffers.

## A slow sensor does not hold up the drawing

Reading the temperature of an NVMe drive asks the drive, and if it is saving power the read sleeps for about 48 ms. The
control center and the system menu turn on the sensors when they open, so the only thread lost three frames there, and
again every two seconds while they stayed open. That file is now read in a short-lived thread that answers through a pipe.
Until it arrives, the previous temperature stays. The other sensors take 1 ms together: a menu that opens again first shows
what they said last time, and reads them when the drive answers or on the next second. `/proc/PID/stat` of every process is
read in slices of 1 ms, starting 60 ms after the menu asks for the list.

With 2 seconds between openings, so the drive goes back to sleep, eight openings with a shortcut on the Intel Arc machine:

| | Median, before → after | Worst, before → after |
| --- | ---: | ---: |
| Control center | 41.5 → 33.4 ms | 128 → 49.4 ms |
| System | 41.4 → 33.3 ms | 86.1 → 34.4 ms |

## Opening the control center in one frame

What was left missed a frame at 60 Hz. After a couple of seconds idle the processor is at its lowest clock with cold caches,
and the same Lua that takes 0.6 ms in a loop takes between 4 and 9. So what counts is how many instructions there are, and what
happens before the window reaches the compositor:

- **The Lua machine** builds the menu in 0.26 ms instead of 0.63 in a loop, and 1.5 instead of 3.6 after a rest. Tables of up
  to eight entries have no hash index, calls use the arguments where they already are, and `pairs`, `type` and the like do not
  go through vectors. The [list of changes](../vendor/lua/README.md) is with the copy. Building with `--lto full` is part of it.
- **`bloodshell ipc`**, which is what a shortcut runs, starts in 3.8 ms instead of 8. It loaded FreeType, HarfBuzz, fontconfig and
  what they bring, without drawing anything. Now they are opened with `dlopen` when the first font is needed.
- **Garbage collection** ran just before sending the new window, 1 to 3 ms cold. Now it goes after drawing, and waits until a new
  window has shown its first frame.
- **The new window is sent before drawing the others.** The compositor's answer used to arrive 3 ms later, and now 0.5.

With 1.5 seconds between openings, with a shortcut, on the same machine:

| | Median, before → after | Openings in one frame, before → after |
| --- | ---: | ---: |
| Control center | 33.5 → 17.2 ms | 4 of 24 → 22 of 24 |
| System | 33.2 → 17.2 ms | 4 of 12 → 10 of 12 |

The ones that still take two frames are nearly always the first and the third since the bar started: the graphics driver takes 11
to 12 ms with what it draws for the first time.

## Graphs with `--gpu`

A moving graph used to build two images on the CPU and upload them every frame. Now each pair of samples describes
a strip of the line or its fill. The shader draws those strips with the other shapes. When only one sample changes,
both painters repaint just the neighboring segments.

For a 960×360 graph with 120 changing samples and a gradient, CPU time per frame went from 7.62 to 0.83 ms.
The process kept the GPU busy 1.29% of the time, down from 3.37%, and its resident GPU memory went from 63.8 to
15.9 MiB. Both builds delivered 247 frames in four seconds. These are medians of five runs per build, alternating
with `1dcdd86`, on an Intel Arc in headless Sway at scale 1.25. The everyday bar showed little change in GPU use.

To compare two release binaries with the same graph, save the first as `build/before` and run the following after building the second.

```sh
BENCH_GPU=1 bench/lib/session.sh 1.25 python3 bench/graph.py build/before build/bloodshell
```

## A box that moves repaints only its edge

The changes come from comparing two draw lists. When a plain box or a frame changes only its place or its size, what both
have in common looks the same, so only the strips around it are repainted. Marking a region of a 1920x1200 screen, with
its four dark boxes, went from 64% to 4% of a core at 60 positions per second. A test compares 300 random changes
against drawing everything.

## A frame that only fades colors is not laid out again

With 10 workspace changes per second, callgrind counted 608 million instructions in 10 seconds. The layout was computed
twice per frame although only colors were moving, every blended pixel was a function call, and after each change Lua
walked every value of every service to know which ones were still being read. Now an animation says whether it changed a
size, a row of one color is mixed once, each service counts its readers, and what Hyprland answers is compared in Blood
before going to Lua. That leaves 466 million, 23% less. The captures of the whole config are the same as before.

## The everyday bar between updates

The compositor sets the width of an edge-to-edge bar with a fixed height. Measuring that width again only repeated
work. When the pointer changes a background, the window keeps its draw list and updates the affected fills with
their inherited opacity. A fill appearing or disappearing, a different text color or a change in geometry still
rebuilds the list.

A progress fill in a stack can change width independently of the label above it. Only the rounded end moves once
the fill is wide enough for both corners. When a passive fill moving linearly is the only animation, the window
can sleep until the next device pixel changes. A new event wakes it immediately. The
[everyday bar measurements](benchmarks.md#everyday-bar) include both drawing backends.

## Effects are drawn on a layer the size of what is repainted

Gradients, shadows and turned text go first to a small canvas and from there to the window. Each pixel depends on its
position and not on the area requested, so partial repainting still gives the same as drawing everything; a test
compares them pixel by pixel. Whoever does not use them pays nothing: the everyday config stays at 4.0 MB private.

Only one corner of each size of a box's shadow is blurred, and the sides repeat it. Moving a 400x460 panel at 50 frames
per second goes from 3% to 10% CPU with a 24-pixel shadow; blurring it whole and dividing at each pixel, it was 23%.
A shadow that does not change costs nothing.

## Background blur is requested from the compositor

bloodshell does not see what is behind its windows. `ext-background-effect-v1`, which Hyprland 0.57 and niri 26.04
have, lets it ask for the blur with the exact shape of each box, without rules in the compositor's config.

## Hover and animations do not go through Lua

Hover colors, pressed state and transitions are resolved in Blood on the already converted tree. Moving the pointer or
advancing a frame does not run the config.

## Reference Quickshell in the container

Arch hosts are blocked where it is developed, so it is compared against Quickshell 0.3.2 from Nixpkgs, the same version.
It is not the Arch package and drawing is done in software: those numbers are only indicative. The ones that matter are
measured with `bench/run` on the machine with the Intel Arc.

## `pkg/lua` is copied into `vendor/lua`

The 0.0.23 package does not record which line each instruction is on, and without that a config error cannot say where
it happened. The copy adds lines and file names to errors, and makes `error(message, level)` respect the level. It also
avoids repeated lookups on insertion and compares plain component properties and service values inside the VM.
The prelude falls back to Lua for metatables or deep nesting. It identifies a component by its function and slot
so garbage collection can move the function without invalidating the component.
The changes are listed in [the vendored package](../vendor/lua/README.md).

## A new config does not inherit the previous `state`

On reload, a clean Lua VM is created. Passing the old state over would mean guessing which values still make sense
with the new code. What the services publish is kept, and the windows that still exist reuse their surface, so they do
not flicker. What has to survive is asked for by name: `keep` across a reload, and `persist` also on disk.

## Sound is read with libpipewire and changed with `wpctl`

With two virtual outputs and a virtual microphone, 200 volume changes in a row:

| | Memory (PSS) | CPU per change | Data per change |
| --- | --- | --- | --- |
| `pw-dump --monitor` | 1.8 to 2.5 MB, in another process | 0.6 ms, plus reading the JSON | 12 KB |
| `csrc/audio.c` | 0.6 to 1.3 MB, in the same process | 0.4 ms with everything | nothing to parse |

A real card publishes much more than a virtual node, and `pw-dump` repeats the whole object on every change. Requests
do go through `wpctl`: it takes about 7 ms, it knows when the volume is saved on the card and not on the node, and it
runs one at a time, so dragging a control does not pile up processes.

## The clipboard uses `wlr-data-control` and not `wl-clipboard`

`wl-paste --watch` is one more process all the time and another for each copied item, and `wl-copy` leaves one serving
the text. They take little memory (0.2 to 0.3 MB each), but with the protocol it is 100 lines of C, no process and one
dependency fewer. What was copied stays available when the menu closes, because bloodshell serves it; in exchange, if
bloodshell closes, the last thing copied from it is lost. `wlr-` is used and not `ext-data-control` because Hyprland,
niri and Sway 1.9 have it; the new one is missing in the last.

## The outside click on a menu is caught on a transparent surface

Hyprland has its own request (`hyprland-focus-grab`). On Sway and niri, while a menu with keyboard focus is open, each
monitor has a one-pixel surface stretched behind it on the bar layer, without covering the bars that reserve space.
`xdg_popup.grab` would do the same without surfaces, but it is only valid with a click or key just received, and a menu
also opens through IPC.

## With the screen locked, Lua does not see the password or unlock

The field is drawn wherever the config says, but the keys go from the compositor to a C memory page and from there to a
separate process that uses PAM. Lua receives the state and nothing else, so none of its errors can leak the password or
open the session. The downside: you cannot make a custom field that reacts to each letter.

The result is the exit code of that process and not a text. The first version read "SUCCESS" from the pipe, and any
program of the same user could write it through `/proc/PID/fd` and unlock.

It uses PAM's `login` service, which already exists everywhere: a custom one would require installing a file in `/etc`.
If something needed to check the password is missing, it does not lock, and it warns: being locked out is worse.
