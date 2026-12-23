# Handoff (2026-12-23)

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

## Findings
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

## Remaining
- JDK 17, only when a Play Store bundle (AAB) is needed. Debug APK export works with this machine's own settings.
- `C:\Dev\Sandemonium\Godot\sandemonium` has the plugin, godot-ai, ETC2/ASTC import and a debug Android preset with the placeholder
  package `com.example.sandemonium`. It has an empty portrait main scene and `test/harness.gd`; it starts on the emulator. No game code yet.

## Not verified
- `mcp-setup.ps1` registering by itself from a normal terminal (inside a session it prints the command, which was used and works).
- godot-ai on a 3D scene, and its update button.
- The installed plugin in an interactive session. A headless session in Sandemonium loaded and ran it.
- A release AAB, a physical phone, real performance, touch, haptics and sound.
- Status bar, chat sidebar, notifications and herdr in an interactive session.
- ERP repo behaviour: no ERP Git repo was found under `C:\Dev`. Gitflow and Superpowers still show as enabled in `status-bar`.
