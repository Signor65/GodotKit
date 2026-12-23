# <Game name>

<One-sentence pitch.> Godot 4.8, typed GDScript, Android first.
Godot: `C:\DevTools\Godot\Godot_v4.8-stable_win64_console.exe` (console build, for headless and CLI use).

## Working style
- Match effort to complexity, impact and reversibility. Tweaks: inspect, change, run the nearest light
  check, report. Features: brief inline plan if useful, then check the diff. Save migrations, threading,
  native code, core algorithms, releases: Plan Mode when it helps, targeted tests, benchmarks.
- No brainstorming, specs, design docs, reviews or subagents unless asked or clearly worth it.
- Godot exits 0 even when scripts are broken. Read its output for `ERROR`; don't trust the exit code.
- State assumptions. Say what was checked and what wasn't. Never claim visual, audio, feel or device
  checks without evidence.

## Code
- Rules and simulation in plain classes with seeded randomness; scenes present the result.
- Tuning values in `@export`. No new autoloads, managers or event buses without a specific need.

## Git
- Commit on the current branch, including `main`; don't create a branch first unless asked. Use branches
  or worktrees for substantial or parallel experiments.
- Commit, push or merge only when asked; never open PRs or request reviews unprompted.
- Inspect the diff first, commit only what belongs, and never discard unrelated changes.
- No Claude attribution in commits.
