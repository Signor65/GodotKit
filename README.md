# GodotKit

Six Claude Code skills for making small Godot games alone, Android first, with scripts that let Claude check its own work.
No subagents, hooks or required workflow. Ordinary requests work without any skill; the skills add domain knowledge when you
want it. A connection to the open Godot editor ([Hi-Godot MCP](https://github.com/hi-godot/godot-ai)) is optional, per game.

## Add it to a game project

Copy the contents of `templates/game-project` into the project: `.claude/settings.json` (keeps your enterprise plugins out),
`CLAUDE.md` (working style and Git rules) and `gitignore.txt` (rename to `.gitignore`). Merge by hand if the project already
has any of these. Then, from the project folder:

```powershell
claude plugin marketplace add C:\Dev\GodotKit --scope project   # once per project
claude plugin install godotkit@godotkit --scope project
```

Start a new session. The plugin loads straight from `C:\Dev\GodotKit`, so an edit here reaches every game at its next
session, or after `/reload-plugins`. No copies to keep in step.

Set the package name and Android preset when you first export: ask for "a debug APK".

This writes to the project's settings and to two bookkeeping files under `~/.claude/plugins`. Your global settings
aren't changed, and other projects don't load it. To remove it, run
`claude plugin uninstall godotkit@godotkit --scope project` in the project.

To try it once without installing: `claude --plugin-dir C:\Dev\GodotKit`

**Later updates.** Skills and scripts: nothing to do. `CLAUDE.md` and `.claude/settings.json` are copies, so when the template
changes, merge the difference into existing games by hand, or ask Claude to.

## Connect the open editor (optional)

```powershell
pwsh -File C:\Dev\GodotKit\scripts\mcp-setup.ps1 -Project C:\Dev\MyGame           # safe to run again
pwsh -File C:\Dev\GodotKit\scripts\mcp-setup.ps1 -Project C:\Dev\MyGame -Status
```

Close Godot first and run it in a normal terminal, not inside Claude Code. It checks the release signature, copies the addon into the game, turns it on,
registers the `godot-ai` server for that folder only, and turns telemetry off. Then open the project in Godot and start a new Claude session. Needs `uv`.

- **What it lets Claude do:** read and change scenes in the open editor, run the game, press inputs, step frames, take pictures and profile. It also runs code with your user
  rights, so use it only on projects you trust. It listens on this PC only, with a new secret at each start.
- **What it costs:** Claude loads tool names only (47 names, about 1,400 characters) and fetches a tool's description when it needs it. All descriptions together are about 136,000 characters.
- **Don't press Configure** for Claude Code in the Godot AI dock. It deletes this registration in every scope and can write a new one elsewhere.
- **Several editors or worktrees:** all share one server on port 8642. A worktree uses the main folder's registration. Claude has to name the editor in each call, because
  unnamed calls go to the default editor without a warning. The skills tell it to.
- **Update:** when you want to, not automatically: the Update button in the dock, then `claude mcp remove --scope local godot-ai` and the script again, so that both parts have the same version.
  For a fresh install of another version: `-Version x.y.z`.
- **Turn off:** `claude mcp remove --scope local godot-ai`, disable the plugin in Project Settings > Plugins, delete `addons/godot_ai`.
- Commit `addons/godot_ai`: without it a fresh clone or worktree logs errors about a missing autoload.

Checked with godot-ai 4.6.2, Godot 4.8, uv 0.14 and Claude Code 2.1.356. The script needs PowerShell 7.

## What Claude checks by itself

The game's `CLAUDE.md` tells Claude to verify each finished change with the cheapest check that could fail: nothing for docs, a quick headless run for a tuned value, focused tests for rules, a rendered picture for visuals,
an emulator only for Android behaviour.

## Skills

The first word can be a mode; leave it out and Claude infers it. Each mode loads one reference, not the whole library.

| Skill | Modes | Starts by itself? |
| :- | :- | :- |
| `game-design` | ideate, concept, loop, mechanics, balance, progression, full, critique | No |
| `game-prototype` | plan, build, compare, evaluate | No |
| `game-build` | new, feature, debug, refactor | No |
| `game-polish` | art, ui, critique, feel, audio | No |
| `game-verify` | test, scenario, regression, runtime, perf, compare, visual, device, playtest | Yes, for testing, investigation and performance questions |
| `game-release` | doctor, debug, install, release, readiness | Yes, for Android builds and readiness |

The first four run only when you type them, so they cost no context otherwise. The last two start by themselves because
guessing goes wrong there: measuring correctly and exporting for Android both have traps.

```
/godotkit:game-design ideate one-handed puzzle games about granular material
/godotkit:game-design balance is the x5 combo cap too strong?
/godotkit:game-prototype plan is pouring sand satisfying by itself?
/godotkit:game-prototype compare chain scoring against flat scoring
/godotkit:game-build feature add a double jump
/godotkit:game-build debug grains occasionally duplicate
/godotkit:game-polish critique screenshot.png
/godotkit:game-polish feel the merge has no impact
/godotkit:game-verify perf the full board drops frames
/godotkit:game-verify scenario grains vanish on a full board
/godotkit:game-verify runtime why does pause ignore the second tap
/godotkit:game-verify playtest first five minutes
/godotkit:game-release doctor
/godotkit:game-release debug
```

## Scripts

They also work without Claude. Godot is found through `-Godot`, `$env:GODOT`, `C:\DevTools\Godot` or `PATH`.

| Script | Why it exists |
| :- | :- |
| `scripts/verify.ps1 -Project <dir> -Mode Quick\|Test\|Full` | Godot exits 0 even when scripts are broken. Quick imports, loads every script and scene, runs the game headless and fails on any error. Test runs GUT, gdUnit4 or plain test scripts, and catches tests that never ran. Full does both and compiles shaders. `-Json` for one JSON line. |
| `scripts/check.ps1 -Project <dir>` | The Quick part alone, as before. |
| `scripts/bench.gd` | Frame-time percentiles for a scene, with a warning when frame pacing would spoil the numbers. |
| `scripts/shot.gd` | PNGs of a scene at any resolution, so Claude can look before commenting on visuals. |
| `scripts/android-doctor.ps1 -Project <dir>` | Lists what is missing for an Android export. Read-only. |
| `scripts/android-test.ps1 -Project <dir> -Avd <name>` | Exports, installs, starts and checks a debug APK on an emulator without a window, or on a phone with `-Serial`. |
| `scripts/mcp-setup.ps1 -Project <dir>` | Sets up the editor connection above. |
| `templates/tests/harness.gd` | Test base for a game without a framework: copy to `test/`. |

Usage is in the comment at the top of each file. Logs and pictures go to `<game>/.godot/godotkit`, which Git and exports ignore.

## Move it to another machine

This folder is the whole toolkit. Copy or clone it, then follow "Add it to a game project" there. Needs Claude Code,
Windows with PowerShell 7 (`pwsh`), and Godot 4.8.

If the folders differ from this machine, change:
- `C:\Dev\GodotKit` in `templates/game-project/.claude/settings.json`, in the `.claude/settings.json` of games already set up, and in
  the commands above.
- The Godot path in both `CLAUDE.md` files. If Godot isn't in `C:\DevTools\Godot` or on `PATH`, also set the `GODOT` environment variable.

Run `mcp-setup.ps1` there for each game that uses the editor connection: the registration is per machine.

For Android, `scripts/android-doctor.ps1` lists what that machine still needs. SDKs, export templates, Godot's editor settings and
keystores aren't part of this folder.

## Working on GodotKit

```powershell
claude plugin validate C:\Dev\GodotKit
claude --plugin-dir C:\Dev\GodotKit
```

When Godot is upgraded, recheck: the SDK package list in `android-doctor.ps1`, the GUT version in
`skills/game-verify/references/testing.md`, the path and version in both `CLAUDE.md` files, and godot-ai (`$Version` in `mcp-setup.ps1`, the tool notes in `runtime.md`). Google Play facts in
`skills/game-release/references/play-store.md` are dated December 2026.
