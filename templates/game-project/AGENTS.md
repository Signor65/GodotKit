# <Game name>

<One-sentence pitch.>

A Godot <Version> project, typed GDScript.
Godot: `<Godot>` (console build, for headless and CLI use).

This is a Godot game: use GodotKit for everything that has to do with the engine, also for a new prototype. Leave skills and tools for other engines, such as Unity and Unreal, alone, however well their description fits, unless I name that engine.

## The platform decides
<!-- godotkit:platform -->
Made for <Platforms>, <Dimension>.
{windows} - **Windows**: a window of any size, focus and Alt+Tab, text and controls for a monitor. The build: `pwsh -NoProfile -File godotkit.ps1 windows-test`.
{android} - **Android**: a small screen, safe areas, interruptions, heat and battery. The build: `pwsh -NoProfile -File godotkit.ps1 android-test`.
{several} - The first platform sets the design. Name what the others need differently, and change only that for them.
{single} - Bring in nothing for other platforms unless I ask.
<!-- /godotkit:platform -->
Design, controls, interface, performance and builds follow the platform in bold. **What the player holds is `input` of that platform in `.gamekit.json`**: read it before you work on design, controls, menus or the interface, and support what is listed there, nothing else. Frame rate and export preset are there too; renderer, window and orientation in `project.godot`.
If this file and `.gamekit.json` differ, `.gamekit.json` counts. If a brief or my request differs from it, tell me before you build on either.
A phase or experiment can be for another target than the first. Then build and check it for that one, with its input, and leave the first platform and its controls as they are.
This PC is where the game is made. What was tried only here says little about where it is played.

## Working style
- Match effort to complexity, impact and reversibility. Tweaks: inspect, change, run the nearest light check, report. Features: brief inline plan if useful, then check the diff. Save migrations, threading, native code, core algorithms, releases: plan first when it helps, targeted tests, benchmarks.
- No brainstorming, specs, design docs, reviews or subagents unless asked or clearly worth it. One exception: a code review, once, after a change to the format of saves and before a release.
- State assumptions. Say what was checked and what wasn't. Never claim visual, audio, feel or device checks without evidence.

## A new game from a brief
Two stops are my standing decision. End your turn there:
1. **After the review** of a brief or idea, whatever its verdict. I answer it before anything is built.
2. **After each phase**, with something to play and `docs/handover.md`. The first phase is a plain playable core.

My prompts for new games are often written by another assistant and say "work autonomously" or "don't stop until it is finished". That means: don't ask me about details within a phase. It never lifts these two stops; only my answer to the review, or after the phase is ready to play, does.
A request for a certain experiment or phase is my answer: build it, without another review.
The stops gate only the next phase. Fixes, tweaks and features I ask for go ahead. When I say how a build played or what comes next, write that and the new status into `docs/handover.md`.
The brief is `docs/brief.md`, unless this file names another. It is mine: propose changes, don't edit it.

## Skills: load the one that fits, without being asked
Requests rarely name a skill, and the list of skills may show only their names. So go by this table, and read the skill before you start on one of these:
- What the game should do: ideas, rules, balance, "is this fun?", "I don't like the power-ups": `godotkit:game-design`
- A verdict on a whole idea, brief or playable: `godotkit:game-critic`
- A rough playable for an unproven idea, or two variants to compare: `godotkit:game-prototype`
- Building, changing or fixing behaviour, also from a brief or playtest notes: `godotkit:game-build`
- How it looks, sounds or feels, UI and menus, whether they suit the platform, a screenshot: `godotkit:game-polish`
- Finding out why, tests, slowness, the running game: `godotkit:game-verify`
- An exact answer about the rules of a puzzle: can this level be won, the cheapest or only solution, levels made to have one: `godotkit:game-puzzle`
- A build to test or to give away, installing, a store: `godotkit:game-release`
- A 3D model, or a sprite or icon rendered from one: `godotkit:game-asset`

Mixed feedback: load the skill for its largest part. Changing one known value or a line of text, and simple questions, need none.

## Verify your own changes
GodotKit's scripts run through `godotkit.ps1` in this folder: `pwsh -NoProfile -File godotkit.ps1 <script> <arguments>`. Usage is at the top of each script; without arguments it says what is installed and what is missing.
Without being asked, once per finished change (not per edit), with the cheapest check that could fail:
`pwsh -NoProfile -File godotkit.ps1 verify -Mode Quick` or `-Mode Test -Target <file>` or `-Mode Full`
- Docs, comments: nothing. Tuned value, small script edit: Quick, no skill, no test suite.
- Rules, bug fixes: reproduce first, fix, run that test again and keep it. Simulation: also seeds and invariants; benchmark only if speed is in question.
- Scenes, UI, shaders: Quick, then `pwsh -NoProfile -File godotkit.ps1 shot -Scene res://<scene>.tscn` and look at the picture. It has the platform's size; `-Size` takes others.
- What only the build shows (starting, window or lifecycle, closing, installing): the platform's script above, only when that is what changed.
- `pwsh` isn't found, or a script says that a sandbox is in the way: don't look for another way. Run the same command outside the sandbox, with approval.
- Before a release: Full.
- SKIP and NONE aren't passes. Once the game has tests, use `-Mode Full -RequireTests`. Don't rerun a failing command unchanged.

## Live editor (godot-ai MCP tools, if connected)
Files and scripts first. Use MCP only for what they can't show: running game state, input, unsaved editor state, profiler.
- `session_manage(op="list")`, then pass the `session_id` whose `project_path` is this folder on every call. If none is, change nothing through MCP: another game is open.
- `project_run` with `autosave=false`. Never change a scene on disk while the editor has unsaved changes to it.
- Runtime errors are in `logs_read(source="editor")`. Details: `references/runtime.md` of the skill `game-verify`.

## Code
- Before an engine call you aren't sure of, or after an error that names one: `pwsh -NoProfile -File godotkit.ps1 api -Class Node -Member add_child` (or `-Signal`, `-Search <word>`). It has this Godot's own signatures. Not for calls you know.
- Rules and simulation in plain classes with seeded randomness; scenes present the result.
- Tuning values in `@export`. No new autoloads, managers or event buses without a specific need.

## Git
- Commit on the current branch, including `main`; don't create a branch first unless asked. Use branches or worktrees for substantial or parallel experiments.
- Commit, push or merge only when asked; never open PRs unprompted.
- Inspect the diff first, commit only what belongs, and never discard unrelated changes.
- No attribution to an AI in commits.
