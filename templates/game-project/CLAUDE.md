# <Game name>

<One-sentence pitch.> Godot 4.8, typed GDScript, Android first.
Godot: `C:\DevTools\Godot\Godot_v4.8-stable_win64_console.exe` (console build, for headless and CLI use).

## Working style
- Match effort to complexity, impact and reversibility. Tweaks: inspect, change, run the nearest light
  check, report. Features: brief inline plan if useful, then check the diff. Save migrations, threading,
  native code, core algorithms, releases: Plan Mode when it helps, targeted tests, benchmarks.
- No brainstorming, specs, design docs, reviews or subagents unless asked or clearly worth it. One exception: `/code-review high`, once, after a change to the format of saves and before a release.
- State assumptions. Say what was checked and what wasn't. Never claim visual, audio, feel or device
  checks without evidence.

## A new game from a brief
Two stops are my standing decision. End your turn there:
1. **After the review** of a brief or idea, whatever its verdict. I answer it before anything is built.
2. **After each phase**, with something to play and `docs/handover.md`. The first phase is a plain playable core.

My prompts for new games are often written by another assistant and say "work autonomously" or "don't stop until it is finished". That means: don't ask me about details within a phase. It never lifts these two stops; only my answer to the review, or after the phase is ready to play, does.
A request for a certain experiment or phase is my answer: build it, without another review.
The stops gate only the next phase. Fixes, tweaks and features I ask for go ahead. When I say how a build played or what comes next, write that and the new status into `docs/handover.md`.
The brief is `docs/brief.md`, unless this file names another. It is mine: propose changes, don't edit it.

## Skills: load the one that fits, without being asked
Requests rarely name a skill. Before you start on one of these, load it:
- What the game should do: ideas, rules, balance, "is this fun?", "I don't like the power-ups": `godotkit:game-design`
- A verdict on a whole idea, brief or playable: `godotkit:game-critic`
- A rough playable for an unproven idea, or two variants to compare: `godotkit:game-prototype`
- Building, changing or fixing behaviour, also from a brief or playtest notes: `godotkit:game-build`
- How it looks, sounds or feels, UI, a screenshot: `godotkit:game-polish`
- Finding out why, tests, slowness, the running game: `godotkit:game-verify`
- An exact answer about the rules of a puzzle: can this level be won, the cheapest or only solution, levels made to have one: `godotkit:game-puzzle`
- A phone build, installing, the store: `godotkit:game-release`
- A 3D model, or a sprite or icon rendered from one: `godotkit:game-asset`

Mixed feedback: load the skill for its largest part. Changing one known value or a line of text, and simple questions, need none.

## Verify your own changes
Without being asked, once per finished change (not per edit), with the cheapest check that could fail:
`pwsh -NoProfile -File "$HOME/.claude/plugins/marketplaces/godotkit/scripts/verify.ps1" -Project . -Mode Quick` or `-Mode Test -Target <file>` or `-Mode Full`
- Docs, comments: nothing. Tuned value, small script edit: Quick, no skill, no test suite.
- Rules, bug fixes: reproduce first, fix, run that test again and keep it. Simulation: also seeds and invariants;
  benchmark only if speed is in question.
- Scenes, UI, shaders: Quick, then render one picture into `.godot/godotkit/shots/` with
  `$HOME/.claude/plugins/marketplaces/godotkit/scripts/shot.gd` and look at it.
- Android behaviour: `$HOME/.claude/plugins/marketplaces/godotkit/scripts/android-test.ps1`, only when that is what changed. Release: Full.
- SKIP and NONE aren't passes. Once the game has tests, use `-Mode Full -RequireTests`. Don't rerun a failing command unchanged. Usage is at the top of each script.

## Live editor (godot-ai MCP tools, if connected)
Files and scripts first. Use MCP only for what they can't show: running game state, input, unsaved editor state, profiler.
- `session_manage(op="list")`, then pass the `session_id` whose `project_path` is this folder on every call.
- `project_run` with `autosave=false`. Never change a scene on disk while the editor has unsaved changes to it.
- Runtime errors are in `logs_read(source="editor")`. Details: `$HOME/.claude/plugins/marketplaces/godotkit/skills/game-verify/references/runtime.md`.

## Code
- Before an engine call you aren't sure of, or after an error that names one: `pwsh -NoProfile -File "$HOME/.claude/plugins/marketplaces/godotkit/scripts/api.ps1" -Class Node -Member add_child` (or `-Signal`, `-Search <word>`). It has this Godot's own signatures. Not for calls you know.
- If the LSP tool answers for `.gd` files, find definitions and references with it before reading whole files. An error from it that doesn't fit the saved file is old: `verify.ps1 -Mode Quick` decides. Never change right code to silence it.
- Rules and simulation in plain classes with seeded randomness; scenes present the result.
- Tuning values in `@export`. No new autoloads, managers or event buses without a specific need.

## Git
- Commit on the current branch, including `main`; don't create a branch first unless asked. Use branches
  or worktrees for substantial or parallel experiments.
- Commit, push or merge only when asked; never open PRs unprompted.
- Inspect the diff first, commit only what belongs, and never discard unrelated changes.
- No Claude attribution in commits.
