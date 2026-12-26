# Status

| Phase | Status |
| --- | --- |
| 0. Base and performance test | done, at scale 1 and 1.25 |
| 1. Runtime | done |
| 2. Widgets and animations | done |
| 3. Windows | done |
| 4. Services without D-Bus | done |
| 5. D-Bus | done |
| 6. Completion | done; niri and the lock screen are experimental |
| 7. Config port | done and tested with fake data; the [cutover](parity.md) waits for the maintainer's decision |
| 8. Benchmarks | done, [with software rendering](benchmarks.md); missing on the Intel Arc with Hyprland |
| After the plan | what Quickshell had and this did not: [the comparison](quickshell.md) |

## What is still to test on a real machine

Everything was tested in a container without a graphics card, with headless Sway and fake D-Bus programs. Not checked yet:

- **Real Hyprland:** focus with `hyprland-focus-grab-v1`, the background blur (`blur`, already seen on a real niri, and the one from `rules.lua`), and unplugging and plugging back in the HDMI monitor.
- **Real hardware:** the lid and battery, a Bluetooth headset, Wi-Fi with iwd or NetworkManager, panel brightness and Spotify.
- **Permissions and lock:** the polkit agent and the lock screen with Arch's PAM. The lock is off by default, and the config still uses hyprlock.
- **`--gpu` on a graphics card:** only against Mesa's software driver, where the whole config gives the same picture as on the CPU.
- **Global shortcuts, previews of windows and the list of windows of Hyprland:** only against imitations of it.
- **The login screen:** with greetd's `fakegreet`, not with a real login.
- **Suspend and resume**, and a full day of use.

## Known limits

- An SVG with text inside (`<text>`) is drawn without that text.
- On niri and Sway, the `wm` service covers the basics: workspaces, active window and monitors.
- What Quickshell can do and this cannot: [the comparison](quickshell.md#what-is-missing-here).

## Phase 0: minimal bar

25 elements, 1920x1200 at 1.25. Median of 20 startups and 5 runs of each other scenario, alternating the order.

| Measure | Goal | bloodshell | Quickshell OpenGL | Quickshell Vulkan | Result |
| --- | --- | --- | --- | --- | --- |
| PSS idle | 8 times less | 4.8 MB | 176.8 MB | 137.8 MB | 28 times less than the best |
| Startup until the bar is visible | 4 times less | 25 ms | 211 ms | 174 ms | 7.0 times less |
| CPU with 10 changes per second | 4 times less | 0.47% | 3.17% | 3.69% | 6.7 times less |
| CPU idle | less than 0.1% | 0.00% | 0.00% | 0.00% | met |

At scale 1, already with the phase 1 runtime (6 startups and 2 runs of 6 to 8 s: quick measurement):

| Measure | bloodshell | Best Quickshell | Times less |
| --- | --- | --- | --- |
| PSS idle | 6.2 MB | 137.8 MB | 22 |
| Startup | 18.9 ms | 134.7 ms | 7.1 |
| CPU with 10 changes per second | 0.54% | 2.84% | 5.3 |
| CPU idle | 0.00% | 0.00% | met |

The raw data is in `bench/results/phase0-125.jsonl` and `bench/results/phase1-1.jsonl`.

Limits of this measurement:

- It was done in a container without a GPU, with headless Sway. Quickshell draws in software, which is its worst case. It still needs to be repeated on the Intel Arc with Hyprland, where the CPU difference may be smaller.
- Quickshell is 0.3.2, but from Nixpkgs, not the Arch package: Arch's servers cannot be reached from the container.
- Idle was measured for 20 s per run, not 60 s. The final measurement uses 60 s.

## Phase 1: runtime

Tested with `engine/lua/runtime_tests.blood` and by hand on headless Sway:

- Changing a value re-runs only the component that reads it. With 100 changes, `stats` shows the bar view ran 1 time and the component 100 times.
- An infinite loop or an error in one view leaves the others running, and the view recovers by itself when what it read changes.
- A service starts when someone reads it and stops when nobody uses it.
- It reloads on save. If the new config fails, the previous one keeps running, with the file and line on screen.
- `run`, `check`, `ipc call`, `inspect`, `stats` and `reload`.
