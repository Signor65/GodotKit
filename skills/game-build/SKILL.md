---
name: game-build
description: Implement or debug Godot gameplay, systems and project setup in typed GDScript.
argument-hint: "[new|feature|debug|refactor] [what to do]"
disable-model-invocation: true
---

# Game build

Request: $ARGUMENTS

Default stack: Godot 4.8, typed GDScript, Android first, Windows for development, Mobile or Compatibility renderer.
The project's own conventions win over everything here.

Read a reference only when the task touches it:

| Task | Read |
| :- | :- |
| New project | `${CLAUDE_SKILL_DIR}/references/new-project.md` |
| Scene structure, state ownership, signals, resources, GDScript or 4.8 pitfalls | `${CLAUDE_SKILL_DIR}/references/godot.md` |
| Grids, falling material, timestep, determinism, threads, native code | `${CLAUDE_SKILL_DIR}/references/simulation.md` |
| Touch input, screen sizes, app lifecycle, back button, saves | `${CLAUDE_SKILL_DIR}/references/mobile.md` |

## Work in proportion
Tweak: find the value, change it, run the check, report. Skip the rest of this list.

Feature or fix:
1. Read the code that owns the behaviour and any design note about it.
2. State the acceptance criteria in a line or two. Ask only if a wrong guess would waste real work.
3. Make the smallest coherent change. Expose tuning values with `@export` where someone will want to adjust them.
4. Add a test when there is logic that can silently break (rules, scoring, saves, simulation) and the project has
   tests. Cosmetic changes don't need one.
5. Run the check, then look at the diff.
6. Report what changed, what was checked, and what still needs a person or a device.

For save migrations, threading, native code or replacing a core algorithm: write a test that pins the current
behaviour first, and benchmark if speed is the reason.

## Debug
Reproduce before fixing: a seed, a scene or a short headless script. State the invariant that breaks (for example,
"the grain count never changes during a step") and check it every step to find the first bad frame. Fix the cause,
show the reproduction now passing, and keep it as a regression test if the project has tests. If it can't be
reproduced, say so and add a check that will catch it next time, not a speculative fix.

## Check
`pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/check.ps1" -Project <dir> [-Scene res://x.tscn] [-Frames 600]`

It imports, loads every script and scene, and runs the game headless. Godot exits 0 even when scripts are broken,
so use this and not Godot's exit code. It can't see visuals, sound or feel.

## Avoid
Factories, dependency injection, global event buses, manager classes, deep inheritance, generic component
frameworks and new autoloads, unless this game has a specific problem that needs one. No reviewers, branches,
commits or pull requests unless asked.

## Done when
The acceptance criteria are met, the check passes, and anything unverified is named.
