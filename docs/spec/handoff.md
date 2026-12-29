# Handoff (2026-12-29)

`1-master-prompt.md` wins over `2-skill-specs.md` where they conflict. Usage is in the README.

## Done
- Phase 0 audit and project isolation (`.claude/settings.json`, `CLAUDE.md`, `.gitignore`).
- Distribution: a plugin, with this repo as its own local marketplace, installed per game at project scope. It loads in
  place, so there are no copies to update. `templates/game-project` is a runnable starter with
  the settings, `CLAUDE.md`, gitignore and Android preset.
- Six skills with 16 references, four scripts and a shared Godot path helper, README.
- `game-verify` and `game-release` can start by themselves; the other four are typed only.
- Second round, which replaces the "no MCP servers" rule for this one server: Hi-Godot MCP (`godot-ai` 4.6.2) per game through
  `mcp-setup.ps1`; `verify.ps1`, `android-test.ps1`, `harness.gd`; `runtime` and `scenario` references; a verification section in each game's `CLAUDE.md`.
- 2.1.0, after a code review: `verify.ps1` judges reports strictly (skipped tests, engine errors, same-named files, damaged reports, hanging `run.ps1`), `-RequireTests`,
  three starters through `new-game.ps1`, and regression suites in `tests/`. `version` in `plugin.json` starts here; games still load the kit in place.
- 2.1.1, after a follow-up review: `run_ticks` refuses fewer than one tick; a framework run that broke is no longer left out because it also lacks the `-Target` test; a `run.ps1` summary counts wherever it is
  in the output; `new-game.ps1` only removes what it made and refuses `3d-mobile` without its scene. The README lists what the runners rely on in GUT and gdUnit4.
- 2.2.0: the optional Blender workflow. A seventh skill, `game-asset`, typed only; `scripts/asset.ps1` with `blender-path.ps1`, `blender/run_asset.py` and
  `asset_check.gd`; `tests/asset.ps1`; an example generator. Nothing else in the kit refers to Blender, and a test checks that. Pictures of the demo are in `docs/blender-demo`.
- 2.3.0, after a review of the Blender workflow. A published file carries a fingerprint and a hash of its source's path; node paths and roles are compared as Godot names them, materials separately;
  publishing takes a lock, uses its own temporary file and compares the target again just before; running and hand-edited run folders are never cleaned up, also those of `verify.ps1`; `asset_check.gd` compares
  every node, allows for import settings and reports by its exit code; new mode `promote`. The import step no longer misses an older file that is put back. A GLB or PNG from 2.2.0 needs `-Replace` once.
