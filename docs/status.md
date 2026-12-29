# Status

What has been tested, where, and what is missing.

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
- **Suspend and resume**, and a full day of use. The latest benchmark run has neither scale 1 nor the 30 minutes of long use.

## Known limits

- An SVG with text inside (`<text>`) is drawn without that text.
- On niri and Sway, the `wm` service covers the basics: workspaces, active window and monitors.
- What Quickshell can do and this cannot: [the comparison](quickshell.md#what-is-missing-here).
