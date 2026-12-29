# GodotKit

Lightweight toolkit for making Godot games alone, for Windows and Android, with Claude Code and Codex. Godot 4.8:
`C:\DevTools\Godot\Godot_v4.8-stable_win64_console.exe` (console build, for headless and CLI use).

## One kit
- Nothing exists twice, neither per platform nor per agent. A skill holds what is true everywhere; what differs by platform is in a reference of its own (`desktop.md` beside `mobile.md`, `windows.md` beside `android.md`), read only for a game that has that platform.
- What a game is made for is in its `.gamekit.json`. `scripts/profile.ps1` is the only reader: resolves, infers for older games, checks, and refuses operations for a platform that isn't a target. It counts over a game's `AGENTS.md`, which repeats only platforms and dimension. What `project.godot` or `export_presets.cfg` already say isn't repeated there. Raise `schemaVersion` only for a change that older scripts would misread, and `contract` with it.
- Skills name no agent and use nothing that only one has: paths are `references/…` and `<kit>/…`, scripts run as `<gk> <script>`, which is the game's `godotkit.ps1`, never a skill's own copy; no `${CLAUDE_…}`, `$ARGUMENTS`, slash commands or tool names. The lines "Paths" and "Platform first" are the same in every skill. `tests/agents.ps1` checks all of this.

## Layout
- The repo root is the plugin and its marketplace for both agents: `.claude-plugin/` for Claude Code, `.codex-plugin/` and `.agents/plugins/marketplace.json` for Codex. Both point at the same `skills/`, and have the same version. Games use the `release` branch, through the copy that the agent keeps. Edits here don't reach them.
- `templates/game-project/godotkit.ps1` is in every game and finds the newest released copy of either agent that fits, at each start. It alone decides that: `scripts/agents.ps1` asks it (`godotkit.ps1 where`). A copy fits if `contract` in its `scripts/kit.json` is at least the launcher's `$needs` and every file listed there is there; raise both numbers when new games need something older copies lack, and change the list with the files in `scripts`, `templates` and `addons`. So no file of a game names a folder of the kit, except in a game made from a development copy.
- An installed plugin holds only its own folder: `plugins/gdscript` (Claude Code only) finds the scripts through its `start.ps1`.
- `skills/<name>/SKILL.md` stays short; detail goes in `references/`, one file per mode. Scripts in `scripts/` are shared.
- `templates/game-project/` is the starter that `scripts/new-game.ps1` copies, neutral about the platform; `platforms/<name>/` has the export presets, `overlays/3d/` the 3D scene, and `scripts/game-files.ps1` puts in what depends on platform and dimension. `adopt.ps1` uses the same functions for existing games. In the template's `AGENTS.md` only what stands between the `godotkit:platform` marks depends on the platform, and `adopt.ps1 -Sync` renews it. Lines there that begin with `{windows}`, `{android}`, `{several}` or `{single}` go only into such games; its `CLAUDE.md` takes that file in and adds only what is Claude Code's own. Keep the template's settings in step with `.claude/settings.json`.
- `skills/game-puzzle/examples/` is a model to copy, not a solver for games: standard-library Python only, and nothing else in the kit may need it. After a change to its answers, compare
  `fixtures/golden.json` and `trace.json` by hand before replacing them. Suite: `tests/puzzle.ps1`.
- `scripts/godot-run.ps1` is the shared headless runner behind `check.ps1` and `verify.ps1`; `test-report.ps1` and `runners/` judge test runs. After changing a script, run it on one scratch project before any batch,
  then `tests/verify.ps1` or `tests/new-game.ps1`.
