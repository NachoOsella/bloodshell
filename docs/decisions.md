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

## The windows share one sheet to draw on

Reading from shared memory to blend is slow, so drawing goes to memory of our own and is then copied to the buffer of
the window. Each window used to have a whole canvas for that. Now there is one sheet of 128 KB for all of them, and what
changed is drawn on it in bands. What a buffer is missing from previous frames is copied from the last buffer, which is
always whole. A band never cuts what is made on a layer of its own (turned or blurred), because each piece would make it
again. A test compares drawing in bands with drawing whole.

## The background is written, not mixed

Drawing a piece starts at the last opaque box that hides everything below it. Its inside is written directly, with no
clearing first and no mixing later. Opening the menus takes 12 % fewer instructions.

## Pixels are mixed by whole rows

Mixing a row used to look for repeated colors to save work. Doing the same operations on every pixel, without a single
condition, lets the compiler do eight at a time, and it is faster even where everything was the same color. The result
is identical bit by bit, and a test compares it with mixing one by one. Letters are still drawn pixel by pixel: they are
so narrow that doing them eight at a time was slower.

## What is large goes back to the system

Blood's runtime raises the size from which `malloc` asks the system for a block of its own to 32 MB. A screenshot takes
9 MB, so it went to the heap, and when it was freed it stayed there under whatever came later. bloodshell lowers the
limit to 1 MB after starting (`bs_large_apart`). After using the region tool, its own memory goes from 34 to about 10 MB,
and opening menus costs the same.

## At rest it gives back what it is not using

Two seconds after starting, reloading or closing a menu, bloodshell collects Lua's garbage, leaves its lists with the
room they use, frees the spare buffers, closes the font files (what was drawn stays, and the next new text opens only its
own), and returns the free pages of the heap and of the stack. It does it once each time. The
text of the config is not kept either: a number is enough to know if it changed.

Together with the way Lua keeps its functions, below, the pages of its own that the reference config writes, in the
container:

| | Before | Now |
|---|---|---|
| At rest | 4.2 MB | 3.0 MB |
| After opening all the menus | 6.8 MB | 4.1 MB |
| After choosing a region | 5.2 MB | 4.1 MB |

Startup takes the same, and CPU is the same or lower.

## Lua's functions are kept in four lists

A config has over a thousand small functions, and each one had a list for its code, its constants, its captures and its
lines. The headers and the unused room of those lists took more than what was in them. Now all the functions share four
lists. Also: an instruction takes 8 bytes and not 12, the line is kept only where it changes, and a table with up to 8
entries is searched one by one, without the index that finds a key in a large one.

## What was tried and did not help

Measured in the container and left out: `--lto=thin` and `--lto=full` (between 0 and 4 % less CPU, within the noise, and
two to three times the build time), expanding the stack functions of Lua in place (1 %), computing the corners by rows
(nothing) and drawing letters eight pixels at a time (worse).

## Drawing with the graphics card is an option, not the default

