---
name: game-verify
description: Test, benchmark, profile or investigate a Godot game. Use for automated tests, reproducing a bug, inspecting the running game, frame drops, slow simulation, performance comparisons, memory growth, checks of the Windows or Android build and playtest plans. Not for ordinary code changes, or for projects that aren't Godot games.
argument-hint: "[test|scenario|regression|runtime|perf|compare|visual|build|device|playtest] [target]"
---

# Game verify

Paths: `references/` is beside this file, and `<kit>` is the folder two levels above it, with `scripts/`, `templates/` and the other skills. `<godot>` is the console build that the game's `AGENTS.md` or `CLAUDE.md` names. `<gk> verify -Mode Quick` is `pwsh -NoProfile -File godotkit.ps1 verify -Mode Quick` in the game's folder: that picks the copy of GodotKit that the game works with. Only where there is no `godotkit.ps1`: `pwsh -NoProfile -File "<kit>/scripts/verify.ps1" -Project <dir> -Mode Quick`.

**Platform first.** What the game is made for is in its `.gamekit.json`: the platforms, which one comes first, and the `input` of each. It counts over what `AGENTS.md` says, and the player has only the inputs listed there. No such file: `AGENTS.md`, else `<gk> doctor`. Still unclear: ask, never assume. Read only that platform's reference. With several platforms the first sets the design, and the others get only what they need; work that the user wants for one of the others is built and checked for that one, and changes nothing about the first.

| Mode | Use for | Read |
| :- | :- | :- |
| test, regression | Unit, integration, save and simulation tests; pinning a bug so it can't return | `references/testing.md` |
| scenario | Seeded, tick-by-tick reproduction, invariants, determinism | `references/scenario.md` |
| runtime | Live state, input, stepping or profiling in the open editor (MCP) | `references/runtime.md` |
| perf, compare | Frame time, memory, slow simulation, what the target hardware can take, choosing between algorithms | `references/performance.md` |
| build, device | The exported game where it will run. Windows: window, focus, closing. Android: install, lifecycle, logs, measurements | `references/windows.md` or `references/device.md` |
| any, with a capture or the in-game tools | "Investigate the latest capture", replays, tuning panel, presets, and games with `addons/godotkit_devtools` | `references/devtools.md` |
| playtest | Balance, clarity and human playtest plans | `references/playtest.md` |
| visual | Rendered checks | Nothing; use the screenshot command below |

Pick the one mode that answers the question, and read only its reference.

## Tools
- Health check and tests: `<gk> verify -Mode Quick|Test|Full`. For Test and Full: `-Target <test file>`, and
  `-RequireTests` once the game has tests. Godot exits 0 even when scripts are broken, so read this result and not Godot's exit code. A `SKIP` or `NONE` stage isn't a pass. If the language server (LSP) says something else about a file, this result counts.
- Benchmark a scene: `<godot> --headless --path <dir> --fixed-fps 60 --disable-vsync --script "<kit>/scripts/bench.gd" -- --scene=res://x.tscn --frames=600`.
  Drop `--headless` to include rendering.
- Screenshot: `<gk> shot -Scene res://x.tscn` in the platform's size, or `-Size 1920x1080`, then
  read the PNG. Never claim a visual check without looking at the image.
- The build: `windows-test.ps1` or `android-test.ps1`, by the game's platforms. Both refuse a platform that isn't a target of the game. "Verify this game" means `verify.ps1`; the build only if what changed shows only there.

## Evidence
Label each result as one of: automated test, simulation, desktop measurement, device measurement, design analysis, human feedback. Don't let one stand in
for another: passing tests don't show a game is fun, and the developer's PC says little about a phone's frame time or a weaker PC's. An Android game that ran here, in the editor or a window, is checked "on this PC"; only `android-test` or a device says anything about Android, and an emulator nothing about speed or feel. Never invent or estimate a measurement
and present it as measured. If something couldn't be run, say so and give the command that would run it.

Asked to investigate, report the cause with evidence and propose the fix. Change the game only if asked to fix it.

## Investigate
1. Name the scene, nodes and rule involved from the code.
2. Reproduce with the cheapest thing that can show it: a plain test, then a scenario, then a screenshot, then the live game. Live is for what only shows with real input, rendering or scene state.
3. Capture the few values or the one image that show it, find the cause, and rule out one alternative.
4. If a fix was asked for: fix, repeat the same reproduction, keep it as a test, run the tests around it.

Don't repeat a failing command unchanged. After two attempts that taught nothing, report what is known and what blocks you.

## Done when
The question has an answer backed by output from this session, with the conditions stated (scene, seed, build, machine), and the gaps are listed.