- `scripts/windows-test.ps1` and `android-test.ps1` try the exported game, `doctor.ps1` says what a game is, uses and lacks (it runs `android-doctor.ps1` for Android). A Windows game must never need or mention anything of Android. Suite: `tests/platform.ps1`.
- `scripts/toml.ps1` reads Codex's settings, for `mcp-setup.ps1` and `agents.ps1`: never search them by pattern, and never show what is in them. Files that belong to somebody are written by `scripts/safe-file.ps1`. A damaged file of one agent is a fact about that agent, and never stops a game from being made. What Codex really has comes from its own list (`Read-CodexSkills`), not from its prompt, which has the game's instructions with every skill's name in it. Suite: `tests/agents.ps1`.
- `scripts/api.ps1` (Godot) and `blender-api.ps1` share `api-cache.ps1`; only `api_extract.gd` and `blender/extract_api.py` know the engines. The Godot side must not mention Blender (`tests/asset.ps1` checks). Raise `$script:schema`
  when the data's form changes. Suite: `tests/api.ps1`.
- `scripts/intelligence.ps1` sets up code intelligence per folder, for Claude Code; `gdscript-lsp.ps1` is the bridge that `plugins/gdscript/` (an own, opt-in plugin) starts, `lsp-frames.ps1` what both share. It must never attach to, or stop, an editor it didn't start. Setup and Remove change only what their record says they made, and hold its lock meanwhile. Blender's types come from a provider (`$typeSources`); why `blender-python-stubs` is only used on request is in `docs/spec/handoff.md`. Suite: `tests/intelligence.ps1`.
  After changing PowerShell: `scripts/intelligence.ps1 -Mode Lint`.
- `addons/godotkit_devtools/` is the optional in-game addon that `scripts/devtools.ps1` copies into games; `play.ps1` and `capture.ps1` use it, `templates/devtools/adapter.gd` is the game's side. A new `.gd` there needs its `.uid`; raise the version in its
  `plugin.cfg` and `files.gd` when it changes. Suites: `tests/devtools.ps1`, `tests/devtools-android.ps1`.
- The godot-ai addon belongs in games (`scripts/mcp-setup.ps1`), never in this repo.
- After changing a skill: `tests/agents.ps1` and `claude plugin validate .`, then try it in scratch games, one for Windows and one for Android, made with `new-game.ps1 -Codex`: `claude --plugin-dir <this folder>` there, or `codex`. Whether it starts is decided by its description and, in Codex, which shows only names, by the table in the game's `AGENTS.md`. Try requests in a player's words that don't name it, and a one-value tweak, which should start none.

## Working style
- Match effort to complexity, impact and reversibility. Tweaks: inspect, change, run the
  nearest light check, report. Features: brief inline plan if useful, then check the diff.
  Architecture, save migrations, threading, native code, releases: plan first when it helps,
  acceptance criteria, targeted tests, benchmarks where relevant.
- No brainstorming, specs, design docs, reviews or subagents unless asked or clearly worth it. The review before a release (below) is the exception.
- Prefer the agents' native features. A new hook, agent, MCP server or script must solve a
  specific, repeated problem.
- No script changes the user's global settings of Claude Code or Codex.
- State assumptions, and don't change requirements silently.
- Say what was checked and what wasn't. Never claim visual, audio or device checks without evidence.

## Release
`main` is development; pushing it changes no game. When asked to release:
1. Raise `version` in `.claude-plugin/plugin.json` and `.codex-plugin/plugin.json`, always both, and in `plugins/gdscript/` if that changed: skills only update with a new version, scripts with every push to `release`.
2. Run the suites for what changed since `release`, and `claude plugin validate .`.
3. Review `origin/release...HEAD` for bugs, thoroughly (Claude Code: `/code-review high`), if it changes one of these, without being asked: what decides pass or fail (`verify`, `check`, `godot-run`, `test-report`, `runners/`, `android-test`, `windows-test`,
   `asset_check`, `capture` replays), a stored format (`.gamekit.json`, captures, presets, caches, the game's saves), what deletes, replaces or publishes files, or exports and signing. Fix confirmed findings, each with a regression case, before step 4.
4. `git tag v<version>`, then `git push origin main main:release v<version>`. Never force `release`. To take a release back, revert on `main` and release again.

## Git
- Commit on the current branch, including `main`; don't create a branch first unless asked. Use branches or worktrees for substantial or parallel experiments.
- Commit, push or merge only when asked; never open PRs unprompted.
- Inspect the diff first, commit only what belongs, and never discard unrelated changes.
- No attribution to an AI in commits.
