---
name: game-build
description: "Implement, change or fix a Godot game in typed GDScript, for Windows or Android: gameplay, physics and simulation, controls, menus' behaviour, settings, scoring, saves, project setup. Use when asked to build a game or a feature, implement a brief or design document, act on playtest feedback, change how something behaves, or fix a bug or crash. Not for changing one known value or a line of text, and not for questions."
argument-hint: "[new|feature|debug|refactor] [what to do]"
---

# Game build

Paths: `references/` is beside this file, and `<kit>` is the folder two levels above it, with `scripts/`, `templates/` and the other skills. `<godot>` is the console build that the game's `AGENTS.md` or `CLAUDE.md` names. `<gk> verify -Mode Quick` is `pwsh -NoProfile -File godotkit.ps1 verify -Mode Quick` in the game's folder: that picks the copy of GodotKit that the game works with. Only where there is no `godotkit.ps1`: `pwsh -NoProfile -File "<kit>/scripts/verify.ps1" -Project <dir> -Mode Quick`.

**Platform first.** What the game is made for is in its `.gamekit.json`: the platforms, which one comes first, and the `input` of each. It counts over what `AGENTS.md` says, and the player has only the inputs listed there. No such file: `AGENTS.md`, else `<gk> doctor`. Still unclear: ask, never assume. Read only that platform's reference. With several platforms the first sets the design, and the others get only what they need; work that the user wants for one of the others is built and checked for that one, and changes nothing about the first.

Default stack: Godot 4.8, typed GDScript. Renderer, window and orientation are those of `project.godot`. The project's own conventions win over everything here.

Read a reference only when the task touches it:

| Task | Read |
| :- | :- |
| New project | `references/new-project.md` |
| A new game from a brief or design document, or its next phase | `references/phases.md`, first |
| Scene structure, state ownership, signals, resources, GDScript or 4.8 pitfalls, an engine call to look up, using the language server | `references/godot.md` |
| Grids, falling material, timestep, determinism, threads, native code | `references/simulation.md` |
| Made for Windows: mouse, keyboard, controller, focus, window, display modes, settings, Alt+Tab, closing | `references/desktop.md` |
| Made for Android: touch, screen sizes, safe area, app lifecycle, back button, haptics | `references/mobile.md` |
| Saving and loading | `references/saves.md` |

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
code to build, or the running game. Read `<kit>/skills/game-verify/references/runtime.md` first. Never change one scene through both at the same time, and never overwrite unsaved changes in an open editor.

## Debug
Reproduce before fixing: a seed, a scene or a short headless script. If it only happens in play, use the live game (`runtime.md` of `game-verify`) to find the state that causes it. State the invariant that breaks (for example,
"the grain count never changes during a step") and check it every step to find the first bad frame. Fix the cause,
show the reproduction now passing, and keep it as a regression test if the project has tests. If it can't be
reproduced, say so and add a check that will catch it next time, not a speculative fix.

## Verify
`<gk> verify -Mode Quick|Test|Full [-Target test_x, not with Quick] [-Scene res://x.tscn]`

Do it without being asked, once the change is coherent and not after each edit. `Quick` imports if needed, loads everything and runs the game headless. `Test` runs the tests for what changed. `Full` is for wide changes.
Changed something visible: `<gk> shot -Scene res://x.tscn` draws it in the platform's size; look at the picture. Changed a shader: headless doesn't compile it, so render it. Godot exits 0 even when scripts are broken, so use this result and not Godot's exit code.

## Avoid
Factories, dependency injection, global event buses, manager classes, deep inheritance, generic component
frameworks and new autoloads, unless this game has a specific problem that needs one. No reviewers, branches,
commits or pull requests unless asked.

## Done when
The acceptance criteria are met, verification passes, and anything unverified is named.
