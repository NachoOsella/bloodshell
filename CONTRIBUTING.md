# Contributing to bloodshell

Contributions are welcome. Before writing a large change or adding a new Lua API, open an issue to agree on the design
and make sure it fits the engine.

## Branches

- **`dev`** is where new features and fixes land. **Open pull requests against `dev`**, not `main`.
- **`main`** stays releasable and never takes direct pushes. When `dev` has a batch of features ready to ship, bump
  `version` in `engine/package.blood`, run `python3 tools/embed.py`, and open a pull request from `dev` to `main`.
- **CI and releases:** GitHub Actions CI runs only on pull requests targeting `main` and on pushes to `main` (not on
  `dev`). When `main` is updated with a new `version` in `engine/package.blood` whose `vX.Y.Z` tag does not exist yet,
  CI runs all checks and integration tests and automatically builds and publishes the new release with updated binaries
  and packages.

Keep each pull request focused on a single feature or fix. If a change grows into two unrelated parts, split it into
separate pull requests.

## Principles

- **Cost to non-users.** A feature should not add startup time, idle memory, or CPU work to configs that do not use it.
  Optimizations stay only when measured and proven to help. Record the reasoning and numbers in
  [docs/decisions.md](docs/decisions.md).
- **Small, consistent Lua API.** Check existing widgets, services, and conventions in [docs/api.md](docs/api.md) before
  adding new ones.
- **Renderer parity.** Any new visual node property must produce identical output on CPU and `--gpu`, work with partial
  repaints ([engine/ui/scene_tests.blood](engine/ui/scene_tests.blood)), and account for compositor `blur`, hit-testing,
  and `click_through = "background"`.
- **Minimal C layers.** Keep `engine/csrc/` thin and document why each file exists in [docs/ffi.md](docs/ffi.md).
  Security-sensitive paths (screen lock, PAM, polkit) must validate inputs, ownership, and permissions carefully.
- **Plain English.** Keep comments and docs short, in plain English, and focused on *why*.

## Where things are

| | |
| --- | --- |
| `engine/app` | Main program: windows, event loop, commands, screen lock. `stage.blood` implements `check` and `shot`. |
| `engine/ui` | Tree and layout (`tree`), animations (`look`), draw list (`scene`), CPU/GPU painters (`paint`, `effects`, `gpu`), text, images. |
| `engine/lua` | `prelude.lua` is the core Lua API, `extras.lua` is lazy-loaded only when referenced, `convert.blood` turns Lua nodes into the UI tree. |
| `engine/svc` | Native services: audio, network, compositor (`wm`, `hypr`, `sway`, `niri`), D-Bus. |
| `engine/csrc` | Thin C layers (see [docs/ffi.md](docs/ffi.md)). |
| `vendor/lua` | Embedded Lua VM. |
| `tests` | Integration tests, each running in a headless Sway session. |
| `packaging` | Distribution packages and release files. |
| `bench` | Benchmarks and reference desktop configs for bloodshell and Quickshell. |

## Development setup

Install the build dependencies for your distribution (see
[docs/getting-started.md#from-the-source](docs/getting-started.md#from-the-source) or run `packaging/ubuntu.sh` on
Ubuntu/Debian) and build the binary:

```sh
tools/build.sh
```

To preview a UI change without a running compositor:

```sh
build/bloodshell shot examples/widgets out.png
```

## Editing generated files and docs

- `engine/lua/prelude.blood` and `engine/app/pages.blood` are **generated**. Edit `engine/lua/*.lua` and `docs/api/*.md`,
  then run `python3 tools/embed.py` (or `tools/build.sh`).
- Every new property, widget, function, or service field must be documented in `docs/api/` with its name in the first
  column of a table. `python3 tools/docs.py` verifies both sides and runs every example; editor completions are generated
  from the same docs.
- New node properties must be added to `set()` and `PROPERTIES` in `engine/lua/convert.blood`.
- When an example changes, regenerate its preview for `docs/gallery.md` with `tools/gallery.py NAME`.

## Before opening a pull request

Run the local CI checks and integration tests (needs `shellcheck` and `sway`):

```sh
tools/ci.sh        # embed check, blood check/lint/test, release build, shellcheck, examples, docs
tests/all.sh       # integration tests in headless Sway
```

To run a single integration test:

```sh
bench/lib/session.sh 1 bash tests/shot/run.sh
```

If your change affects startup time, binary size, memory, or frame performance, measure before and after:

```sh
bench/compare.py BEFORE AFTER --only size,micro,mem
```

## Reporting bugs

A bug is resolved faster when you include:

- Your compositor and its version.
- The output of `bloodshell run` (and `bloodshell doctor` if a service is involved).
- The shortest config that reproduces the issue.
- The output of `bloodshell inspect` for layout or drawing problems.
