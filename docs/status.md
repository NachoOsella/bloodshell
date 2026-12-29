# Status

| Phase | Status |
| --- | --- |
| 0. Base and performance test | done, at scale 1 and 1.25 |
| 1. Runtime | done |
| 2. Widgets and animations | done |
| 3. Windows | done |
| 4. Services without D-Bus | done |
| 5. D-Bus | done |
| 6. Completion | done; niri is experimental |
| 7. Config port | done and tested with fake data; the [cutover](parity.md) waits for the maintainer's decision |
| 8. Benchmarks | [measured on an Intel Arc, inside Hyprland](benchmarks.md), at scale 1.25 (including two monitors and reload); scale 1 and 30-minute long use are not in the latest quick run |
| After the plan | what Quickshell had and this did not: [the comparison](quickshell.md) |

## What is still to test on a real machine

The integration tests use headless Sway and fake D-Bus programs. The [benchmarks](benchmarks.md#quickshell-comparison)
and GPU rendering tests also ran on an Intel Arc. The following checks still need a real desktop.

- **Real Hyprland:** focus with `hyprland-focus-grab-v1`, the background blur (`blur`, already seen on a real niri, and the one from `rules.lua`), and unplugging and plugging back in the HDMI monitor.
- **Real hardware:** the lid and battery, a Bluetooth headset, Wi-Fi with iwd or NetworkManager, panel brightness and Spotify.
- **Permissions and lock:** the polkit agent and the lock screen with real Hyprland and Arch's PAM.
- **Other GPU drivers** and a full day drawing with the card, now the default, on a physical display.
- **Global shortcuts, previews of windows, the list of windows and the `opacity` of a window in Hyprland:** only against imitations of it.
- **Coming back after a crash with the session locked:** on Sway. Hyprland only accepts it with `misc:allow_session_lock_restore`.
- **Several Bluetooth adapters, pairing with a code, and the speed of the cable:** with a fake BlueZ and in the container.
- **The login screen:** with greetd's `fakegreet`, not with a real login.
- **Monitors on a cable (DDC), the sensors of each brand of card, and the keyboard layouts of Hyprland and niri:** with imitations of
  the kernel and of their sockets.
- **The packages:** the ones of Debian and Nix were built and run in the container, and the one of ARM in an emulator. Nobody has
  installed the ones of Arch and Fedora yet.
- **A touch screen:** with a pointer disguised as a finger, in Sway.
- **Suspend and resume**, and a full day of use.

## Known limits

- An SVG with text inside (`<text>`) is drawn without that text.
- On niri and Sway, the `wm` service covers the basics: workspaces, active window and monitors.
- What Quickshell can do and this cannot: [the comparison](quickshell.md#what-is-missing-here).

## Phase 1: runtime

Tested with `engine/lua/runtime_tests.blood` and by hand on headless Sway:

- Changing a value re-runs only the component that reads it. With 100 changes, `stats` shows the bar view ran 1 time and the component 100 times.
- An infinite loop or an error in one view leaves the others running, and the view recovers by itself when what it read changes.
- A service starts when someone reads it and stops when nobody uses it.
- It reloads on save. If the new config fails, the previous one keeps running, with the file and line on screen.
- `run`, `check`, `shot`, `ipc call`, `inspect`, `stats` and `reload`.
