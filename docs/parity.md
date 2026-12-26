# Parity with the Quickshell config

Compares `bloodshell/` with `quickshell/` from the dotfiles, feature by feature. The list comes from the `README.md` and
the QML of the original config.

- **Done**: tested, does the same thing.
- **Different**: tested, with a difference that is explained.
- **Untested**: written, but there was nothing here to check it with.

There are no missing features.

## How it was tested

- **Use:** `tests/config/run.sh DOTFILES` drives the config with a virtual pointer and keyboard and checks about 145
  things in 25 s.
- **Appearance:** `bench/parity.sh DOTFILES docs/parity 1 1.25` takes 19 screenshots of each, at the same time and with
  the same data. They are in [1](parity/1) and [1.25](parity/1.25), Quickshell on the left or on top.
- **Where:** headless Sway 1.12, with Hyprland, iwd, BlueZ, UPower, power profiles and a fake media player. PipeWire,
  `cliphist` and `qalc` are the real ones.

**Still to run on real Hyprland**, with your Wi-Fi, your Bluetooth and your battery. The differences that could appear
are the ones that depend on the compositor: focus of the menus, background blur and `hl.dsp.*`.

## Bar

| Feature | Status | Note |
| --- | --- | --- |
| Workspaces 1 to 5, 1 to 6 with two monitors, the rest only when in use | Done | empty, occupied, active and urgent |
| Click and wheel on workspaces | Done | the request that reaches the Hyprland socket was checked |
| Track with progress, click, play/pause and wheel | Done | |
| Recording, screen sharing, microphone in use and keeping awake | Done | |
| Tray: click, middle, right and wheel; menus and submenus | Different | icons that are not square keep their proportions; Quickshell stretches them |
| Bluetooth, network, volume, battery, bell, clock, control and session | Done | with their middle and right clicks |
| Memory, only above 80% | Done | with a fake `/proc/meminfo` |
| Bar per monitor, connecting and disconnecting one | Done | |

## Menus

| Feature | Status | Note |
| --- | --- | --- |
| Only one open, Escape, Back and closing 700 ms after the pointer leaves | Done | |
| Click outside for the ones that ask for keyboard | Untested | uses `hyprland-focus-grab-v1`, which Sway does not have |
| Control: switches, volume, brightness, music, system and navigation | Done | |
| Network: search, connect with password, disconnect and graph | Done | without `iwd-client.py`: it talks to iwd over D-Bus |
| Sound: volumes, programs and choosing output | Done | choosing input, untested: there was only one microphone |
| Bluetooth: pair, disconnect, forget and battery | Done | |
| Power: battery, profiles, automatic and brightness | Different | "Health" shows 94%; Quickshell showed 9400% |
| System: CPU, memory, disk, temperatures and processes | Done | with fake sensors |
| Music: progress, controls, shuffle and repeat | Done | several players at once, untested |
| Calendar: months, today and week | Done | |
| Notifications: groups, dismiss, clear and do not disturb | Done | |
| Session: letters L S E R P, and two presses to reboot and shut down | Done | |
| Clipboard: search, paste, delete and images | Done | |
| Calculator: keyboard, buttons, history and copy | Done | |

## Notifications, OSD and screenshots

| Feature | Status | Note |
| --- | --- | --- |
| Notifications: up to three, actions, photo, preview, urgency and countdown | Done | |
| OSD for volume, microphone and brightness | Done | |
| Screenshot of region, window, screen and everything | Done | with the real `screenshot-all.sh`: exact size, clipboard and notification |
| Recording: choosing what, sound, microphone, time and stopping | Different | still to test with `gpu-screen-recorder`, which needs a GPU; a substitute was used |
| Night light and keeping awake | Done | checked that `hyprsunset` starts and that the inhibitor is requested |
| Lock with `hyprlock` | Done | checked that it calls it |

## IPC

The 20 group and function names are the same. In `binds.lua` only `qs ipc call` changes to `bloodshell ipc call`.

## Drawing differences

- Text sits 1 or 2 pixels off from where Qt puts it, and the bar modules are 1 or 2 pixels narrower.
- In the screenshots, the calculator and the clipboard show the focused field only in bloodshell. Quickshell asks
  Hyprland for focus, and on Sway it does not receive it.
- The samples in the CPU chart do not match because each program measures at its own moment.
