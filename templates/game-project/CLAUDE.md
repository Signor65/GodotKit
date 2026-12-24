# <Game name>

<One-sentence pitch.> Godot 4.8, typed GDScript, Android first.
Godot: `C:\DevTools\Godot\Godot_v4.8-stable_win64_console.exe` (console build, for headless and CLI use).

## Working style
- Match effort to complexity, impact and reversibility. Tweaks: inspect, change, run the nearest light
  check, report. Features: brief inline plan if useful, then check the diff. Save migrations, threading,
  native code, core algorithms, releases: Plan Mode when it helps, targeted tests, benchmarks.
- No brainstorming, specs, design docs, reviews or subagents unless asked or clearly worth it.
- State assumptions. Say what was checked and what wasn't. Never claim visual, audio, feel or device
  checks without evidence.

## Verify your own changes
Without being asked, once per finished change (not per edit), with the cheapest check that could fail:
`pwsh -NoProfile -File "C:\Dev\GodotKit\scripts\verify.ps1" -Project . -Mode Quick` or `-Mode Test -Target <file>` or `-Mode Full`
- Docs, comments: nothing. Tuned value, small script edit: Quick, no skill, no test suite.
- Rules, bug fixes: reproduce first, fix, run that test again and keep it. Simulation: also seeds and invariants;
  benchmark only if speed is in question.
- Scenes, UI, shaders: Quick, then render one picture into `.godot/godotkit/shots/` with
  `C:\Dev\GodotKit\scripts\shot.gd` and look at it.
- Android behaviour: `C:\Dev\GodotKit\scripts\android-test.ps1`, only when that is what changed. Release: Full.
- SKIP and NONE aren't passes. Once the game has tests, use `-Mode Full -RequireTests`. Don't rerun a failing command unchanged. Usage is at the top of each script.

## Live editor (godot-ai MCP tools, if connected)
Files and scripts first. Use MCP only for what they can't show: running game state, input, unsaved editor state, profiler.
- `session_manage(op="list")`, then pass the `session_id` whose `project_path` is this folder on every call.
- `project_run` with `autosave=false`. Never change a scene on disk while the editor has unsaved changes to it.
- Runtime errors are in `logs_read(source="editor")`. Details: `C:\Dev\GodotKit\skills\game-verify\references\runtime.md`.

## Code
- Before an engine call you aren't sure of, or after an error that names one: `pwsh -NoProfile -File "C:\Dev\GodotKit\scripts\api.ps1" -Class Node -Member add_child` (or `-Signal`, `-Search <word>`). It has this Godot's own signatures. Not for calls you know.
- If the LSP tool answers for `.gd` files, find definitions and references with it before reading whole files. An error from it that doesn't fit the saved file is old: `verify.ps1 -Mode Quick` decides. Never change right code to silence it.
- Rules and simulation in plain classes with seeded randomness; scenes present the result.
- Tuning values in `@export`. No new autoloads, managers or event buses without a specific need.

## Git
- Commit on the current branch, including `main`; don't create a branch first unless asked. Use branches
  or worktrees for substantial or parallel experiments.
- Commit, push or merge only when asked; never open PRs or request reviews unprompted.
- Inspect the diff first, commit only what belongs, and never discard unrelated changes.
- No Claude attribution in commits.
