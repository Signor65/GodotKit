# GodotKit

Lightweight Claude Code toolkit for solo Godot game development. Godot 4.8:
`C:\DevTools\Godot\Godot_v4.8-stable_win64_console.exe` (console build, for headless and CLI use).

## Layout
- The repo root is both the plugin and its marketplace (`.claude-plugin/`). Games use the `release` branch, through Claude Code's clone in `~/.claude/plugins/marketplaces/godotkit`: skills from an installed copy, scripts from the clone. Edits here don't reach them.
- An installed plugin holds only its own folder: `plugins/gdscript` finds the scripts through its `start.ps1`.
- `skills/<name>/SKILL.md` stays short; detail goes in `references/`, one file per mode. Scripts in `scripts/` are shared.
- `templates/game-project/` is the shared starter that `scripts/new-game.ps1` copies; `2d-landscape` and `3d-mobile` differ only by its settings table and `templates/overlays/`. Keep its settings in step with `.claude/settings.json`.
- `skills/game-puzzle/examples/` is a model to copy, not a solver for games: standard-library Python only, and nothing else in the kit may need it. After a change to its answers, compare
  `fixtures/golden.json` and `trace.json` by hand before replacing them. Suite: `tests/puzzle.ps1`.
- `scripts/godot-run.ps1` is the shared headless runner behind `check.ps1` and `verify.ps1`; `test-report.ps1` and `runners/` judge test runs. After changing a script, run it on one scratch project before any batch,
  then `tests/verify.ps1` or `tests/new-game.ps1`.
- `scripts/api.ps1` (Godot) and `blender-api.ps1` share `api-cache.ps1`; only `api_extract.gd` and `blender/extract_api.py` know the engines. The Godot side must not mention Blender (`tests/asset.ps1` checks). Raise `$script:schema`
  when the data's form changes. Suite: `tests/api.ps1`.
- `scripts/intelligence.ps1` sets up code intelligence per folder; `gdscript-lsp.ps1` is the bridge that `plugins/gdscript/` (an own, opt-in plugin) starts, `lsp-frames.ps1` what both share. It must never attach to, or stop, an editor it didn't start. Setup and Remove change only what their record says they made, and hold its lock meanwhile. Blender's types come from a provider (`$typeSources`); why `blender-python-stubs` is only used on request is in `docs/spec/handoff.md`. Suite: `tests/intelligence.ps1`.
  After changing PowerShell: `scripts/intelligence.ps1 -Mode Lint`.
- `addons/godotkit_devtools/` is the optional in-game addon that `scripts/devtools.ps1` copies into games; `play.ps1` and `capture.ps1` use it, `templates/devtools/adapter.gd` is the game's side. A new `.gd` there needs its `.uid`; raise the version in its
  `plugin.cfg` and `files.gd` when it changes. Suites: `tests/devtools.ps1`, `tests/devtools-android.ps1`.
- The godot-ai addon belongs in games (`scripts/mcp-setup.ps1`), never in this repo.
- After changing a skill: `claude plugin validate .`, then try it with `claude --plugin-dir .` in a scratch project. Its description decides whether it starts: try requests in a player's words that don't name it, and a one-value tweak, which should start none.

## Working style
- Match effort to complexity, impact and reversibility. Tweaks: inspect, change, run the
  nearest light check, report. Features: brief inline plan if useful, then check the diff.
  Architecture, save migrations, threading, native code, releases: Plan Mode when it helps,
  acceptance criteria, targeted tests, benchmarks where relevant.
- No brainstorming, specs, design docs, reviews or subagents unless asked or clearly worth it. The review before a release (below) is the exception.
- Prefer native Claude Code features. A new hook, agent, MCP server or script must solve a
  specific, repeated problem.
- State assumptions, and don't change requirements silently.
- Say what was checked and what wasn't. Never claim visual, audio or device checks without evidence.

## Release
`main` is development; pushing it changes no game. When asked to release:
1. Raise `version` in `.claude-plugin/plugin.json`, and in `plugins/gdscript/` if that changed: skills only update with a new version, scripts with every push to `release`.
2. Run the suites for what changed since `release`, and `claude plugin validate .`.
3. Run `/code-review high` on `origin/release...HEAD` if it changes one of these, without being asked: what decides pass or fail (`verify`, `check`, `godot-run`, `test-report`, `runners/`, `android-test`,
   `asset_check`, `capture` replays), a stored format (captures, presets, caches, the game's saves), what deletes, replaces or publishes files, or exports and signing. Fix confirmed findings, each with a regression case, before step 4.
4. `git tag v<version>`, then `git push origin main main:release v<version>`. Never force `release`. To take a release back, revert on `main` and release again.

## Git
- Commit on the current branch, including `main`; don't create a branch first unless asked. Use branches or worktrees for substantial or parallel experiments.
- Commit, push or merge only when asked; never open PRs unprompted.
- Inspect the diff first, commit only what belongs, and never discard unrelated changes.
- No Claude attribution in commits.
