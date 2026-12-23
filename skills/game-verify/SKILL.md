---
name: game-verify
description: Test, benchmark or profile a Godot game. Use for automated tests, frame drops, slow simulation, performance comparisons, memory growth, on-device checks and playtest plans. Not for ordinary code changes, or for projects that aren't Godot games.
argument-hint: "[test|perf|compare|visual|device|playtest] [target]"
---

# Game verify

Request: $ARGUMENTS

| Mode | Use for | Read |
| :- | :- | :- |
| test | Unit, integration, regression, save and simulation tests | `${CLAUDE_SKILL_DIR}/references/testing.md` |
| perf, compare | Frame time, memory, slow simulation, choosing between algorithms | `${CLAUDE_SKILL_DIR}/references/performance.md` |
| device | Android install, lifecycle, logs and on-device measurements | `${CLAUDE_SKILL_DIR}/references/device.md` |
| playtest | Balance, clarity and human playtest plans | `${CLAUDE_SKILL_DIR}/references/playtest.md` |
| visual | Rendered checks | Nothing; use the screenshot command below |

Pick the one mode that answers the question, and read only its reference.

## Tools
- Quick health check: `pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/check.ps1" -Project <dir>`. Godot exits 0 even when scripts are broken, so read
  this result and not Godot's exit code.
- Benchmark a scene: `<godot> --headless --path <dir> --fixed-fps 60 --disable-vsync --script "${CLAUDE_PLUGIN_ROOT}/scripts/bench.gd" -- --scene=res://x.tscn --frames=600`.
  Drop `--headless` to include rendering.
- Screenshot: `<godot> --path <dir> --resolution 540x1200 --fixed-fps 60 --script "${CLAUDE_PLUGIN_ROOT}/scripts/shot.gd" -- --scene=res://x.tscn --frames=30 --out=<abs prefix>`, then
  read the PNG. Never claim a visual check without looking at the image.

## Evidence
Label each result as one of: automated test, simulation, desktop measurement, device measurement, design analysis, human feedback. Don't let one stand in
for another: passing tests don't show a game is fun, and a desktop PC says little about a phone's frame time. Never invent or estimate a measurement
and present it as measured. If something couldn't be run, say so and give the command that would run it.

Asked to investigate, report the cause with evidence and propose the fix. Change the game only if asked to fix it.

## Done when
The question has an answer backed by output from this session, with the conditions stated (scene, seed, build, machine), and the gaps are listed.
