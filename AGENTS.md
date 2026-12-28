# Working on bloodshell

To write a config, and not the engine: [docs/agents.md](docs/agents.md).

## Where things are

| | |
| --- | --- |
| `engine/app` | The program: windows, loop, commands. `stage.blood` is `check` and `shot`. |
| `engine/ui` | Tree and layout (`tree`), animation (`look`), draw list (`scene`), painters (`paint`, `effects`, `gpu`), text, images. |
| `engine/lua` | `prelude.lua` is the Lua API, `extras.lua` what is loaded only if it is named, `convert.blood` goes from Lua's nodes to the tree. |
| `engine/svc` | The services: sound, network, D-Bus. |
| `engine/csrc` | Thin C layers. Each one has its reason in [docs/ffi.md](docs/ffi.md). |
| `vendor/lua` | The Lua VM. |
| `tests` | Integration tests, each in a headless Sway. |
| `packaging` | What is published in a release, for each distribution. Merging a bumped `version` in `engine/package.blood` to `main` publishes `vX.Y.Z` automatically after CI passes. |
| `bench/config` | The desktop that is measured, for bloodshell and for Quickshell. What changes in one changes in the other. |

## Branches and pull requests

- Never push directly to `main`. Every feature or fix goes through a pull request.
- Open feature and fix PRs against `dev`. When a batch of features is ready to release, bump `version` in
  `engine/package.blood`, run `python3 tools/embed.py`, and open a PR from `dev` to `main`.
- CI runs only on PRs targeting `main` and pushes to `main`. Once merged to `main`, CI verifies everything and
  automatically builds and publishes release `vX.Y.Z` if that tag does not exist yet.

## Before each commit

```sh
tools/build.sh             # embeds the Lua and the docs, and builds build/bloodshell
tools/ci.sh                # checks, tests, builds, examples and documentation
tests/all.sh               # integration; one alone: bench/lib/session.sh 1 bash tests/shot/run.sh
```

- `prelude.blood` and `pages.blood` are generated: edit the `.lua` and the `.md`, and run `tools/embed.py`.
- A property, widget, function or service field has to be in `docs/api`, and its name in the first column of a table:
  `tools/docs.py` compares both sides and runs every example. What the editor completes comes from there too.
- When an example changes, `tools/gallery.py NAME` draws it again for `docs/gallery.md`.
- A new property goes in `set`, in `convert.blood`, and in the list `PROPERTIES` next to it. It has to give the same
  picture with `--gpu`, and repainting a part has to give the same as repainting everything: `scene_tests.blood`.
- To see a change: `build/bloodshell shot examples/widgets out.png`.
- An optimization stays only if it is measured and helps. So does what a feature costs to who does not use it: startup,
  memory at rest and CPU. The reasons, with their numbers, go in [docs/decisions.md](docs/decisions.md).
- Comments and docs are short, in plain English, and say why.
