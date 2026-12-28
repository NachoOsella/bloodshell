# Compared with Quickshell

For whoever comes from [Quickshell](https://quickshell.org), or is choosing. It was made by going through the types of
Quickshell 0.3.2 one by one. How much each one uses is in [benchmarks](benchmarks.md); here is what each one can do.

The main difference is what there is around it. A Quickshell config is QML, and has the whole of Qt within reach. A
bloodshell config is Lua, and has what this engine draws and connects to.

## What there is in both

| Quickshell | bloodshell |
| --- | --- |
| `PanelWindow`, `WlrLayershell` | [`window`](api/windows.md#window), [`overlay`](api/windows.md#overlay) |
| `PopupWindow`, `PopupAnchor`, `HyprlandFocusGrab` | [`popup`](api/windows.md#popup), which closes by itself on an outside click |
| `FloatingWindow` | [`app_window`](api/windows.md#app_window) |
| `Region` as `mask`; `BackgroundEffect` | `click_through = "background"`; `blur` on any [node](api/nodes.md#look) |
| `Variants`, `ShellScreen` | `each = "monitor"`, [`monitors`](api/windows.md#monitors) |
| `ScreencopyView` | [`preview`](api/widgets.md#preview), `capture` |
| `WlSessionLock` with `PamContext` | [`lock_screen`](api/lock.md) and `bloodshell lock` |
| `Greetd` | [`greetd`](api/greeter.md) |
| `Process`, `FileView`, `Socket`, `SocketServer`, `IpcHandler` | [`spawn`, `exec`, `file`, `socket`, `socket_server`, `ipc`](api/basics.md) |
| `PersistentProperties`, `JsonAdapter` | [`keep`, `persist`](api/state.md#what-survives) |
| `HyprlandWindow` | [`opacity`](api/windows.md#properties-of-all-of-them) of a window, also with `alpha-modifier-v1` |
| `ClippingRectangle` | `clip` and `radius` on any [node](api/nodes.md#look) |
| `SystemClock`, `EasingCurve`, `ColorQuantizer` | `time`, `ease`, `image_colors` |
| `IdleMonitor`, `IdleInhibitor`, `ShortcutInhibitor`, `GlobalShortcut` | `idle`, `idle_inhibit`, `inhibit_shortcuts`, `shortcut` |
| `Hyprland`, `I3`, `WindowManager` | [`hypr`, `sway`, `wm`](api/compositor.md): the same `wm` for Hyprland, Sway, niri and `ext-workspace-v1` |
| `ToplevelManager` | [`windows`](api/compositor.md#windows) |
| `Pipewire`, with `PwNodePeakMonitor` and its links | [`audio`](api/sound.md#audio) |
| `Mpris`, `Bluetooth`, `UPower`, `PowerProfiles` | [`media`](api/sound.md#media), [`bluetooth`](api/network.md#bluetooth), [`battery`, `power`](api/system.md#battery) |
| `Networking`, with NetworkManager | [`network`](api/network.md#network), with NetworkManager or iwd |
| `NotificationServer`, `SystemTray`, `QsMenuOpener`, `DesktopEntries`, `PolkitAgent` | [`notifications`, `tray`, `apps`](api/programs.md), [`polkit`](api/permissions.md) |

## What only bloodshell has

- **Services that in Quickshell are written by hand**, almost always with a process that runs every so often:
  [`system`](api/system.md) (CPU, memory, every sensor, disks, processes), [`gpu`](api/system.md#gpu),
  [`brightness`](api/system.md#brightness), also of monitors on a cable, [`session`](api/system.md#session), the
  [`keyboard`](api/system.md#keyboard) layout, network traffic, and the [clipboard](api/programs.md#clipboard).
- **Wi-Fi through iwd**, without NetworkManager.
- **Drawing without the graphics card**, or with it: Quickshell always loads a driver. Here `--cpu` avoids it, and
  if the card stops working the CPU takes over.
- **An error stays where it happened.** A view that fails, or that never ends, leaves the others running, and Lua cannot
  block the drawing for longer than its limit.
- **After a crash** both open again by themselves. If the session was locked, this one also locks again, so there is
  somewhere to type the password.
- **`toast_stack`**, `list` with thousands of rows, `bar_layout`, `calendar`, `tabs` and `ring`, already made.
- **A config can be tried without a screen.** [`check` and `shot`](agents.md) say what is wrong, with the place, and draw
  it in an image: Quickshell needs a compositor for both.
- **[Themes and styles](api/state.md#theme-and-styles)**: colors with a name, that change without running the views again, a
  `palette` from the wallpaper that is also written for other programs, and a [kit](api/kit.md) that takes them.
- **Any program on D-Bus, without compiling anything:** [`dbus`](api/integrations.md#dbus). In Quickshell it takes a C++ plugin or a
  process with `gdbus`. There are also [`http`](api/integrations.md#http) and services of your own.

## What is missing here

Because it is part of Qt, and this engine does not have it:

- **Shaders and effects on anything.** There are gradients, shadows, box blur and curves, but not `ShaderEffect`,
  `MultiEffect` or 3D.
- **Video**, and animated WebP. Animated GIFs do [play](api/widgets.md#image).
- **Ready-made controls.** Qt Quick Controls has tables and many more than the [kit](api/kit.md), and here there is no input method
  (IME) for writing in Chinese or Japanese.
- **Accessibility.** Screen readers cannot read the windows.
- **Plugins in C++**, and libraries of components made by other people. A module is a Lua file.
- **X11.** Only Wayland.

And what Quickshell connects to and this does not:

- **PAM on its own.** `PamContext` serves for any question. Here PAM is only behind the lock screen, in a separate
  process, so that the password never reaches the config.
- **NetworkManager profiles.** They are not read or edited, except to change a password.

## What to think about before choosing

Quickshell has years of use, on many machines, and many configs to start from. bloodshell is new: what has been
tested, and what has not been outside a container, is in [status](status.md).
