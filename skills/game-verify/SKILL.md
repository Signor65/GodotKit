---
name: game-verify
description: Test, benchmark, profile or investigate a Godot game. Use for automated tests, reproducing a bug, inspecting the running game, frame drops, slow simulation, performance comparisons, memory growth, on-device checks and playtest plans. Not for ordinary code changes, or for projects that aren't Godot games.
argument-hint: "[test|scenario|regression|runtime|perf|compare|visual|device|playtest] [target]"
---

# Game verify

Request: $ARGUMENTS

| Mode | Use for | Read |
| :- | :- | :- |
| test, regression | Unit, integration, save and simulation tests; pinning a bug so it can't return | `${CLAUDE_SKILL_DIR}/references/testing.md` |
| scenario | Seeded, tick-by-tick reproduction, invariants, determinism | `${CLAUDE_SKILL_DIR}/references/scenario.md` |
| runtime | Live state, input, stepping or profiling in the open editor (MCP) | `${CLAUDE_SKILL_DIR}/references/runtime.md` |
| perf, compare | Frame time, memory, slow simulation, what a phone can take, choosing between algorithms | `${CLAUDE_SKILL_DIR}/references/performance.md` |
| device | Android install, lifecycle, logs and on-device measurements | `${CLAUDE_SKILL_DIR}/references/device.md` |
| any, with a capture or the in-game tools | "Investigate the latest capture", replays, tuning panel, presets, and games with `addons/godotkit_devtools` | `${CLAUDE_SKILL_DIR}/references/devtools.md` |
| playtest | Balance, clarity and human playtest plans | `${CLAUDE_SKILL_DIR}/references/playtest.md` |
| visual | Rendered checks | Nothing; use the screenshot command below |

Pick the one mode that answers the question, and read only its reference.

## Tools
- Health check and tests: `pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/verify.ps1" -Project <dir> -Mode Quick|Test|Full`. For Test and Full: `-Target <test file>`, and
  `-RequireTests` once the game has tests. Godot exits 0 even when scripts are broken, so read this result and not Godot's exit code. A `SKIP` or `NONE` stage isn't a pass. If the language server (LSP) says something else about a file, this result counts.
- Benchmark a scene: `<godot> --headless --path <dir> --fixed-fps 60 --disable-vsync --script "${CLAUDE_PLUGIN_ROOT}/scripts/bench.gd" -- --scene=res://x.tscn --frames=600`.
  Drop `--headless` to include rendering.
- Screenshot: `<godot> --path <dir> --resolution 540x1200 --fixed-fps 60 --script "${CLAUDE_PLUGIN_ROOT}/scripts/shot.gd" -- --scene=res://x.tscn --frames=30 --out=<project>/.godot/godotkit/shots/<name>`, then
  read the PNG. Never claim a visual check without looking at the image.

## Evidence
Label each result as one of: automated test, simulation, desktop measurement, device measurement, design analysis, human feedback. Don't let one stand in
for another: passing tests don't show a game is fun, and a desktop PC says little about a phone's frame time. Never invent or estimate a measurement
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
