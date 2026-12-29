# GodotKit

Nine skills for Claude Code and Codex for making small Godot games alone, for Windows, Android or both, with scripts that let the agent check its own work.
Each game says what it is made for, and design, controls, interface, checks and builds follow from that. No hooks and no required workflow, with one exception: [a new game from a brief](#a-new-game-from-a-brief) stops after each phase for you to play.
Ask in plain words: the skills start by themselves when a request fits. A connection to the open Godot editor ([Hi-Godot MCP](https://github.com/hi-godot/godot-ai)) is optional, per game, and so are [tools inside the running game](#in-game-tools-optional), [code intelligence](#code-intelligence-optional) and [Blender](#blender-assets-optional).

## Set up this PC (once)

| Needed | For | Check or get it |
| :- | :- | :- |
| Git, PowerShell 7.5 or newer | everything | `git --version`, `pwsh --version` |
| Claude Code, or Codex, or both | everything | Neither needs the other |
| Godot 4.8, console build | everything | In `C:\DevTools\Godot`, on `PATH`, or named by the `GODOT` environment variable |
| Godot's export templates | builds | With a project open: Editor > Manage Export Templates |
| Android SDK, from Android Studio | Android games only | SDK Manager: Platform 36, Build-Tools 36.1.0, Platform-Tools, Command-line Tools. Device Manager: one x86_64 emulator |
| Godot's Android settings | Android games only | With a project open, Advanced Settings on: Editor Settings > Export > Android: Android SDK Path, and Java SDK Path (JDK 17 or later; an AAB for the store needs 17) |
| `uv` | the editor connection only | `winget install astral-sh.uv` |

## Install

**Claude Code**

```powershell
claude plugin marketplace add "Signor65/GodotKit#release"
$kit = "$HOME\.claude\plugins\marketplaces\godotkit"       # where the scripts are
```

Turn on its updates with `"autoUpdate": true` beside `"source"` of `godotkit` under `extraKnownMarketplaces` in `~/.claude/settings.json`; the settings of new games have it already.

**Codex**

```powershell
codex plugin marketplace add Signor65/GodotKit --ref release
codex plugin add godotkit@godotkit
$kit = (Get-Item "$HOME\.codex\plugins\cache\godotkit\godotkit\*" | Sort-Object LastWriteTime)[-1].FullName
```

- `plugin add` turns the skills on in **every** folder. To have them only in games, open `~/.codex/config.toml` and set `enabled = false` below `[plugins."godotkit@godotkit"]`. Each game turns them on itself, in its `.codex/config.toml`. GodotKit never edits your global settings; `doctor` reminds you.
- Codex reads a game's `.codex/config.toml` only in a folder that you trust. It asks when you open one.
- `codex` isn't found? The Windows app doesn't put it on `PATH`: `Set-Alias codex "$((Get-AppxPackage OpenAI.Codex).InstallLocation)\app\resources\codex.exe"`.
- The route needs a release of GodotKit that has `.codex-plugin`. From a development copy: `-Codex`, in [Working on GodotKit](#working-on-godotkit).

The skills are only on in games, so they don't show up in other work.

## Start a new game

In PowerShell, with `$kit` from above. The folder must not exist yet, or be empty:

```powershell
pwsh -File $kit\scripts\new-game.ps1 -Project C:\Dev\MyPCGame -Platform Windows -Dimension 3D -Git -Plugin
pwsh -File $kit\scripts\new-game.ps1 -Project C:\Dev\MyPhoneGame -Platform Android -Dimension 2D -Orientation Portrait -PackageId com.yourname.mygame -Git -Plugin
pwsh -File $kit\scripts\new-game.ps1 -Project C:\Dev\MyBoth -Platform Windows -Targets Windows,Android -Dimension 2D -PackageId com.yourname.both -Git -Plugin
```

| | `-Platform Windows` | `-Platform Android` |
| :- | :- | :- |
| Screen | 1920x1080, in a window of 1280x720 that can have any size | 720x1280 portrait or 1280x720 landscape (`-Orientation`) |
| Renderer | 3D: Forward+. 2D: Compatibility | Mobile |
| Instructions, skills | Mouse, keyboard, controller, focus, window, settings | Touch, thumb reach, safe areas, lifecycle, heat |
| Build and check | `windows-test` | `android-test` |
| Needs | Nothing of Android, and no package name | `-PackageId`: one per game, final once published |

2D starts with an empty scene (F5 shows a plain grey screen), 3D with a camera, a light and an orange block on a floor. The platform is never guessed: without it, nothing is created. The old commands still work: `-Template 2d-portrait`, `2d-landscape` or `3d-mobile`, or only `-PackageId`, all for Android.

Without the extras it works offline and writes only the new folder. The extras:
- `-Git`: `git init`.
- `-Plugin`: adds the skills to this game for **Claude Code** (`claude plugin install godotkit@godotkit --scope project`).
- `-Codex`: checks that **Codex** has them there, and says what is missing. Only a development copy needs it to add something.
- `-DevTools`: a [tuning panel, scenarios and captures](#in-game-tools-optional) inside the running game.
- `-Intelligence`: [definitions, references and errors](#code-intelligence-optional) from Godot's own language server, for Claude Code.
- `-Editor`: lets Claude Code [use the open editor](#connect-the-open-editor-optional). Close Godot first, and use a normal terminal, **not Claude Code**.

If an extra fails, the game is still complete, and the command to repeat only that part is shown.

Then:
1. Write the one-sentence pitch at the top of `AGENTS.md`.
2. In Godot's Project Manager: Import, and choose the folder.
3. Open the folder in Claude Code (`claude`; `/godotkit:` lists the nine skills) or in Codex (trust the folder; `/skills` lists them, `$` picks one), or in both. There you see the nine skills; what they are for is in [Skills](#skills).
4. Try the build: `pwsh -File godotkit.ps1 windows-test`, or `pwsh -File godotkit.ps1 android-test -Avd <emulator>`. `emulator -list-avds` in the SDK's `emulator` folder shows the names.
5. First commit, including `*.uid`, `*.import` and, if you used it, `addons/godot_ai`. For GitHub: `gh repo create <name> --private --source . --push`.

## What a game has from GodotKit

| File | What it is for |
| :- | :- |
| `.gamekit.json` | The platforms. The one place that says so |
| `godotkit.ps1` | Runs any script of the kit on this game: `pwsh -File godotkit.ps1 verify -Mode Quick`. Finds a GodotKit that Claude Code or Codex has on this PC ([which one](#which-copy-a-game-uses)), so the game names no folder. Without arguments: `doctor` |
| `AGENTS.md` | The instructions, for both agents: what the game is made for, which skill for what, how to verify, when to stop |
| `CLAUDE.md` | Takes in `AGENTS.md`, and adds the few things that only Claude Code has. Change a rule in `AGENTS.md`, and both have it |
| `.claude/settings.json`, `.codex/config.toml` | Turn the skills on, in this game only |

**The profile**, `.gamekit.json`:

```json
{
  "schemaVersion": 1,
  "engine": "godot",
  "dimension": "3d",
  "primaryPlatform": "windows",
  "targets": {
    "windows": { "input": ["keyboard-mouse", "gamepad"], "targetFps": 60, "exportPreset": "Windows" },
    "android": { "input": ["touch"], "targetFps": 60, "exportPreset": "Android" }
  }
}
```

- **It counts over everything else.** `AGENTS.md` names platforms and dimension, but no input, frame rate or preset: for those it sends the agent here.
- **`primaryPlatform`** decides design, controls, interface and what "a build" means. The other targets get only what they need. This PC is where the game is made; it isn't a target unless it is listed.
- **`input`**: `keyboard-mouse`, `gamepad`, `touch`. The agent supports what is listed and nothing else, so `["gamepad"]` alone means no hover and no shortcuts. **`targetFps`**, a whole number from 10 to 999, is what measurements hold the game to. **`exportPreset`** is a name from `export_presets.cfg`. All three can be left out: Windows then has mouse, keyboard and controller, Android touch, both 60 fps.
- A phase or experiment can be for one of the other targets, such as Android only in a game for Windows first. Say so in the request or the brief; the profile stays as it is.
- Renderer, window, orientation and Godot's version stay in `project.godot`, the package name in `export_presets.cfg`. A setting has one place.
- **To add a platform**: add it to `targets`, copy its preset from `$kit\templates\platforms\<name>` into `export_presets.cfg` under the next free number, and set a package name for Android. Then `pwsh -File godotkit.ps1 adopt -Sync` shows which lines of `AGENTS.md` that changes, and with `-Apply` changes them. It renews only what stands between the two `godotkit:platform` marks, nothing of yours, and leaves lines alone that you have changed by hand. `doctor` says if they differ, and what else doesn't fit.
- A script for a platform that isn't a target refuses, with exit code 2: a Windows game can't end up in an Android export by mistake. Naming the other target's script is all it takes to build a second target; it changes nothing about the first one. An Android game is still checked and played on this PC.
- A broken or contradictory profile is an error with the correction in it, never a guess.

`pwsh -File godotkit.ps1 doctor` shows the kit and its version, the profile, Godot, what each target needs, both agents, and what is optional. It looks for Android tools only if the game has Android.

### Which copy a game uses

`godotkit.ps1` decides, the same for both agents and you: `GODOTKIT_HOME` if it is set, else the development copy that the game was made with, else the newest release that Claude Code or Codex has on this PC.
- It skips copies that are too old for the game's files, whatever their version number, and incomplete ones. Each copy says in `scripts/kit.json` what it can do and which files it has. If none fits, it stops and says how to update or repair them. So neither agent has to be updated for the other.
- Two copies with the same number and different scripts: it takes Claude Code's and says so each time, until both are updated.
- A `GODOTKIT_HOME` that names no usable copy is an error, never a reason to take another one.
- The skills run every script through it, so an agent whose own copy is older still uses the game's.

`pwsh -File godotkit.ps1 where` shows the folder. `doctor` also lists the other copies and why they aren't used.

## An existing game

It needs nothing: without `.gamekit.json`, the scripts take the platform from the export presets and work as before. To give it what new games have:

```powershell
pwsh -File $kit\scripts\adopt.ps1 -Project C:\Dev\MyGame            # shows what it would add, changes nothing
pwsh -File $kit\scripts\adopt.ps1 -Project C:\Dev\MyGame -Apply     # adds the missing files, and never touches one that is there
```

- If the presets don't tell which platform comes first, it asks for `-Platform`.
- A `.gamekit.json` that is there already decides what the added files say.
- Your own `CLAUDE.md` stays as it is and keeps the last word: the new `AGENTS.md` tells Codex to read it first. To have one text for both agents, move your rules into `AGENTS.md` by hand and leave `@AGENTS.md` in `CLAUDE.md`.
- A `CLAUDE.md` made by GodotKit 2.10.0 or older names scripts in `$HOME/.claude/plugins/marketplaces/godotkit`. That goes on working for Claude Code.
- The skills: `claude plugin install godotkit@godotkit --scope project` in the game's folder for Claude Code; for Codex the added `.codex/config.toml` does it.

**A game made before 2.7.0** still uses the folder that GodotKit was in. Replace the `godotkit` block under `extraKnownMarketplaces` in its `.claude/settings.json` with the one in `templates/game-project/.claude/settings.json`, and in `CLAUDE.md` replace `C:\Dev\GodotKit\` in the commands by `$HOME/.claude/plugins/marketplaces/godotkit/`, in double quotes. Then
`claude plugin update godotkit@godotkit --scope project`, and with code intelligence also `claude plugin update godotkit-gdscript@godotkit --scope local`. Start a new session.

## Updates

Games get what is on the `release` branch, not what is being worked on.
- **Claude Code** fetches it some minutes into a session; the skills change at the next one, or after `/reload-plugins`. Now: `claude plugin marketplace update godotkit`, then `claude plugin update godotkit@godotkit --scope project`.
- **Codex**: `codex plugin marketplace upgrade godotkit`, then a new session.
- With both, a game uses [one copy](#which-copy-a-game-uses). `doctor` lists the others.
- The [in-game tools](#in-game-tools-optional) and the files from the template are copies. The tools: `pwsh -File godotkit.ps1 devtools -Update`. The files: merge the difference by hand, or ask the agent to.

**Where it writes:** the game's folder; for Claude Code two bookkeeping files under `~/.claude/plugins` and the MCP registration for that folder in `~/.claude.json`; for Codex what `codex plugin` writes itself; and with `-Editor` two Godot AI entries in Godot's editor settings.
Remove the skills with `claude plugin uninstall godotkit@godotkit --scope project`, or `codex plugin remove godotkit@godotkit`. Try them without installing: `claude --plugin-dir $kit`.

## Everyday guide

The full version, with prompts to copy, is [docs/guide.html](docs/guide.html): open it in a browser.

Ask in plain words: the agent loads the skill that fits, and verifies finished changes itself. Name a skill when you want a certain one or a certain mode: in Claude Code `/godotkit:game-design ideate ...`, in Codex `$` and then the skill, or simply "use game-design to ideate ..."

| You want to | Do this | Then |
| :- | :- | :- |
| Find an idea | `game-design ideate <theme or constraint>`, then `game-critic idea` on the favourite | Pick the riskiest question, not the longest plan |
| Judge a brief before it is built | `game-critic brief` in a new session | Answer its questions. It stops there, also when the verdict is "build" |
| Test an idea | `game-prototype build <one claim>`; `compare` for two variants | Play it yourself against the stop rule. Keep, change or drop it |
| Add a mechanic | Plain words, or `game-build feature <behaviour, edge cases>` | Ask for rules in a plain class with a seed, and a test |
| Tune | "Change gravity to 950", or edit the `@export` value in the Inspector | `game-design balance` when numbers interact |
| Tune by feel | F3 in a game with the in-game tools. Save variants as presets | "Put the preset `heavy` into the source" when you have decided |
| Fix a bug | `game-build debug <what you saw, when, how often>` | It should fail in a test first, then pass |
| Settle a puzzle question | `game-puzzle solve can level 12 be beaten in 8 moves?`, or `generate` for levels | Read what was proved, and within which limits. Players judge the difficulty |
| Catch a rare bug | `game-verify scenario <symptom>` | You get a seed and the first bad tick |
| Keep a strange moment | F2 in a game with the in-game tools, then `game-verify regression investigate the latest capture` | It is replayed, explained, and kept as a test |
| Improve visuals | `game-polish critique` with a screenshot, then `art`, `ui` or `feel` | Fix the worst one or two. Judge motion and sound yourself |
| Make a 3D model or an icon | `game-asset create <what, seen from where>`, if Blender is installed | Look at the contact sheet, then at the game |
| Look inside the running game | Open the project in Godot, `game-verify runtime <question>` | Save your scenes first |
| Fix slowness | `game-verify perf <when it is slow>` | Measure before and after, finally on the hardware it is made for |
| See what the hardware can take | `game-verify perf the worst moment`, with the in-game tools: on this PC `play -Scenario <id> -Measure` | A run on a weaker PC is worth more than any number from yours |
| See what a phone can take | `game-verify perf on my phone: which sand resolution holds 60 fps?`, with the phone on USB and the in-game tools in the game | Then play for ten minutes yourself |
| Try the build | "Prepare a debug build", or `game-release debug` | It is the build of the game's first platform. Play it with a controller, or on a real phone for touch, speed and haptics |
| Release | `game-release doctor`, `readiness`, `release` | You enter passwords and upload |

A good rhythm: one question or feature per session, `/clear` between unrelated jobs, commit when it works, and play the build where it belongs at least once a week: on a phone, or on another PC than yours.

## A new game from a brief

Write the brief wherever you like, also with another assistant, and put it in the game as `docs/brief.md`, with a revision number. `docs/concept.png` and `docs/levels.json` are optional.

1. **Review**, in a new session: "Review docs/brief.md revision 1." You get build, rework or replace, the reason, alternatives and questions, saved as `docs/review.md`. Nothing is built.
2. **One phase**, in a new session: "Build the experiment in docs/brief.md revision 2." It ends with something to play and `docs/handover.md`, which says `awaiting play`. A prompt that says "don't stop" doesn't change that.
3. **Play it**, best also with somebody who has never heard of it. Put what happened into `docs/playtests/`, one note per session, or tell the agent.
4. **Decide**: change the brief, go on to the next phase, or drop it. Then a new session again.

The agent never edits the brief; it proposes changes in the handover. Fixes, tweaks and features you ask for work as before, also while a phase waits for you. If the design has another name, such as `docs/MyGame.md`, name it in the game's `AGENTS.md`. Games made before 2.10.0 need the section "A new game from a brief" and the line of
`game-critic` from `templates/game-project/AGENTS.md` in their own instructions.

## Connect the open editor (optional)

In the game's folder:

```powershell
pwsh -File godotkit.ps1 mcp-setup                  # for Claude Code; new-game.ps1 -Editor does the same. Safe to run again
pwsh -File godotkit.ps1 mcp-setup -Agent Codex     # for Codex, in the game's .codex/config.toml
pwsh -File godotkit.ps1 mcp-setup -Status
```

Close Godot first and run it in a normal terminal, not inside Claude Code. It checks the release signature, copies the addon into the game, turns it on,
registers the `godot-ai` server for that game only, and turns telemetry off. Then open the project in Godot and start a new session. Needs `uv`.

- **What it lets the agent do:** read and change scenes in the open editor, run the game, press inputs, step frames, take pictures and profile. It also runs code with your user
  rights, so use it only on projects you trust. It listens on this PC only, with a new secret at each start.
- **What it costs:** Claude Code loads tool names only (47 names, about 1,400 characters) and fetches a tool's description when it needs it. All descriptions together are about 136,000 characters.
- **Don't press Configure** for Claude Code in the Godot AI dock. It deletes this registration in every scope and can write a new one elsewhere.
- **Several editors or worktrees:** all share one server on port 8642. A worktree uses the main folder's registration. The agent has to name the editor in each call, because
  unnamed calls go to the default editor without a warning. The skills tell it to: it first looks for the editor that has this folder open, and changes nothing if there is none.
- **Update:** when you want to, not automatically: the Update button in the dock, then `claude mcp remove --scope local godot-ai` (Codex: take `[mcp_servers.godot-ai]` out of `.codex/config.toml`) and the script again, so that both parts have the same version.
  For a fresh install of another version: `-Version x.y.z`.
- **Turn off:** remove the registration as above, disable the plugin in Project Settings > Plugins, delete `addons/godot_ai`.
- Commit `addons/godot_ai`: without it a fresh clone or worktree logs errors about a missing autoload.

Checked with godot-ai 4.6.2, Godot 4.8, uv 0.14 and Claude Code 2.1.356. For Codex, only the registration was tested, not a session with the editor.

## In-game tools (optional)

A panel inside the running game, for tuning by feel and for keeping rare moments. In the game's folder, with Godot closed:

```powershell
pwsh -File godotkit.ps1 devtools -Install                                          # also -Status, -Update, -Remove. New games: new-game.ps1 -DevTools
pwsh -File godotkit.ps1 play -ListScenarios
pwsh -File godotkit.ps1 play -Scenario full_board -Seed 7 -Preset heavy            # add -Headless to run and judge it without a window
pwsh -File godotkit.ps1 play -Scenario full_board -Measure -Seconds 20             # does this PC hold the frame rate? HOLDS, CLOSE or MISSES
pwsh -File godotkit.ps1 capture -Latest                                            # what the last capture says
pwsh -File godotkit.ps1 capture -Replay                                            # does it happen again with today's code?
pwsh -File godotkit.ps1 capture -Pull                                              # from the debug build on the emulator; -Serial for a phone, -Preset <name> for a preset
```

Then ask: "Register the falling speed and the board with the in-game tools." What the panel shows is decided in the game's `devtools/adapter.gd`; without entries there, you get the metrics, the pause and the pictures.

| Key | |
| :- | :- |
| F3, or the tab at the left edge on a phone | The panel: settings with search and presets, scenarios, metrics, captures |
| F2 | Capture: picture, state, settings, errors and the last 30 seconds, if recording is on |
| F4 | Small metrics display |
| F9, F10 | Pause, and one tick |

- **Your source stays as it is.** Changed settings and presets are in the game's `user://` folder until you ask to have them put into the source.
- **Replays are exact** when the game's simulation can save and load its whole state and gets its input as commands. The capture says whether that is so, and why not. Tweens, particles and rigid bodies aren't replayed.
- **"Fixed" means proven.** The replay compares every tick up to the failure, and the same check has to run there and hold. For that, the adapter gives the simulation a `hash`; without it, the replay says `INCONCLUSIVE` and the test decides.
- **Releases don't have it.** A release export leaves the addon and `devtools/` out. `godotkit.ps1 devtools -CheckPackage <file>` proves it for the file you are about to give away.
- **Captures can be personal**: they hold pictures and details of the device. They stay on this PC, outside the project; don't commit them. The 20 newest of a game are kept, and protected ones; nothing of another game is ever removed.
- **Your class names are free.** The addon's own scripts and classes all start with `Dev`. Before addon 1.1.1, a game with a class called `Hud`, `Player` or `Clock` broke the tools: `godotkit.ps1 devtools -Update` fixes that.
- **In Git** belong `addons/godotkit_devtools` and `devtools/`. `-Remove` takes out the addon and keeps `devtools/`, presets and captures.
- **Cost** in a small test game on this PC: 0.02 ms a frame when it isn't used, 0.02 to 0.3 ms once a second for recording, 3 ms for a capture. All numbers are in [docs/spec/handoff.md](docs/spec/handoff.md); a phone wasn't measured.

How to write the adapter, and what each verdict of a replay means: [devtools.md](skills/game-verify/references/devtools.md).

## Code intelligence (optional)

For Claude Code only: Codex has no such connection, and works without it. Lets Claude ask a language server where something is defined and used, and see an error right after an edit, instead of searching and reading whole files. One script sets it up, per folder, and only what you name:

```powershell
$ci = "$kit\scripts\intelligence.ps1"
pwsh -File $ci -Mode Setup -Project C:\Dev\MyGame -Feature gdscript        # an existing game. New games: new-game.ps1 -Intelligence
pwsh -File $ci -Mode Setup -Project C:\Dev\MyGame-art -Feature blender     # generators next to a game: Pyright with this Blender's types
pwsh -File $ci -Mode Setup -Project C:\Dev\MyGame-art -Feature blender -Stubs blender-python-stubs     # types from the other source, see below
pwsh -File $ci -Mode Doctor -Project C:\Dev\MyGame                         # state of everything. Starts and changes nothing. -Json for scripts
pwsh -File $ci -Mode Smoke -Project C:\Dev\MyGame -Feature gdscript        # really starts it: an error is found, and gone when fixed
pwsh -File $ci -Mode Lint -Project C:\Dev\MyRepository                   # changed .ps1 files, -Full for all
pwsh -File $ci -Mode Remove -Project C:\Dev\MyGame -Feature gdscript       # takes back what Setup did
pwsh -File $ci -Mode Setup -Project C:\Dev\MyGame -Feature gdscript -Godot "D:\Other Godot\Godot_console.exe"     # this game uses another Godot
```

Then start a new Claude Code session in the folder. One that is already open turned the plugin on by itself at the end of its turn (Claude Code 2.1.357); if it doesn't, type `/reload-plugins`.

| `-Feature` | What Claude gets | Comes from | Setup needs the network |
| :- | :- | :- | :- |
| `gdscript` | Definitions, references, hover, symbols of a file and errors in `.gd` files | Your Godot, through the small plugin `godotkit-gdscript` and `scripts/gdscript-lsp.ps1` | No |
| `python` | The same for `.py` | Pyright 1.1.414 through Claude's official plugin `pyright-lsp`; a Pyright that is there already is used | Yes, if Pyright or the plugin is missing. Needs `uv` |
| `blender` | Pyright knows `bpy`, for exactly the series of your Blender, such as 5.3 | [fake-bpy-module](https://github.com/nutti/fake-bpy-module), or, if you ask for it, [blender-python-stubs](https://pypi.org/project/blender-python-stubs/). If there are none for your version, `bpy` stays untyped, never typed by another version | Yes |
| `powershell` | `-Mode Lint` | PSScriptAnalyzer 1.25.0, for your user | Yes, once |

- **How GDScript works:** with the first `.gd` file of a session, a Godot editor of its own starts without a window, on a free port of this PC, with settings of its own. It never uses, changes or closes an editor that you opened, and doesn't touch
  the editor connection above. It stops with the session, or after 30 minutes without a question, and the next question starts it again. It took 685 MB of memory in a tiny game, plus about 210 MB for the bridge, for each session.
- **To get that memory back sooner**, set `GODOTKIT_LSP_IDLE_MINUTES`, here to 10 minutes for the sessions started from this terminal: `$env:GODOTKIT_LSP_IDLE_MINUTES = '10'; claude`. Anything but a positive number counts as 30. `Doctor` shows the value that a session uses.
- **Which Godot:** the one chosen for the game with `Setup -Godot`, or else `GODOT`, the newest in `C:\DevTools\Godot`, or `godot` on `PATH`. Sessions, `Doctor` and `Smoke` all go by that. The choice is only for code intelligence, on this PC, and isn't written into the game. `Setup -Godot default` or `Remove` takes it back.
  If the chosen one is gone, no other is taken in its place: `Doctor` and Claude say so. A new choice counts from the next session on.
- **When errors arrive:** with the edit that causes them, or with the next step. The first edit of a session comes before Godot is ready, so its errors come a few seconds later. Claude Code passes them on only where Claude has a shell tool, so a session or agent limited to reading and editing gets lookups, but no errors.
- **Two sessions or worktrees** each get their own, so they can't mix up files. The setup is per folder and isn't in Git: run `Setup` in each new worktree. In a session above several games, the game of the file counts; `GODOTKIT_LSP_PROJECT` names one if you want only that.
- **An error that looks wrong or old:** old results are thrown away, but an error that Claude has already seen can't be taken back from it. `verify.ps1 -Mode Quick` decides, for Python the `pyright` command, for a Blender script `asset.ps1`. Never change right code because of an old message. If it stays wrong, start a new session.
  A new `class_name` is learned when a file that uses it is edited or saved; that takes a few seconds, because Godot has to start again. In a folder reached through a link, below a `.gdignore` or in a game within the game, it isn't: start a new session.
- **What it doesn't know:** native extensions aren't loaded, so their classes look unknown. A misspelt method on one of your own typed objects isn't an error for Godot's language server. Searching symbols in the whole project, implementations and call lists aren't in Godot 4.8's server. Scenes, resources and shaders aren't covered.
- **Blender types from the other source:** fake-bpy-module had nothing for Blender 5.3 in December 2026, blender-python-stubs has (MIT). `-Stubs blender-python-stubs` takes its newest version for your Blender and its Python; the folder keeps that choice until `-Stubs fake-bpy-module`, and `Doctor` shows the source, the version and what is untyped.
  It isn't the default, because it calls more of what works in Blender an error: 36 times in 150 lines of ordinary code that Blender 5.3.1 runs, against 30 for fake-bpy-module 5.2. Examples: `ob.evaluated_get(deps).to_mesh()`, `collection.children_recursive`, `render.engine = "CYCLES"`. Both also don't know which kind of modifier, light or node `new` returns.
  What it does find is a misspelt name or a wrong type. Its `bmesh` is so wrong that `Setup` puts untyped files beside it, and its own files stay as published. Don't change code that works for such an error: `asset.ps1` and `blender-api.ps1 -CheckScript` decide.
- **Without it** everything else works as before: Claude searches files, `api.ps1` looks up the engine, `verify.ps1` checks. All modes but `Setup` work offline.
- **Doctor's states:** `configured`, `running`, `idle` (a session is open, Godot isn't started), `off`, `missing`, `degraded` (works in part, and says what is missing), `wrong project`, `failed`. The log of a session is in `%LOCALAPPDATA%\GodotKit\lsp`.
- **Exit codes:** 0 fine, `Lint` also with warnings. 1 something failed or is missing, or `Lint` found errors. 2 it could not run. 3 nothing failed, but something is degraded, or `Smoke` skipped a step.
- **Where it writes:** `.claude/settings.local.json` of the folder, which Git ignores, Claude's plugin list, and `%LOCALAPPDATA%\GodotKit`. For `blender` also a link in `.godot/godotkit`, and a `pyproject.toml` if the folder has no Pyright settings; if it has, it shows you what to change in them. Godot makes missing `.uid` and `.import` files, as always.
  Nothing of it gets into an export. `Remove` leaves whatever was there before, or is still used by another folder; PSScriptAnalyzer and Pyright of your own always stay.
- **What it didn't make, it doesn't change.** `%LOCALAPPDATA%\GodotKit\intelligence.json` records what `Setup` made. A folder or link of yours in the place of `.godot/godotkit/typings` stays, and so does one that 2.7.0 or older made, because they didn't record that. If one is in the way, `Setup` shows the command that removes only the link; then run `Setup` again.
- **Two at once:** a second `Setup` or `Remove` waits for the first, two minutes at most (`-WaitSec`), and then says which one is at work. If the record is damaged, `Setup`, `Remove` and `Doctor` stop with exit code 2 and leave it as it is: repair it, or move it away and run `Setup` again in each folder.

## API lookups

Two scripts answer "what is it called, what does it take, what is the default" from the engines installed on this PC, so the answer fits their version. The agents use them for calls they aren't sure of; the hint is in
each new game's `AGENTS.md`. They work the same by hand:

```powershell
$api = "$kit\scripts\api.ps1"
pwsh -File $api -Class CharacterBody2D -Member move_and_slide -Build     # -Build: once per Godot version, a few seconds
pwsh -File $api -Class CharacterBody2D -Signal tree_exiting              # inherited members are found, and say from where
pwsh -File $api -Class RenderingServer -Search texture -Limit 5
pwsh -File $api -Class Node -Member process_mode -Detail                 # everything: all values, notes, examples
pwsh -File $api -Status

$bapi = "$kit\scripts\blender-api.ps1"                                 # optional, needs Blender; the Godot lookup never touches it
pwsh -File $bapi -Type BevelModifier -Member segments -Build
pwsh -File $bapi -Operator export_scene.gltf -Member export_apply
pwsh -File $bapi -Node ShaderNodeMix -Set data_type=RGBA
pwsh -File $bapi -Symbol bmesh.ops.bevel
pwsh -File $bapi -Capabilities
pwsh -File $bapi -CheckScript C:\Dev\MyGame-art\dispenser.py            # compares names and arguments, doesn't run the script
```

- **Exit codes:** 0 answered. 1 no such name in the data (with similar ones), or `-CheckScript` found errors. 2 could not run: bad arguments, engine not found. 3 no usable data: run the
  command that the answer gives, which also names the engine if you chose one with `-Godot` or `-Blender`. 4 several classes have that member: add `-Class`. 5 building failed; older data stays and is still used. `-Json` gives one object, with the same meaning in `status`, also for errors.
- **"Unknown" isn't always "doesn't exist".** `UNKNOWN (inconclusive)` means that the data can't tell. In JSON, `conclusive` says it, `coverage` is `complete` or `partial`, `missing` lists what this engine's data lacks,
  and `not_covered` what it never has: GDScript keywords and your own classes; for Blender panels, menus and modules such as `bpy.app`, `gpu` and `bpy_extras`.
- **Defaults** are those of the class you ask for: `Button` has `focus_mode` 2, set by `BaseButton`, although `Control` declares 0. The answer names all three; in JSON `default`, `default_from`, `declared_default` and `default_overrides`.
- **One question at a time:** `-Search` goes together with `-Class`, `-Type`, `-Operator` or `-Symbol`, and `-Build` or `-Refresh` with any question. Other combinations are refused, also `-Status` with a question.
- **The data** is in `%LOCALAPPDATA%\GodotKit\api`, one folder per engine version and install, about 14 MB for Godot and 10 MB for Blender. Lookups read only that and start no engine. When the engine file changes, its
  old data is refused, not used. `-Refresh` makes it again; delete folders of engines you no longer have, which `-Status` lists.
- **Where it comes from:** Godot's own class reference and API dump, and Blender's description of its types, operators and nodes with factory settings. So project classes, addons and add-ons that you turned on yourself aren't in it.
  Some of Blender's enum values depend on the scene, and are marked as not listed.
- **What it can't tell:** whether code works. `verify.ps1` and `asset.ps1` do that, by running it. `-CheckScript` sees literal names and values only. It follows a node's settings from statement to statement, and lists a socket as not
  checked where branches, loops, other names for the node or calls leave the setting open.

## Blender assets (optional)

For 3D models and rendered icons. Needs [Blender](https://www.blender.org/download/) 5.3 (`winget install BlenderFoundation.Blender`); nothing else in GodotKit uses it apart from `blender-api.ps1` above, and a game
without it misses nothing. Blender runs in the background, only for a request that `game-asset` fits, or when you run the script. `verify` needs only Godot.

```
/godotkit:game-asset doctor
/godotkit:game-asset create a stylised sand dispenser for a puzzle game, viewed from above
/godotkit:game-asset inspect the dispenser for shading, scale and cost
/godotkit:game-asset export the dispenser into the game
/godotkit:game-asset verify the exported dispenser in the actual gameplay camera
/godotkit:game-asset sprite render the dispenser as a transparent 2D icon
/godotkit:game-asset promote the dispenser, I want to finish it by hand
```

The same without an agent:

```powershell
$asset = "$kit\scripts\asset.ps1"
pwsh -File $asset -Mode inspect -Source C:\Dev\MyGame-art\dispenser.py -Set width=0.9
pwsh -File $asset -Mode export -Source C:\Dev\MyGame-art\dispenser.py -To C:\Dev\MyGame\assets\dispenser.glb
pwsh -File $asset -Mode verify -Project C:\Dev\MyGame -Asset res://assets/dispenser.glb -Scene res://props/dispenser.tscn
pwsh -File $asset -Mode sprite -Source C:\Dev\MyGame-art\dispenser.py -Size 256 -Display 64 -To C:\Dev\MyGame\icons\dispenser.png
pwsh -File $asset -Mode promote -Source C:\Dev\MyGame-art\dispenser.py -To C:\Dev\MyGame-art\dispenser.blend   # to finish it by hand
```

- **Sources** live in a folder next to the game: a generator (a Python script such as
  [sand_dispenser.py](skills/game-asset/examples/sand_dispenser.py)) or your own `.blend`, which is opened with its scripts off, at once saved as a copy in the run folder, and never saved itself. In a `.blend`, put what belongs to the asset in a collection called `Asset`.
- **You get** a summary with measured triangles, vertices, surfaces and textures, a contact sheet, and a GLB or PNG in the game once every check passed.
- **Replacing a file** takes `-Replace` if it came from another source, was changed since it was published, or has node paths, node types or material names that the new one lacks. The script lists every reason first. A file that changes while
  the script runs is never overwritten. What that covers and what not is in [export.md](skills/game-asset/references/export.md).
- **Run folders are temporary.** `.asset` keeps the last five runs per asset. To finish a generated model by hand, don't edit the `model.blend` in there: `-Mode promote` saves it, or a fresh build
  of the generator, as a file of yours, which nothing here overwrites. From then on export that file instead of the generator.
- **After updating from 2.2.0**, the first export over an existing GLB or PNG is refused once, because 2.2.0 left no fingerprint in it. If you didn't edit the file by hand, repeat it with `-Replace`.
- **Scripts run with your rights.** Blender doesn't sandbox them, so use only ones you wrote or trust.
- **Which Blender:** `-Blender`, then `BLENDER_EXE`, `PATH`, and the usual folders. With several installed and none named, it stops and lists them.
- **Not included:** sprite sheets, baking, rigs and characters. Those need Blender itself, or an artist.

**Working live in Blender with Claude** is possible with the official [Blender Lab MCP server](https://www.blender.org/lab/mcp-server/)
([source and tool list](https://projects.blender.org/lab/blender_mcp)), which GodotKit neither installs nor registers. It needs Blender 5.1 or newer. The older community project `ahujasid/blender-mcp`, also called `mcp-for-blender`, is something else, although the names look alike.
Blender's own warning: it runs code written by the AI "without any guards in place to protect your data from removal or being sent to a remote location". That it only listens on this PC, or is registered
for one project, doesn't change that. If you want it:

- Use a separate Claude session just for that, never the everyday one, and work on a copy of the file.
- Use a virtual machine, or a system without access to sensitive data, as Blender recommends.
- Leave the add-on's auto-start off, and stop its server in the add-on's preferences when you are done.
- End that Claude session too. Closing Blender isn't enough: some of the tools start a Blender of their own in the background and run code in it.

For anything you will repeat, a generator is the better tool.

## What the agent checks by itself

The game's `AGENTS.md` tells it to verify each finished change with the cheapest check that could fail: nothing for docs, a quick headless run for a tuned value, focused tests for rules, a rendered picture in the platform's size for visuals,
and the exported game only for what shows only there: window, focus and closing on Windows, touch and lifecycle on Android.

## Skills

The same nine files serve both agents. The first word can be a mode; leave it out and it is inferred. Each mode loads one reference, not the whole library, and where platforms differ only that of the game's platform.

| Skill | Modes | Starts by itself for |
| :- | :- | :- |
| `game-design` | ideate, concept, loop, mechanics, balance, progression, full | Ideas, rules, balance, whether something is fun |
| `game-critic` | idea, brief, playable | A verdict on a whole idea, brief or build, before a new game is built |
| `game-prototype` | plan, build, compare, evaluate | Unproven ideas, "what if", comparing variants |
| `game-build` | new, feature, debug, refactor | Building, changing or fixing behaviour, a brief, playtest notes |
| `game-polish` | art, ui, critique, feel, audio | How it looks, sounds and feels, screenshots |
| `game-verify` | test, scenario, regression, runtime, perf, compare, visual, build, device, playtest | Testing, investigation and performance questions |
| `game-release` | doctor, debug, install, release, readiness | Windows and Android builds, and readiness |
| `game-puzzle` | model, solve, prove, generate, analyse, validate | Exact questions about a game's rules: can it be won, the cheapest or only solution, levels that must have one |
| `game-asset` | doctor, create, inspect, export, verify, sprite, promote | 3D models, and sprites or icons rendered from them |

Changing one known value or a line of text loads none. The skill list in a game's `AGENTS.md` says when to load which. Codex shows its model only the names of skills, so there that list decides alone. Games made before 2.7.0 need that section from
`templates/game-project/AGENTS.md`. To keep one from starting by itself in a game, replace its line there with "Load `godotkit:game-design` only when I type it." (`skillOverrides` doesn't reach skills of plugins.)

As typed in Claude Code; in Codex, pick the skill with `$` and write the rest:

```
/godotkit:game-design ideate one-handed puzzle games about granular material
/godotkit:game-design balance is the x5 combo cap too strong?
/godotkit:game-critic brief docs/brief.md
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
/godotkit:game-puzzle solve can level 12 be beaten within 8 moves?
/godotkit:game-puzzle prove level 12 has only one cheapest solution
/godotkit:game-puzzle generate five levels with exactly one cheapest solution, seed 7
/godotkit:game-puzzle validate replay the solution of level 12 in the game's own rules
/godotkit:game-release doctor
/godotkit:game-release debug
```

`game-puzzle` is for rules with a definite answer, "Is level 12 even possible?", not for a shader fix, ordinary platformer movement or "is this level fun?". Its [example](skills/game-puzzle/references/solve.md#run-the-example)
needs Python 3.9 or newer; the skill doesn't. A game made before 2.9.0 needs one more line in the skill list of its instructions:

```
- An exact answer about the rules of a puzzle: can this level be won, the cheapest or only solution, levels made to have one: `godotkit:game-puzzle`
```

## Scripts

They also work without an agent, in a game's folder as `pwsh -File godotkit.ps1 <name> ...`, without `.ps1` and `-Project`. Godot is found through `-Godot`, `$env:GODOT`, `C:\DevTools\Godot` or `PATH`.

| Script | Why it exists |
| :- | :- |
| `scripts/verify.ps1 -Project <dir> -Mode Quick\|Test\|Full` | Godot exits 0 even when scripts are broken. Quick imports, loads every script and scene, runs the game headless and fails on any error. Test runs GUT, gdUnit4 or plain test scripts, and catches tests that were skipped or never ran, and engine errors nobody expected. Full does both and compiles shaders. `-RequireTests` and `-Json`: see below. |
| `scripts/new-game.ps1 -Project <dir> -Platform <name> -Dimension <2D\|3D>` | Creates a game for Windows, Android or both. |
| `scripts/adopt.ps1 -Project <dir>` | Adds to an existing game what new ones have. Shows it first, and never changes a file. |
| `scripts/doctor.ps1 -Project <dir>` | What the game is made for, which GodotKit and Godot it uses, both agents, and what is missing. Read-only. |
| `scripts/shot.ps1 -Project <dir> -Scene <res://...>` | Pictures of a scene in the platform's size, or in others with `-Size`. |
| `scripts/windows-test.ps1 -Project <dir>` | Exports a Windows build, starts it with an empty user folder, takes its picture, minimises, restores and closes it. `-Release`, `-Size`, `-Fullscreen`. |
| `scripts/check.ps1 -Project <dir>` | The Quick part alone, as before. |
| `scripts/api.ps1 -Class <name> -Member <name>` | Looks up the installed Godot's API in half a second. See "API lookups". |
| `scripts/blender-api.ps1 -Type\|-Operator\|-Node\|-Symbol <name>` | The same for the installed Blender, and `-CheckScript` for scripts. Optional. |
| `scripts/intelligence.ps1 -Mode <mode>` | Sets up, checks and removes code intelligence, and lints PowerShell. See "Code intelligence". |
| `scripts/gdscript-lsp.ps1` | Connects Claude Code to a Godot language server of its own. Claude Code starts it; you don't. |
| `scripts/bench.gd` | Frame-time percentiles for a scene, with a warning when frame pacing would spoil the numbers. |
| `scripts/shot.gd` | What `shot.ps1` runs in Godot. |
| `scripts/android-doctor.ps1 -Project <dir>` | Lists what is missing for an Android export. Read-only. |
| `scripts/android-test.ps1 -Project <dir> -Avd <name>` | Exports, installs, starts and checks a debug APK on an emulator without a window, or on a phone with `-Serial`. |
| `scripts/devtools.ps1 -Project <dir>` | Installs, updates, checks and removes the in-game tools, and looks into exported files for them. |
| `scripts/play.ps1 -Project <dir> -Scenario <id>` | Starts a scenario in a window, runs and judges it without one, or measures it on this PC (`-Measure`). |
| `scripts/perf-phone.ps1 -Project <dir> -Serial <id> -Scenario <id>` | The same measurement on a phone, for each value of a setting. |
| `scripts/capture.ps1 -Project <dir>` | Reads, replays and protects captures, and fetches them and presets from a phone. |
| `scripts/mcp-setup.ps1 -Project <dir>` | Sets up the editor connection above. |
| `scripts/asset.ps1 -Mode <mode>` | Builds, checks, draws and publishes Blender assets, saves editable copies, and compares the imported result with the file. See above. |
| `templates/tests/harness.gd` | Test base for a game without a framework: copy to `test/`. |

**`verify.ps1` exit codes:** 0 passed. 1 something failed. 2 it could not run: bad arguments, no project, no Godot, or tests were asked for and nothing shows that any ran. 1 wins over 2.

| | No tests in the game | No file matches `-Target` | Everything skipped | `test/run.ps1` exits 0 without a `TESTS` line |
| :- | :- | :- | :- | :- |
| `-Mode Test` | 2 | 2 | 1 | 0, number unknown |
| `-Mode Full` | 0, shown as `NONE` | 2 | 1 | 0, number unknown |
| either with `-RequireTests` | 2 | 2 | 1 | 2 |

Use `-Mode Full -RequireTests` once a game has tests. Quick runs none, so it refuses `-Target` and `-RequireTests`.

Usage is in the comment at the top of each file. Logs and pictures go to `<game>/.godot/godotkit`, which Git and exports ignore.

## Troubleshooting

Start with `pwsh -File godotkit.ps1 doctor` in the game's folder. It names what is missing and the command or menu for it.

| You see | It means | Do this |
| :- | :- | :- |
| `GodotKit is not installed on this PC` | `godotkit.ps1` found no copy | [Install](#install) it for your agent, or set `GODOTKIT_HOME` to a copy |
| `no GodotKit on this PC fits this game` | The copies there are older than the game's files, or files are missing in them | The commands in the message. An update alone doesn't bring back missing files |
| `two copies call themselves ...` | Same number, other scripts | [Update](#updates) both, or set `GODOTKIT_HOME` |
| `config.toml is not valid TOML, line ...` | Codex can't start with that file either | Correct that line. GodotKit never writes over it |
| `NOTE Instructions: AGENTS.md no longer says ...` | The profile was changed | `pwsh -File godotkit.ps1 adopt -Sync` |
| `this is a game for Windows: .gamekit.json has no android in targets` | The script is for another platform | Use that of the game's platform, or [add the target](#what-a-game-has-from-godotkit) |
| Claude Code: no `/godotkit:` | The plugin isn't in this game | `claude plugin install godotkit@godotkit --scope project`, then a new session |
| Codex: no skills | Not installed, not on in this game, or the folder isn't trusted (trusting a folder above it isn't enough without Git) | `doctor` says which. `doctor -AskCodex` asks Codex itself |
| Codex asks before every script, or doesn't find `pwsh` | Its Windows sandbox runs as another user, who can't start a PowerShell from the Microsoft Store | Say yes, or install one as MSI beside it: `winget install --id Microsoft.PowerShell --version 7.6.11.0 --installer-type wix`. From 7.7 on there is no MSI |
| Codex: `can't be written here, probably because of a sandbox` | Exports need Godot's own folder, and `play` and `capture` the presets and captures in it | Let it run that command outside the sandbox. Checks and pictures work inside |
| `android-test`: `adb got no answer`, `not found` or `closed` | The connection to the device was lost. Every export by Godot stops the `adb` server that all Android tools share | Run one Android test at a time, also because each emulator takes about 3 GB. If two have to overlap, first set `$env:ANDROID_ADB_SERVER_PORT = 5137` for one of them |
| The emulator doesn't boot, or its pictures are broken or black | `-Avd` draws on this PC's GPU, and its driver may not manage that. `android-test` prints `Graphics:` with the mode and what the device really draws with | Update the driver, or set `$env:GODOTKIT_EMULATOR_GPU = 'swiftshader'` (also `auto`, `software`, `swangle`, `lavapipe`) |
| `SceneShaderGLES3: Program linking failed` on the emulator | It draws in software, which has fewer uniforms (261) than Godot's Compatibility renderer needs | Leave `GODOTKIT_EMULATOR_GPU` unset for `host`, or test on a phone |
| Every skill twice in Codex | The installed kit and the link of a development copy are both on | `enabled = false` in the game's `.codex/config.toml` |

## Move it to another machine

Follow "Set up this PC" and "Install" there. Games find the kit by themselves, so they work on both. Change by hand:
- The Godot path in the `AGENTS.md` (older games: `CLAUDE.md`) of games already set up and in this repo's. If Godot isn't in `C:\DevTools\Godot` or on `PATH`, also set the `GODOT` environment variable.

Run `mcp-setup` there for each game that uses the editor connection with Claude Code: that registration is per machine.

`doctor` lists what that machine still needs for a game. SDKs, export templates, Godot's editor settings and
keystores aren't part of this folder.

## Working on GodotKit

`main` is for development and `release` is what games get. `AGENTS.md` has the layout and the steps of a release; `CLAUDE.md` takes it in.

To try unreleased work, make a game with this copy:

```powershell
pwsh -File C:\Dev\GodotKit\scripts\new-game.ps1 -Project C:\Dev\TryIt -Platform Windows -Dimension 2D -Git -Codex
cd C:\Dev\TryIt
claude --plugin-dir C:\Dev\GodotKit      # the skills of this copy, in this session
codex                                    # the same through a link, .agents/skills/godotkit, that -Codex made. Git ignores it
```
Its `godotkit.ps1` names this folder, so it uses the scripts here, with every edit made to them. For one run in any game: `$env:GODOTKIT_HOME = 'C:\Dev\GodotKit'`. `doctor` shows which copy is used.

**Where something goes:** true for every game: the skill or its shared reference. Different by platform: the platform's reference (`desktop.md`, `ui-desktop.md`, `windows.md`; `mobile.md`, `ui-mobile.md`, `device.md`, `android.md`). A fact about one game: its profile or Godot's own files. A condition that must always hold: a script. Never a second copy for an agent or a platform; `tests\agents.ps1` finds agent-only words, dead references and versions that differ.

```powershell
claude plugin validate C:\Dev\GodotKit
claude --plugin-dir C:\Dev\GodotKit
pwsh -File tests\verify.ps1          # after a change to verify.ps1 or what it uses, about a minute
pwsh -File tests\agents.ps1          # after a change to a skill, a manifest, the launcher, agents.ps1, toml.ps1 or mcp-setup.ps1, two minutes; its groups can run side by side with -Only
pwsh -File tests\platform.ps1        # after a change to profile.ps1, doctor.ps1, adopt.ps1, windows-test.ps1 or android-device.ps1, two minutes; opens windows
pwsh -File tests\new-game.ps1        # after a change to new-game.ps1 or templates, a minute and a half
pwsh -File tests\api.ps1             # after a change to api.ps1, blender-api.ps1 or what they use, under a minute
pwsh -File tests\intelligence.ps1    # after a change to intelligence.ps1, gdscript-lsp.ps1 or lsp-frames.ps1, about a minute
pwsh -File scripts\intelligence.ps1 -Mode Setup -Feature python,blender,powershell     # once: code intelligence for the kit's own scripts
pwsh -File scripts\intelligence.ps1 -Mode Lint     # changed PowerShell files
pwsh -File tests\devtools.ps1        # after a change to the addon, devtools.ps1, play.ps1 or capture.ps1, about a minute
pwsh -File tests\devtools-android.ps1 -Avd <emulator>     # the phone side of it, about four minutes
pwsh -File tests\puzzle.ps1          # after a change to skills/game-puzzle or new-game.ps1, under a minute; its Python part needs Python
pwsh -File tests\asset.ps1           # after a change to asset.ps1 or what it uses, about a minute and a half; needs Blender
```

All of them build throwaway projects in the temp folder. Most of `api.ps1` and `intelligence.ps1` needs no engine; without one, its part is listed as `SKIP`. For the `verify.ps1` cases with the real frameworks, add `-Gut <addons\gut folder>` and `-GdUnit <addons\gdUnit4 folder>`; without them they are listed as `SKIP`.
Raise `version` in `.claude-plugin/plugin.json` and `.codex-plugin/plugin.json` with each release, and `contract` in `scripts/kit.json` when new games need something that older copies lack. A new, renamed or deleted file in `scripts`, `templates` or `addons` also changes the list there; `tests\agents.ps1 -Only whole` says how.

After updating GUT or gdUnit4 (written for GUT 9.7.1 and gdUnit4 6.2.3), run `tests\verify.ps1` with both options above. GodotKit relies on these parts of them, some of them private:

| | GUT | gdUnit4 |
| :- | :- | :- |
| `scripts/runners/` | `gut_cmdln.gd` and its `_finalize`; `utils.gd` `get_error_tracker().errors.items`; `handled`, `rationale`, `code` of each error | `bin/GdUnitCmdTool.gd`, looked up by that name on the command line, and its `_initialize` and `_finalize`; `GdUnitGodotErrorAssertImpl.gd`; `GdUnitThreadManager.gd` `get_current_context().get_assert()` |
| `scripts/verify.ps1` | `-gtest`, `-gunit_test_name`, `-gfailure_error_types`, `-gjunit_xml_file`, `-gdisable_colors`, `-gexit` | `--ignoreHeadlessMode`, `-rd`, `-a`; exit code 0 only when all is well |
| `scripts/test-report.ps1` | Script path as suite name; statuses `pass`, `fail`, `pending`, `no asserts`; `[Script skipped]` in the log | Folder in the suite's `package`; report named `results.xml` |

If the error tracking changes, tests that provoke errors on purpose start to fail. If a status is renamed, a skipped test could count as passed, so don't skip the run with the real frameworks.

When Blender is upgraded, run `intelligence.ps1 -Mode Setup -Feature blender` again where you use it, and `tests\api.ps1` and `tests\asset.ps1`: `scripts/blender/run_asset.py` is written for Blender 5.3 and its glTF exporter 5.3.43.
When Godot is upgraded, run all suites, also with the frameworks, and `intelligence.ps1 -Mode Smoke`, and recheck: the SDK package list in `android-doctor.ps1`, the GUT version in
`skills/game-verify/references/testing.md`, the path and version in `AGENTS.md`, here and in the template, and godot-ai (`$Version` in `mcp-setup.ps1`, the tool notes in `runtime.md`). Google Play facts in
`skills/game-release/references/play-store.md` are dated December 2026.