- 2.4.0: local API lookups (Phase 1 of two; the brief isn't in this repo). `scripts/api.ps1` for Godot, `scripts/blender-api.ps1` for Blender, both on `scripts/api-cache.ps1`, with `api_extract.gd`,
  `blender/extract_api.py` and `blender/check_script.py` (the preflight). One line in the games' `CLAUDE.md`, examples in `godot.md` and `create.md`. `asset.ps1` and `blender-api.ps1` start Blender through one function in
  `blender-path.ps1`. The isolation check in `tests/asset.ps1` now allows `blender-api.ps1`, and also checks that the Godot lookup and the shared file don't mention Blender and that only the two Blender commands look for it.
- 2.4.1, a correctness pass on the lookups. The default of a property is that of the class asked for, with who declares it and who changed it as separate facts. An unknown name says whether that is conclusive, and what the
  data lacks. The preflight follows node settings in order of execution. Advice to build or refresh names the engine that was chosen. Conflicting questions are refused. Also fixed: a class name as `-Member` and a search in
  node groups crashed, damaged data was answered with advice that did nothing, and Blender's data lacked members written in C or taken from Python mixins. The data's form is `schema` 2, so data from 2.4.0 needs `-Build` once.
- 2.5.0: in-game development tools (Phase 2; the brief isn't in this repo). An optional addon, `addons/godotkit_devtools`, that `scripts/devtools.ps1` installs, updates, checks and removes; `play.ps1` for scenarios and `capture.ps1` for captures,
  on `devtools-data.ps1`; `package-files.ps1` lists what is in an APK, AAB, PCK or EXE; `android-device.ps1` is the shared phone side, taken out of `android-test.ps1`. The game describes itself in `devtools/adapter.gd`; panel, scripts and
  `game_eval` go through one function, `run()`. `new-game.ps1 -DevTools`. One reference, `devtools.md`, and one-line pointers elsewhere. No new skill, hook, server or network listener.
- 2.5.1, after a review of the in-game tools; the addon is 1.1.0. `FIXED` now needs proof of each part: known, different code, the recorded state up to the tick before the failure, another state in that tick, and the same check run
  there and held. What lacks is in `lacks`. The adapter's optional `hash` gives that proof; the fixture has one. An error, a failed entry, a crash or a late log error can't end green. Captures are only removed when they are provably
  this game's and hold nothing else. Data of commands and events is copied. PowerShell 7.5 is now the minimum of every script that needs 7 (`ConvertFrom-Json -DateKind`); an older one is refused before anything happens. `check.ps1`, `verify.ps1` and the Android scripts still name no version. The installer's swap folder says whose it is; similar names are left alone.
  Form of captures: unchanged, still schema 1.
- 2.5.2; the addon is 1.1.1. A game with a class of its own called `Hud`, `Player`, `Clock` or like any other script or class of the addon broke the tools. All of those names in the addon now start with `Dev`, and `tests/devtools.ps1` runs its engine and window groups in a game that has the plain ones.
- 2.6.0: code intelligence, all of it opt-in; the brief is `docs/GodotKit-Code-Intelligence.md`. `scripts/intelligence.ps1` (Setup, Doctor, Smoke, Lint, Remove) for GDScript, Python, Blender's types and PowerShell; a second plugin in
  the marketplace, `godotkit-gdscript`, whose server is `scripts/gdscript-lsp.ps1`; `lsp-frames.ps1`; `new-game.ps1 -Intelligence`; a `pyproject.toml` for the kit's own Python; pointers in three skills and the games' `CLAUDE.md`. No new skill or hook.

- 2.7.0: released versions. Games follow the `release` branch on GitHub through the marketplace, `main` is for development, and `CLAUDE.md` has the steps of a release with its review rule. This replaces "loads in place" above. Games' `CLAUDE.md`
  names the scripts in Claude Code's clone of the marketplace, `~/.claude/plugins/marketplaces/godotkit`, whose path stays the same across versions; an installed plugin's path doesn't. `plugins/gdscript/start.ps1` finds the bridge from an installed
  copy, which holds only the plugin's own folder. `new-game.ps1` hands over to that clone when a skill runs it from an installed copy, and never replaces a registered release with a folder. All seven skills start by themselves, which replaces "typed only" above: requests hardly ever name one. Their descriptions and the list in the games' `CLAUDE.md` decide which.

- 2.7.1: hardening of the code intelligence after an outside review. One Setup or Remove at a time, a record of what Setup made and who may take it back, results that count only for their own text, a search for new classes that stays in the game, a Godot per game
  (`Setup -Godot`), `GODOTKIT_LSP_IDLE_MINUTES`, and one judgement of Pyright's settings for Setup and Doctor. `plugins/gdscript` didn't change, so it stays 1.0.1.
- 2.8.0: a second source of Blender's types, `blender-python-stubs`, on request (`Setup -Stubs`), and the kit's own Python without errors in Pyright. `plugins/gdscript` didn't change.
- 2.9.0: an eighth skill, `game-puzzle`, for exact questions about a game's rules. No script, hook or server; an example solver in standard-library Python under `skills/game-puzzle/examples`, a Godot test that compares a game's
  own rules with a trace of it, and `tests/puzzle.ps1`. `tests/new-game.ps1` now fails if a skill is missing in the games' `CLAUDE.md`, the README or the guide. `plugins/gdscript` didn't change.
- 2.10.0: a ninth skill, `game-critic`, and phases for a new game from a brief (`game-build/references/phases.md`). Three games built in one go from detailed briefs were correct and good to look at; two weren't fun, and what was wrong could be read in the briefs. So a
  verdict comes first, and each phase ends with a stop for a person, which no prompt written beforehand lifts. The files in `docs/` are the interface to whoever writes the brief. It replaces `game-design critique`. No script or hook: whether the stop holds rests on the skill and the games' `CLAUDE.md`. A first wording didn't: told "don't stop", Claude reviewed and went on building.
  Naming such prompts as the case, as the user's standing decision, held in 4 of 4 runs after a review and 1 of 1 after a phase. The critic at first found clever flaws and missed the plain misreading; asking first what the things are (how many, what stays) brought it up in 4 of 4.
  Not tried: `game-critic playable` on a real build, and phases over several sessions.
- 2.11.1 (2.11.0 was never released): one kit for Windows and Android, and for Claude Code and Codex (Phase 1; the brief isn't in this repo).
  - **Platforms.** A game says what it is made for in `.gamekit.json`; `scripts/profile.ps1` is its only reader. It holds only what Godot's files don't say, so it can't contradict them; where it could (a preset's name, a package), `doctor` compares. Games without one get their platform from the presets.
    `new-game.ps1 -Platform`, `doctor.ps1`, `adopt.ps1`, `windows-test.ps1`, `shot.ps1`, `play.ps1 -Measure`. `templates/game-project` is now neutral, with the presets in `templates/platforms`. This replaces "Android first" everywhere, and the starter that could be copied by hand.
  - **Agents.** One `skills/` folder, two manifests. Codex leaves out the descriptions of skills when they get long and shows its model names only, so the table in the game's `AGENTS.md` does the choosing there. That file has the rules for both agents, and `CLAUDE.md` takes it in with `@AGENTS.md`. This repo does the same.
  - **Finding the kit.** `godotkit.ps1` in each game looks in the places of both agents and takes the newest version that fits. Paths under `~/.claude` in a game would have made Codex depend on Claude Code. Codex's plugin folders have the version in their path, which is why it searches.
  - **Codex and "only in games".** `codex plugin add` turns a plugin on for the user, and no option prevents it; `enabled = false` by hand in `~/.codex/config.toml` and `true` in the game is the way. `doctor` says so, nothing here edits that file. Development copies use a link, `.agents/skills/godotkit`, because Codex refuses `file:///` marketplaces.
  - **After an outside review by Codex** (seven faults, all reproduced):
    - Two copies can have one number: the review's PC had the released 2.10.0 from Claude Code and this work, also 2.10.0, from Codex. Hence `contract` in `scripts/kit.json`. Not chosen: a lowest version in the launcher, which a copy with a wrong number passes, and looking for certain scripts, which says nothing about what they do.
    - Codex's settings are read by `scripts/toml.ps1`, 150 lines, since .NET and PowerShell have no reader. Not chosen: Python (`tomllib`), which `doctor` can't count on; a DLL in the kit; `codex mcp add`, which writes only to the user's own settings. An entry goes to the end of the file, and what would be written is read again and compared before the swap.
    - Codex trusts a folder by itself, by the top of its project or by its Git repository. A trusted folder above without `.git` counts for nothing; `doctor` thought it did.
    - A game's `AGENTS.md` named the platform's usual inputs, not the profile's. Now it names none. What still depends on the profile there can be renewed (`adopt.ps1 -Sync`).
    - Skills of other engines installed for the user (Unity's `new-unity-project` is for "a new game or prototype") are seen in Godot games as well. One paragraph in `AGENTS.md`, nothing turned off.
    - A copy can have the right number and contract and lack files; one without `doctor.ps1` won against a whole one. So `scripts/kit.json` also lists the kit's files, and a copy that lacks one, or has no list, isn't taken. The list is each copy's own, so that a later contract can have other files. The launcher and `agents.ps1` judge alike, and `tests/agents.ps1 -Only whole` compares them.
  - **Emulator:** `-Avd` now draws on the PC's GPU (`-gpu host`). In software a new 2D game for Windows and Android failed `android-test`, since Compatibility's 3D shader needs more uniforms than that renderer has (261), and the emulator died when a game quit while its window opened.
    `GODOTKIT_EMULATOR_GPU` is for a PC where that doesn't work. `android-test` prints the mode and the renderer that the device reports. It never changes the mode by itself: a pass has to belong to the graphics that were asked for.
    Every Godot that ends an export stops the adb server on port 5037, so two Android tests at once (Claude Code and Codex, for one) break each other. `ANDROID_ADB_SERVER_PORT` gives one of them a server of its own. What adb says about its server or a lost device was once read as the device's processors, and a log that couldn't be read as one without errors.
    Now only what adb exits well from and has the right form counts, reads are repeated a few times on the same device, and a lost connection is `CANNOT RUN`, 2.
  - **A 2.11.0 in Codex's plugin cache** was a copy of this repo, not a release, probably made by the Codex app, which was open. It has no list of files, so no game takes it. Hence 2.11.1.
  - **`/code-review high` before the release**, over everything since 2.10.0 and then over each round of fixes until nothing came back. What is worth knowing:
    - An adb command that finds no server starts one, and that one keeps the command's output open for as long as it runs. Whoever reads to its end waits for ever: `doctor` did, for nine minutes, when another game's export stopped the server a moment before. So the server is started by itself first, and `Invoke-Tool` takes what is there three seconds after the program has ended.
    - Which words of adb mean the phone and which the APK can't be listed: four tries each had a wrong case. Now only `Failure [...]` is final at once. Anything else gets one more try, after Android's services for packages and storage have answered, and is then told in its own words.
    - A window that doesn't answer is a frozen game only after 30 seconds. One that loads a big level doesn't answer either; how long is said.
    - Blender's graphics driver starts a helper (`nvngx_update.exe`) that inherits Blender's folder and outlives it, so Blender no longer runs in a folder that is deleted afterwards.
    - `tests/asset.ps1` with its six Blenders at once can crash NVIDIA's driver 621.47, which reads a cache on disk that they share (`VKPipelinePool::read_from_disk`). With `-Parallel 1` it passes.
  - Not chosen: a skill per platform (nine more descriptions for each agent to weigh), a hook that puts the profile into each session (the table and "Platform first" do it without running anything), an MCP server.

## Blender's types: what was looked at
`blender-python-stubs` 5.3.0.3 (Autour de Minuit, MIT, generated, "coded with assistance of AI"), wheel SHA-256 `8709c9e0650d9ed7a6663cb3f8f4e8421b8686e1d6c19410fe7bc6b452b39160`, the same as published: 65 `.pyi` files, `py.typed` and metadata, no code. Needs Python 3.13 or newer. Errors of Pyright 1.1.414, all with `pythonVersion` 3.13:

| | untyped | blender-python-stubs 5.3.0.3 | with GodotKit's files beside it | fake-bpy-module 5.2 |
| :- | -: | -: | -: | -: |
| The kit's three Blender scripts before | 32 | 179 | | 178 |
| The same after correcting them | 0 | 31 | 23 | 36 |
| 150 lines of ordinary Blender code that 5.3.1 runs without an error | 2 | 43 | 36 | 30 |

- **Of the 179, one line made 114:** `export_scene.gltf(**options)` with a dictionary of text and numbers; every option was compared with both. A declared type (`dict[str, Any]`) ended that, and the same for `report` 17 of the 32 that had nothing to do with Blender. Two of the rest were places where a name could have been unset; nothing reached them.
- **Wrong in the stubs, checked in Blender 5.3.1:** `bm.verts` and the like can't be looped over or indexed; all 87 `bmesh.ops` functions return `None` (they return a dict); `evaluated_get` returns `ID`; `collections.get` returns `bpy_struct`; `ob["x"]` is `None`; `children_recursive` is missing; `bl_rna` doesn't exist on a class;
  `view_transform` may only be `"NONE"` and `engine` only EEVEE; a colour takes no tuple; `Vector` takes no generator; `addon_utils` is missing.
- **Not wrong, but in the way,** and the same with fake-bpy-module: `modifiers.new`, `lights.new`, `nodes.new`, `inputs[...]` and `ob.data` have the type of the base class, and `scene.camera`, `node_tree`, `active_object` may be `None`.
- **What they find:** of 15 typical mistakes put into that sample one at a time (misspelt attributes, methods, operators and options, a missing or wrong argument, a wrong enum value), blender-python-stubs found 12, fake-bpy-module 5.2 13, `blender-api.ps1 -CheckScript` 5 without one false alarm, untyped `bpy` none. The stubs and `-CheckScript` together found 14.
  Not done: stubs of our own from the data that `extract_api.py` reads. They could fit the installed Blender exactly and leave open what is uncertain, but would be a generator to maintain.
- **Decision:** only on request. `bmesh` is a module of its own, so untyped files beside it (`bmesh-stubs`, which Pyright takes first) correct it without touching the package, and only while the package says `__iter__` returns `None`. The errors in `bpy` are all in one file of 1.9 MB: they could only be corrected in a changed copy of it.
  Look again when a new version comes out, or `fake-bpy-module-5.3` does.

## GDScript bridge: what was looked at
Claude Code 2.1.357 starts every language server over stdio, also one whose entry says `transport: socket`, and Godot's server only listens on a port, so something has to sit between.

| Candidate | Result |
| :- | :- |
| `twaananen/claude-code-gdscript` 0.4.1, `58f421b8f4e1466a76bf21293900fe650888d31b`, MIT | Rejected. On Windows it ends at once with exit code 0 (it compares `import.meta.url` with a path; seen by running it), and some of its own tests fail. From its source: any open port in its registry is trusted, the first project found is used, and the Godot it starts is never stopped |
| `Sods2/claude-code-gdscript-lsp` 1.0.0, `4cfd43bb7f60367b816e58188480130b8656119e`, MIT | Rejected from its source, not run. It connects to 127.0.0.1:6005 without checking whose editor that is, tries again without a limit, doesn't repeat `initialize`, takes shaders as GDScript, and needs a global `npm link` |
| Own bridge, PowerShell | Chosen: no new runtime, nothing to download. One private editor for each session (`--headless --editor --recovery-mode`, random ports, its own `APPDATA`), in a job that Windows ends together with the bridge. No code of either project is in it |

Updating: it uses the installed Godot. After a new Godot, or a new Claude Code that behaves differently, run `intelligence.ps1 -Mode Smoke` and `tests/intelligence.ps1`. Pyright and PSScriptAnalyzer have fixed versions at the top of `intelligence.ps1`.

## Validated
| What | How | Result |
| :- | :- | :- |
| Manifests, frontmatter, reference paths | `claude plugin validate`, path check | Pass (warnings: no version, root CLAUDE.md) |
| Project-scope install | Isolated `CLAUDE_CONFIG_DIR` | Read from `C:\Dev\GodotKit`; user settings untouched |
| Scenarios A-G, sample requests 5, 6, 9, 10, and request 1 again | Live headless sessions with `--plugin-dir`, throwaway fixtures | Pass; G and the gravity tweak loaded no skill |
| Scripts | Real runs: good, broken, hanging and missing projects, spaces in paths; `check.ps1` also in PowerShell 5.1 | Pass |
| GUT 9.7.1, gdUnit4 6.2.3 on Godot 4.8 | One passing and one failing test each | Both work; GUT is the default |
| Debug APK | Real export with a scratch SDK and template, installed on the API 37 emulator | Starts, and restarts after being killed in the background |

| godot-ai in Sandemonium and a scratch project | Real editor: session, scene, properties, run, input, suspend and step, screenshot, profiler, errors, stop, unsaved edits kept | Pass |
| Two editors, one on a worktree | Shared server, separate session ids | Pass; a call without `session_id` goes to the default editor without a warning |
| `verify.ps1` | 30 cases: broken, hanging, early quit, no tests, zero tests run, unparsable tests, GUT, gdUnit4, shaders, spaces, JSON, PowerShell 5.1 | Pass |
| `android-test.ps1` | Export, install, start, touch, picture, resume, kill on the API 37 emulator; missing and wrong devices | Pass |
| Behaviour | 8 live sessions: tuning, bug fix, tests, overlap, shader, live editor, editor closed | Pass |
| `tests/verify.ps1` (2.1.0) | 51 runs on real Godot 4.8, 12 of them with real GUT 9.7.1 and gdUnit4 6.2.3, 13 with prepared reports | Pass, twice; the version before it failed 40 |
| The same suite (2.1.1) | 70 runs, 15 of them with the real frameworks and 20 with prepared reports | Pass; 2.1.0 failed 11 |
| `tests/new-game.ps1` | Three starters, refusals, extras against stand-ins, `verify.ps1` with no, a passing and a failing test | Pass, twice |
| The same suite (2.1.1) | 45 checks, now also staging folders, a half-finished move, a missing 3D scene, brackets in the path | Pass; 2.1.0 failed 4 |
| `tests/asset.ps1` | 70 checks with Blender 5.3.1, glTF exporter 5.3.43 and Godot 4.8: no Blender, several, broken and hanging scripts, bad geometry, an artist's file, refusals, reimport, sprites | Pass |
| The same suite (2.3.0) | 140 checks, now also parents, roles, equal names, sources on two drives, edited and 2.2.0 files, four exports to one file, targets that change or are locked meanwhile, running and hand-edited runs, `promote` with links, 17 cases for `asset_check.gd` | Pass, 96 s; 2.2.0 replaced a file whose gate had another parent, one edited by hand and one from another drive, and deleted a foreign `.tmp` |
| `tests/verify.ps1`, `tests/new-game.ps1` (2.3.0) | Run folders and the import step are shared | Pass: 70 runs with the real frameworks, and all starters |
| Dispenser demo again (2.3.0) | From the GLB that 2.2.0 made: `-Replace` once, two widths, verify without Blender, gate test, icon, pictures. Then the gate under Body | Pass. The moved gate is refused; forced, the game's gate test fails |
| Blender demo | A dispenser of 2,228 triangles, 1,132 vertices, 3 surfaces, 2 materials: contact sheets, Godot pictures, a gate test, four sizes, an icon on light and dark, the API 37 emulator | Pass; the art folder with `.gdignore` was not in the APK |
| `game-asset` in Claude Code 2.1.357 | Headless session that lists its skills | It can be typed, and Claude itself sees only `game-verify` and `game-release` |
| Starters, desktop | 15 pictures looked at: 16:9, 20:9 and 4:3 each, 2D with a throwaway layout scene | Framing, anchors, camera and light right |
| Starters, API 37 emulator | Export, install, start, picture each | Pass; pictures and manifests are portrait, landscape, landscape; the 3D scene renders. Its first picture showed only Godot's logo: on a busy PC, use `-Wait 20` |
| `tests/api.ps1` (2.4.0) | 113 checks. 75 with prepared data and a stand-in engine: answers, exit codes, damaged and old data, failed and hanging refreshes, three builds at once, four refreshes with sixteen readers. The rest with Godot 4.8 and Blender 5.3.1 | Pass, about 35 s |
| Godot data against the engine | 1,069 classes, 9,149 methods, 518 signals, 5,335 constants and 1,705 defaults compared with ClassDB; eight classes with `--doctool`; 1,355 links with six downloaded pages | Agree. One link has no anchor, that of an overridden default, which the lookup never shows |
| Blender data against the engine | All 2,560 operators' arguments, members of 9 types, 3 nodes, `bmesh.ops.bevel`, `Vector.slerp`; name lookups of all sockets of the 547 nodes | Agree |
| Lookup in a new game | The command from its `CLAUDE.md`, run in its folder from PowerShell and Bash, with a stand-in Blender in `PATH` and `BLENDER_EXE` | Answers; `new-game.ps1`, `verify.ps1` and the lookup never started Blender, and the first two made no API data |
| Speed (this PC, medians) | Shell start included; an empty `pwsh` takes 203 ms | Building 3.7 s and 13.8 MB for Godot, 4.8 s and 9.9 MB for Blender. Lookups 450 to 560 ms, preflight 770 ms |
| Length of answers | Counted in characters, not tokens | One member 250 to 500, a search for five 550 to 600, a class 1,850, with ancestors 4,900, Principled BSDF 2,100 |
| The other suites after that | `tests/asset.ps1` 141 checks, `tests/verify.ps1` 70 runs with the real frameworks, `tests/new-game.ps1` | Pass |
| `tests/api.ps1` (2.4.1) | 217 checks, new ones for each finding of the review, several engines in folders with quotes, `$`, `&`, brackets and `%`, and a real Godot whose complete reference is withheld | Pass, 39 s alone. The scripts of 2.4.0 fail 73 of them |
| Defaults against the engine (2.4.1) | 15,577 defaults of every class that can be made, ancestors included, 216 of them changed by an ancestor; a new `Button` and `MenuButton` | Agree, but for `ViewportTexture.resource_local_to_scene`: true in the engine, false in Godot's own reference |
| Preflight against Blender (2.4.1) | 1,000 random functions with settings, branches, loops, `try`, aliases and calls, 11,767 socket lookups, run in Blender 5.3.1 and compared. Not in the suite, which has 27 such places | All 624 warnings were real failures, and every failure was warned about or listed as not checked |
| Speed and length (2.4.1, this PC, medians) | As for 2.4.0. An empty `pwsh` takes 204 ms | Building 3.7 and 4.8 s. Lookups 450 to 570 ms, preflight 775 ms. `Button.focus_mode` 523 ms and 669 characters, an unknown name 465 ms and 164, a class 1,842 |
| The other suites (2.4.1) | `tests/asset.ps1` 141 checks, `tests/verify.ps1` 70 runs with the real frameworks, `tests/new-game.ps1` | Pass |
| `tests/devtools.ps1` (2.5.0) | 414 checks in seven groups side by side: engine 206, window 97 (portrait and landscape, by mouse, touch and keyboard, with pictures), install 47, play 15, proof 20, release 18, starters 11. Six deliberate faults in the addon were each caught | Pass, 49 s |
| The end-to-end case (2.5.0) | A deliberate defect in the fixture, which loses a grain when two drops land in one column within a fall. Found by a scenario without a window at tick 362, captured after the 5 s history had wrapped, replayed (`REPRODUCED`, same tick), stopped one tick before (`SAME SO FAR`), corrected (`FIXED`), another rule changed instead (`INCONCLUSIVE`), kept as a test that fails with the defect, tools removed, game and test still pass | Pass |
| `tests/devtools-android.ps1`, API 37 emulator (2.5.0) | 23 checks with a debug build: panel, slider, preset and capture by touch, to the background and back, killed and started again, preset and capture pulled without root, replay of the phone's capture on the PC, then a release build over it | Pass, just under four minutes. The phone's states were the same on the PC. Pictures looked at |
| Exports (2.5.0) | Windows release, debug, and debug with `no_devtools`; Android release and debug; with another addon and autoload, with godot-ai, and with the export plugin turned off as the counter-test. Contents listed, Windows and Android started | Release files have none of it. With the plugin off, the check says so, and the tools stay asleep in a release template |
| Overhead (2.5.0, this PC, fixture game, three runs each) | `tests/devtools.ps1 -Only overhead`. Time in `_process()` per frame, time to draw, time per tick, memory; without the addon, idle, with the metrics, with the panel, recording, and recording 80 KB of state instead of 0.7 KB. Medians of three; single runs differed by up to a fifth | Without: 0.017 ms, 0.38 ms, 1.2 us, 62.9 MB. Idle: 0.017 ms, 0.40 ms, 2.7 us, 64.8 MB. Metrics: 0.031 ms. Panel: 0.033 ms, 1.6 ms four times a second when it refreshes, 68.4 MB, 62 ms to open. Recording: 0.023 ms, 4.5 us a tick, and per second one checkpoint of 0.02 ms, or 0.27 ms with 80 KB. 30 s take 29 KB, or 2.5 MB. A capture holds the game for 3 ms and is on disk after 34 to 84 ms, 31 or 745 KB |
| The other suites (2.5.0) | `tests/api.ps1` 217 checks, `tests/asset.ps1` 141, `tests/verify.ps1` 70 runs with the real frameworks, `tests/new-game.ps1` | Pass |
| `tests/devtools.ps1` (2.5.1) | 571 checks in nine groups: those of 2.5.0, adapted, and new ones for ownership and retention, evidence, payloads, 21 changed codes, adapters and recordings through `capture.ps1`, cut-off updates (the script is killed at two steps), JSON | Pass, about 70 s |
| The new cases against 2.5.0 | The same tests with the addon and scripts of 2.5.0 | 14 of 21 cases said `FIXED` with exit 0 without proof; foreign, linked and annotated captures were deleted; payloads changed after the fact; on PowerShell 7.4.19 `play.ps1` and presets failed as "damaged"; the installer took a stranger's folder for the addon and deleted another |
| An update from 2.5.0 (2.5.1) | Installed with the real 2.5.0, captured, `-Update`, replayed | The old capture gives `REPRODUCED`, and after the correction `INCONCLUSIVE`; a new one with `hash` gives `FIXED` |
| Overhead (2.5.1, same PC and fixture) | As for 2.5.0, plus a `hash` every tick, and a command and an event with a stroke of 32 points every tick | As before: idle 0.017 ms and 2.6 us a tick, recording 0.023 ms and 4.8 us, capture 3 ms. With `hash` 6.7 us a tick (0.7 KB state). With strokes 24 us a tick and 689 KB for 30 s |
| The other suites (2.5.1) | `tests/verify.ps1` with the real frameworks, `tests/api.ps1`, `tests/new-game.ps1`, `tests/asset.ps1` | Pass: 70 runs, 217 checks, all starters, 141 checks. With all of them at once, one Godot died at the start of an import (exit `0xC06D007F`, no output); `tests/verify.ps1` alone passed |
| `tests/devtools-android.ps1` (2.5.1) | 23 checks again, now with every tick compared between phone and PC | Pass, under four minutes. The numbers of all ticks were the same on both |
| `tests/devtools.ps1` (2.5.2) | The full suite after the renaming, then the engine and window groups again with a game class for each of the addon's plain names, 321 and 98 checks. The old addon doesn't load in such a game | Pass. The other suites and the Android one weren't run: nothing they cover changed |
| `tests/intelligence.ps1` (2.6.0) | 140 checks in thirteen groups. Prepared: framing byte by byte, paths, a server that dies, hangs, is mute, serves another game or whose port was taken, setup and removal with stand-ins, stubs from a local package index (missing, wrong checksum, another Blender). Real: two worktrees, a third game and a second client at once, stale and real errors, a killed editor, a user's editor beside it with `verify.ps1` running, three starters with the real `claude`, Pyright with the real Blender, PSScriptAnalyzer | Pass, 52 s |
| `intelligence.ps1` on this PC (2.6.0) | Setup, Doctor, Smoke and Lint for the kit | Python and PowerShell work. Blender 5.3.1 is `degraded`: there is no `fake-bpy-module-5.3` on PyPI, so `bpy` is untyped here. Real 5.2 stubs found wrong attributes in a trial. Lint: no errors in 31 files, 136 warnings, most of them older |
| Memory of the language server (2.6.0) | An almost empty game, 0, 10 and 35 s after the first result | Editor 684 MB working set, 634 MB private, steady; bridge 204 to 219 MB |
| Setup in a game with the user's real Claude settings (2.6.0) | `new-game.ps1 -Intelligence`, Setup again, Doctor, Smoke, Remove; global settings, plugin lists and ledger compared before and after | Pass; the same as before |
| Live Claude Code sessions (2.6.1, `claude -p`, 2.1.357, a dummy game) | Definition, references, hover and symbols with the LSP tool; a wrong type, a new class, a misspelt class, each corrected; read from the raw log of the session, not from what the model said | Lookups right. The misspelt class was reported with the edit, a new class gave no false error, nothing was left after a correction. The first edit of a session was corrected before Godot had started (2.9 s), so its error was never shown |
| A real game (2.6.1) | Smoke, then all 34 own scripts of Sandemonium through the bridge, with its editor open and another session at work | No false errors; first result after 8 s, then 90 ms at most; 89 references in 11 files in 3.6 s; editor 808 MB, bridge 240 MB; `project.godot` unchanged |
| `tests/intelligence.ps1` (2.7.1, seven findings of an outside review, then five of `/code-review high`) | 261 checks in nineteen groups; each new case failed on 2.7.0 first. Prepared: two setups at once, a killed one, a damaged record; links and folders of others; results of older, later and lost texts, version 0, closed and opened again; new classes behind links, in circles, below `.gdignore`; a Godot per game through the plugin's own start; the idle time; Pyright's settings. Real: as before, and Pyright itself compared with what Doctor says about six kinds of settings, with small stubs made for the test | Pass, 91 s. Not run: symbolic links, because this account may not make them |
| Other suites (2.7.1) | `tests/new-game.ps1`, `tests/asset.ps1` 141, `tests/api.ps1` 217, `tests/verify.ps1` 55 runs without the real frameworks; `claude plugin validate` for both plugins; Lint | Pass, no errors. `tests/devtools.ps1` and the Android one weren't run: nothing they use changed |
| A live Claude Code session (2.7.1, `claude -p`, 2.1.358, a throwaway game) | The plugin from this folder; `GODOT` named a file that doesn't exist, the game had a Godot of its own; idle time 10 minutes; a definition, a wrong type, the correction | Definition right, the two errors came with the edit, none after the correction, 10 minutes in the bridge's state. Before the five fixes from the code review. The user's settings, plugin lists and record were the same as before |
| Search for new classes (2.7.1) | 1,000 folders with 20,000 files; Sandemonium | 0.27 s; 0.06 s. It stops after 3 s |
| The other suites (2.6.0) | `tests/verify.ps1` 55 runs, without the real frameworks (nothing they use changed); `tests/api.ps1` 217 checks, `tests/asset.ps1` 141, `tests/devtools.ps1`, `tests/new-game.ps1` | Pass. Two checks of `tests/asset.ps1` failed first, because `intelligence.ps1` mentions Blender; it is now the one named exception |
| `tests/intelligence.ps1` (2.8.0) | 316 checks in 21 groups. New: both sources of types from a local package index; which version fits which Blender and Python, withdrawn, early and source-only ones; a wrong or missing checksum, an answer without versions, a file that isn't a package, half a package, the wrong folders, another version inside; switching to and fro, two folders with the same types, a file held open, removal without a network; the files beside `bmesh` with the real Pyright and Blender | Pass, also `tests/api.ps1` 217, `tests/asset.ps1` 141 |
| `blender-python-stubs` 5.3.0.3 from PyPI (2.8.0) | Setup, Doctor, Smoke, switching both ways and Remove in a throwaway folder, with the real Blender 5.3.1 and Pyright 1.1.414 | Pass. The sample of ordinary code ran in Blender: objects, meshes, BMesh, collections, materials, modifiers, a picture, a GLB |
| Platforms and agents (after 2.10.0, all suites on this PC) | `tests/platform.ps1`, `agents.ps1` 66, `new-game.ps1`, `verify.ps1` 55 runs without the real frameworks, `api.ps1` 217, `asset.ps1` 141, `puzzle.ps1`, `intelligence.ps1` 316, `devtools.ps1`, `devtools-android.ps1` 28 on an emulator; Lint; `claude plugin validate .` | Pass, 0 errors. Two checks of `devtools.ps1` (its bench) fail when it runs beside other heavy work, before this change too, and pass with `-Only engine`; the Android suite failed twice while a second emulator was at work |
| Live Claude Code (2.1.358, Opus 5.6, `claude -p --plugin-dir`) and live Codex (0.180.0-alpha, `codex exec --ephemeral`), after 2.10.0 | Five requests each in a fresh Windows and a fresh Android game with the same content: speed 200 to 220; better pause-menu navigation; "optimise performance"; "prepare a debug build"; "is this UI suitable for the target hardware". Read from the raw logs: which files were loaded, which commands ran | 20 of 20 by the game's platform. The speed change loaded no skill. The UI review read `ui-desktop.md` or `ui-mobile.md`, never both; the build was an .exe, started, or an APK, started on an emulator. Codex found the skills by the table in `AGENTS.md` and used the scripts of this copy |
| 2.11.1, before the release | All suites again. Emulator, one run at a time: Android only 3D, and Windows first with Android 2D, export to restart; the second one also with `swiftshader`, and with the adb server stopped every two seconds. Real exports for Windows of a 2D, a 3D and an Android-first game. A game made by the released 2.10.0, unchanged and after `adopt.ps1` | Pass. In software `FAIL start` with the shader error above, with the server stopped `CANNOT RUN`, 2: both as they should. `asset.ps1` with `-Parallel 1`, see above |
| Codex's "elevated" Windows sandbox, with a PowerShell from the Microsoft Store | `codex sandbox -P :workspace` with that one, and with a plain copy of the same files | The Store one can't be started by the sandbox's user. With a plain one, `verify`, `shot` and `api` work inside, exports ask to go outside. Godot says there that it can't read Windows' certificates; `godot-run.ps1` leaves out that one error, only where `%APPDATA%\Godot` can't be written |

## Findings
- Claude Code 2.1.357 hands on the diagnostics of a language server only if the session has a shell tool. Without one it receives them and never looks at them, without a message. `--debug-file` shows it: "getLSPDiagnosticAttachments called" is missing.
- An open Claude Code session turned on a plugin that another command had installed for its folder as soon as its turn ended ("installed and active"), without `/reload-plugins`. The documentation doesn't promise that.
- Godot's language server sends one result without a version for each text it gets, in order, so counting tells which text a result is about. Claude Code drops results with an older version, but doesn't take back an error that it has already shown.
- One result of the language server that never comes shifts the count for good: each later one was then dropped as older, until the next question. So after 5 s the bridge asks a question of its own, and sends the text again once. With the real Godot that never happened in the tests.
- Claude Code (2.1.358) doesn't let language servers open files in its own folders, such as a session's scratchpad. Try live sessions in another temp folder.
- A process started from the Store version of PowerShell leaves all job objects, so a child has to be put into the job by its handle. The console build of Godot starts a second process; the bridge starts the other build.
- The language server learns a new `class_name` only from a scan of the files, which a headless editor doesn't repeat. The bridge restarts it once for each new class.
- `pyrightconfig.json` ends up in an export with "all resources", `pyproject.toml` doesn't.
- PSScriptAnalyzer fails at random when it runs in several runspaces of one process.
- PowerShell reads the output of `git` in the console's code page, which spoils names that aren't ASCII.
- GUT ignores engine errors in `before_all`, `after_each` and autoloads, and reports a test that fails and then calls `pending()` as pending. gdUnit4 ignores `push_error` and engine errors by default.
  `scripts/runners/` asks each framework which errors its tests claimed, and `verify.ps1` fails on the rest. They read framework internals, so recheck them when a framework is updated (list in the README): if that breaks,
  expected errors are reported as failures, not the other way round.
- gdUnit4 must not run with Godot's `-d`: a script error then opens a debugger prompt that loops for ever and floods the log.
- With stretch aspect `expand`, extra screen area lands on the right or bottom of a 2D world unless a `Camera2D` centres it.
- godot-ai: `project_run` saves open scenes unless `autosave=false`; runtime errors show only in `logs_read(source="editor")`; its docs say the
  telemetry environment variable changes the editor setting, but it didn't, so `mcp-setup.ps1` sets it.
- A one-word session in Sandemonium used 23,159 input tokens, and 22,974 with all MCP servers off, not only godot-ai. One run each, and the server
  may not have connected before the first request, so treat it as a rough figure. godot-ai uses about 250 MB of memory while a session is open.
- Its autoload is stripped from exports, its files aren't: exclude `addons/godot_ai/*`.
- Claude Code refuses an MCP registration read from stdin inside a session, so the setup script prints the command there.
- Headless Godot doesn't compile shaders. `verify.ps1 -Mode Full` opens a tiny window for them.
- A sample project in a temp folder doesn't load its `CLAUDE.md` in a `claude -p` run. Pass it with `--append-system-prompt` when testing.
- Godot 4.8 won't export even a plain APK without exactly `build-tools/36.1.0`, `platforms/android-36` and
  `cmdline-tools/latest`, and it doesn't look in Android Studio's SDK folder by itself.
- Android Studio bundles JDK 25, which can't run Godot 4.8's Gradle 8.14. AAB builds need JDK 17.
- Godot exits 0 on script errors, and a `--script` run that errors before `quit()` never exits.
- Without `--fixed-fps`, even an empty headless scene shows about 7 ms per frame.
- First drafts of `game-design` and `game-verify` led to very long simulations and benchmarks. Both now set limits.

- Blender: after merging vertices, `bmesh` has already dropped doubled faces, so they have to be counted before. A bevel wider than half a neighbouring edge collapses faces and shrinks every bevel of that call.
- A mouth or plate that faces the ground can't be read from a camera above. The first contact sheet showed that, and no measurement would have.
- Blender keeps separate modifier settings for viewport and render. The exporter takes the viewport's, a picture the render's, so the first contact sheets could show a smoother model than the file held.
- Godot only warns when a scene changes a node that a new import no longer has ("has vanished"). `asset.ps1 -Mode verify` fails on it.
- Godot numbers equal node names in the whole file, in file order, and Blender writes equal names for two copies of one collection. So a new copy in front renames the ones behind it.
- `GLTFState.json` isn't the file: Godot adds empty entries while it reads. `asset_check.gd` takes only the names from it.
- A script error ends only the function it happens in. A `--script` check then goes on and can exit 0 having compared nothing, or never quit. A `Logger` that counts errors settles it.
- Windows can't replace a file while anyone, also this process, holds it open. So the last comparison and the replacing can't be one step, and a lock only holds off this kit's own scripts.
- A 256 px icon shown at 64 px gets jagged edges in 2D unless Mipmaps is on in its import settings.
- `--doctool` in an empty folder writes signatures and defaults, but no descriptions. `--dump-extension-api-with-docs` has descriptions, but no property defaults and no GDScript functions. On the side it writes the complete reference
  to the editor's cache, `editor_doc_cache-4.8.res`, which is what `api_extract.gd` reads. If a later Godot stops doing that, it falls back to the dump and calls the answers `partial`. Both commands write to the user's
  Godot folders, so they run with `APPDATA` and `LOCALAPPDATA` set to a folder of their own.
- Blender finds a socket by name only if it is switched on, and then the first one of that name. `inputs["A"]` of a Mix node set to RGBA is the colour, not the float. An index counts all sockets.
- `ClassDB.class_get_property_default_value` crashes Godot 4.8 for some object properties, so a script that compares defaults must leave those types out.
- Blender finds most sockets by name or by identifier, but those of a Mix node only by name: `inputs["A_Color"]` fails even when that socket is on.
- Some nodes don't return to their first sockets when a setting is set back, so each variation is measured on a new node. Godot's ClassDB lists a `Vector2` of OpenXR as an `int`.
- The current scene gets `_input` before an autoload does. Only the last child of `root` comes first, so the tools' layer keeps itself there; a game shouldn't look for its scene with `get_child(-1)`.
- Godot 4.8's buttons act on the touch itself and ignore the mouse event made from it, which comes first. Dropping the focus after that mouse event cancels the press. A test by mouse passes, only one by touch shows it.
- Every Godot that ends an import, an export or an editor session stops the adb server, also one that somebody else uses. So don't run other suites beside a test on a device. An adb command starts the server again, with the output of
  the script that ran it, and whoever reads that output waits for ever; `android-device.ps1` starts it through the shell instead. The emulator leaves a helper that holds its log for 20 s.
- Godot doesn't open the phone's keyboard if there is a hardware one, and the API 37 emulator reports one, also with
  `hw.keyboard=no`. So what the panel does above it is only tested with a made-up height.
- Autoloads with a feature tag don't stay out of an export. An `EditorExportPlugin` can skip files and clear settings for the time of the export; its name has to sort before "GDScript", or the scripts are already converted.
- With `autocrlf`, a clone changes every line ending, so a hash of a file's bytes calls it edited. Hashes of text need the line endings taken out.
- A GDScript function that breaks off with an error returns the default of its type, so a check typed `-> String` returns `""`, which means "the rule holds". The tools count the errors of the main thread around each call.
- Packed arrays inside a dictionary or array are shared with its `duplicate()`, so a frozen copy went on growing. `JSON.to_native()` turns what it can't read into null and only prints an error.
- On Windows `OS.kill()` of the own process ends it with exit code 0, and `DirAccess.get_files_at()` leaves out hidden files.
- A shell without `ConvertFrom-Json -DateKind` throws a binding error, and a catch for everything reported it as a damaged file. Damaged JSON is an `ArgumentException`.
- Pyright asks the `python` on `PATH` for its folders. If that is the one of Windows' install manager and `LOCALAPPDATA` is empty, as in a test, it first installs a whole Python (164 MB), and Pyright's first answer takes up to a minute. The test keeps it out of `PATH`.

## Remaining
- JDK 17, only when a Play Store bundle (AAB) is needed. Debug APK export works with this machine's own settings.
- `C:\Dev\Sandemonium\Godot\sandemonium` has the plugin, godot-ai, ETC2/ASTC import and a debug Android preset with the placeholder
  package `com.example.sandemonium`. Its first playable version is in, with the in-game tools 1.1.1; what was measured and what is open is in its `docs/playtest.md`. Not tried on a phone yet.

## Not verified
- Both agents installed from a release that has `.codex-plugin`: there is none yet. Codex installed the kit from a local marketplace in a throwaway `CODEX_HOME`, and Claude Code ran it with `--plugin-dir`.
- The Codex app and an interactive Codex session; the editor connection from a Codex session (only its registration).
- A Windows build on another PC, with a real controller, on more than one monitor, with DPI scaling, or signed. PowerShell 7.6 as MSI in Codex's sandbox: a plain copy of 7.7 was used.
- Code intelligence in an interactive session over a longer time; the live sessions below were short and without a window.
- Code intelligence with C# or native extensions, with another Godot than 4.8, in a big game (time and memory); Blender types in a live Claude Code session.
- The in-game tools on a physical phone: touch feel, frame cost, a real keyboard app. On iOS, on the web and in C# games.
- The tools' operations through a live godot-ai session. Its own wrapper for `game_eval` was used to call them in a running game, without the server.
- Replays of games with rigid bodies: only the tolerance and the wording were tested, with prepared data. Within a tolerance a replay never says `FIXED`.
- A `hash` that leaves out part of the state is only found if a checkpoint after the difference shows it. The tools can't know what `save` leaves out itself.
- `mcp-setup.ps1` registering by itself from a normal terminal (inside a session it prints the command, which was used and works).
- godot-ai on a 3D scene, and its update button.
- The installed plugin in an interactive session. A headless session in Sandemonium loaded and ran it.
- A live Claude session that makes an asset with `/godotkit:game-asset create`: auto mode refused to start one with its tools approved in advance.
- Whether Claude reaches for the lookup by itself in a live session, and only when it should. The command was run as written in the game's `CLAUDE.md`, not by a model.
- API lookups for other versions than Godot 4.8 and Blender 5.3.1, for a Godot with C#, and two installs of Blender side by side with real ones. The preflight against scripts other than the kit's own, the test files and generated ones.
- Preflight limits: two settings of one node that change its sockets together aren't recorded, so the second makes its sockets "not checked". An operator inside a version test is still reported if this Blender lacks it.
  In text output, letters outside ASCII in a path depend on the console; `-Json` is exact.
- Rigged characters beyond one bone, and baked textures. Blender versions other than 5.3.1. Publishing to a network drive, and from two PCs at once.
- A release AAB, a physical phone, real performance, touch, haptics and sound.
- Status bar, chat sidebar, notifications and herdr in an interactive session.