`bloodshell run --gpu` draws the same list with OpenGL ES, and nothing of it is loaded without the flag. On an
Intel Arc, idle memory goes from 20.6 to 50.7 MB and startup from 50 to 83 ms. With small changes it saves no CPU. With large
animated surfaces it takes 12 to 20% off the bar and Hyprland together, and the card works more:
[the numbers](benchmarks.md#conclusion).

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
it happened. The copy adds lines and file names to errors, and makes `error(message, level)` respect the level. The
changes are listed in `vendor/lua/README.md`. The original package can be used again once Blood includes these changes.

The copy is also faster. Calls and returns built a list of values to throw it away at once, each step of `pairs` was a
whole call, and every access to a table hashed its key with SipHash. A table key is already a number inside the machine,
so one multiplication with a random key is enough; the texts still use SipHash. With ten changes a second, the shell
executes a quarter fewer instructions, counting also the copies it no longer makes of the views.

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

## Round corners cut only where they are

`clip` with `radius` could draw everything inside on a layer and round it at the end, which is what Quickshell's
`ClippingRectangle` does. Here each drawing keeps the corners it touches, almost always none. Only those squares, of the
size of the radius, go through a layer; the rest is drawn as if there was no radius, and what does not touch a corner
is not even compared differently. The card gets the corners as one more number of the call, and starts another call only
when they change.

## An animated GIF is decoded once, if it is small

It is decoded as it plays, never all at once. If all its frames, at the size they are shown, fit in 4 MB, they are kept
and the file is let go; if not, only one is kept and each turn decodes it again. In the container, at 25 frames per
second and drawing on the CPU:

| | CPU | Images in memory |
| --- | --- | --- |
| 20 frames of 128 by 128, shown at 64 | 0.3 % | 0.3 MB |
| 20 frames of 128 by 128, as they are | 0.4 % | 1.3 MB |
| 60 frames of 480 by 480, shown at 200 | 3.3 % | 1.5 MB |

Each frame wakes up the program when it is its turn, and only if it was seen: with the window closed or covered, or with
the image scrolled out of view, nothing wakes up.

## A loop keeps nothing and does not count as moving

A node with `loop` takes its place from the clock, so there is no state to remember and the ones that are equal move
together. Between two steps the window sleeps: it is woken up by a timer, as an animated image is, and not by the
compositor at the rate of the screen. That is why it takes 30 steps per second and not 60 or 144. A
`spinner` of 18 pixels in a bar takes 0.3 % of the CPU in the container. With the screen off
the compositor does not ask for the frame that was drawn, and it stops there.

What turns in a `canvas` is not drawn and then turned: the ends of its lines and arcs are moved, and it is drawn as
usual. Only what has a gradient needs a layer.

## Square corners are round ones out of sight

`corners` did not add anything to the painters, on the CPU or on the graphics card. The box is made longer towards the
side of its square corners, and it is cut with its real edge. What is missing of the border there is a straight strip.

## The theme is resolved in the engine

A color with a name stays as text in the tree, and becomes a number when the nodes are built. Changing the theme builds
the trees again without running a view, and a badly written name can be reported with the node it is in.

## What not every config uses is loaded if it is named

`theme`, `mix`, `ring`, `calendar` and the others are Lua apart from the prelude. They are loaded if one of their names
appears in the config, on its own. With a config that does not use them, startup and memory of its own are the same as
before having them: 39.2 ms and 3.1 MB in the container. The program does grow, by
0.4 MB on disk.

## A config is tried with the same code that draws it

`shot` does not imitate anything: the windows are measured, built and drawn by what the bar uses, and it only adds where a
compositor would put them. `tests/shot` compares the image with the one of Sway, also with a menu open. It does not
receive code from outside through the socket of the running bar: `--eval` only exists there, in a process of its own.

## The opacity of a window is the compositor's

`opacity` on a node paints it again on every step. On a window it is one number sent to the compositor, and only the
function that gives it runs: not the view, nor the layout, nor the drawing. Fading a window of 800 by 600 on every
frame, in the container and on the CPU: 5.8 % with the node, 0.9 % with the window, and one frame drawn in all.

## The permission to take the focus is waited for

A program that opens needs its token in the environment from the start, so the request cannot be answered later without
keeping the launch waiting. It is asked for with a queue of its own and waited for: Sway answers in 0.1 ms. If a
compositor takes more than 50 ms, the program opens without it. Nothing is asked if nobody has clicked or typed in the
last 5 seconds: the compositor would refuse it.

## After a crash, the process replaces itself

Another process watching would take memory all the time to be useful almost never. Here there is only a signal handler:
it closes everything, lets a copy of itself write the report, and calls `execve` on its own binary. It is the same
process for whoever started it, and the programs it had opened are still its children. Blood does not use signals for its
own errors, like an index out of range: it calls `_exit(101)`, so the binary has its own `_exit`.

If the session was locked, the new one locks again. It only ever locks: what the old one knew, even a password half
typed, is erased first.

## With the screen locked, Lua does not see the password or unlock

The field is drawn wherever the config says, but the keys go from the compositor to a C memory page and from there to a
separate process that uses PAM. Lua receives the state and nothing else, so none of its errors can leak the password or
open the session. The downside: you cannot make a custom field that reacts to each letter.

The result is the exit code of that process and not a text. The first version read "SUCCESS" from the pipe, and any
program of the same user could write it through `/proc/PID/fd` and unlock.

It uses PAM's `login` service, which already exists everywhere: a custom one would require installing a file in `/etc`.
If something needed to check the password is missing, it does not lock, and it warns: being locked out is worse.
