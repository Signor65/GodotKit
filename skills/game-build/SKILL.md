---
name: game-build
description: "Implement, change or fix a Godot game in typed GDScript: gameplay, physics and simulation, controls, scoring, saves, project setup. Use when asked to build a game or a feature, implement a brief or design document, act on playtest feedback, change how something behaves, or fix a bug or crash. Not for changing one known value or a line of text, and not for questions."
argument-hint: "[new|feature|debug|refactor] [what to do]"
---

# Game build

Request: $ARGUMENTS

Default stack: Godot 4.8, typed GDScript, Android first, Windows for development, Mobile or Compatibility renderer.
The project's own conventions win over everything here.

Read a reference only when the task touches it:

| Task | Read |
| :- | :- |
| New project | `${CLAUDE_SKILL_DIR}/references/new-project.md` |
| A new game or a large part of one from a brief or design document, or a project with `docs/brief.md` and `docs/handover.md` | `${CLAUDE_SKILL_DIR}/references/phases.md`, first |
| Scene structure, state ownership, signals, resources, GDScript or 4.8 pitfalls, an engine call to look up, using the language server | `${CLAUDE_SKILL_DIR}/references/godot.md` |
| Grids, falling material, timestep, determinism, threads, native code | `${CLAUDE_SKILL_DIR}/references/simulation.md` |
| Touch input, screen sizes, app lifecycle, back button, saves | `${CLAUDE_SKILL_DIR}/references/mobile.md` |

## Work in proportion
Tweak: find the value, change it, run the check, report. Skip the rest of this list.

A new game from a document: one phase, then **stop for the user to play it** (`phases.md`), also when the document or prompt says to go on to the end. Their first look decides whether the rest is worth building.

Feature or fix:
1. Read the code that owns the behaviour and any design note about it.
2. State the acceptance criteria in a line or two. Ask only if a wrong guess would waste real work.
3. Make the smallest coherent change. Expose tuning values with `@export` where someone will want to adjust them, and if the game
   has `devtools/adapter.gd`, add them there too.
4. Add a test when there is logic that can silently break (rules, scoring, saves, simulation) and the project has
   tests. Cosmetic changes don't need one.
5. Verify (below), then look at the diff.
6. Report what changed, what was checked, and what still needs a person or a device.

For save migrations, threading, native code or replacing a core algorithm: write a test that pins the current
behaviour first, and benchmark if speed is the reason.

## Files, scripts or the live editor
Edit code, resources and simple scenes as files. Use the editor (godot-ai MCP) when the work needs what only it has: unsaved or inherited scene state, computed layout and transforms, resources that need engine
code to build, or the running game. Read `${CLAUDE_PLUGIN_ROOT}/skills/game-verify/references/runtime.md` first. Never change one scene through both at the same time, and never overwrite unsaved changes in an open editor.

## Debug
Reproduce before fixing: a seed, a scene or a short headless script. If it only happens in play, use the live game (`runtime.md`) to find the state that causes it. State the invariant that breaks (for example,
"the grain count never changes during a step") and check it every step to find the first bad frame. Fix the cause,
show the reproduction now passing, and keep it as a regression test if the project has tests. If it can't be
reproduced, say so and add a check that will catch it next time, not a speculative fix.

## Verify
`pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/verify.ps1" -Project <dir> -Mode Quick|Test|Full [-Target test_x, not with Quick] [-Scene res://x.tscn]`

Do it without being asked, once the change is coherent and not after each edit. `Quick` imports if needed, loads everything and runs the game headless. `Test` runs the tests for what changed. `Full` is for wide changes.
Changed something visible: render it once with `scripts/shot.gd` and look. Changed a shader: headless doesn't compile it, so render it. Godot exits 0 even when scripts are broken, so use this result and not Godot's exit code.

## Avoid
Factories, dependency injection, global event buses, manager classes, deep inheritance, generic component
frameworks and new autoloads, unless this game has a specific problem that needs one. No reviewers, branches,
commits or pull requests unless asked.

## Done when
The acceptance criteria are met, verification passes, and anything unverified is named.
