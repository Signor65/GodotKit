# Handoff (2026-12-23)

`1-master-prompt.md` wins over `2-skill-specs.md` where they conflict. Usage is in the README.

## Done
- Phase 0 audit and project isolation (`.claude/settings.json`, `CLAUDE.md`, `.gitignore`).
- Distribution: a plugin, with this repo as its own local marketplace, installed per game at project scope. It loads in
  place, so there are no copies to update. `templates/game-project` holds the settings, `CLAUDE.md` and gitignore.
- Six skills with 16 references, four scripts and a shared Godot path helper, README.
- `game-verify` and `game-release` can start by themselves; the other four are typed only.

## Validated
| What | How | Result |
| :- | :- | :- |
| Manifests, frontmatter, reference paths | `claude plugin validate`, path check | Pass (warnings: no version, root CLAUDE.md) |
| Project-scope install | Isolated `CLAUDE_CONFIG_DIR` | Read from `C:\Dev\GodotKit`; user settings untouched |
| Scenarios A-G, sample requests 5, 6, 9, 10, and request 1 again | Live headless sessions with `--plugin-dir`, throwaway fixtures | Pass; G and the gravity tweak loaded no skill |
| Scripts | Real runs: good, broken, hanging and missing projects, spaces in paths; `check.ps1` also in PowerShell 5.1 | Pass |
| GUT 9.7.1, gdUnit4 6.2.3 on Godot 4.8 | One passing and one failing test each | Both work; GUT is the default |
| Debug APK | Real export with a scratch SDK and template, installed on the API 37 emulator | Starts, and restarts after being killed in the background |

## Findings
- Godot 4.8 won't export even a plain APK without exactly `build-tools/36.1.0`, `platforms/android-36` and
  `cmdline-tools/latest`, and it doesn't look in Android Studio's SDK folder by itself.
- Android Studio bundles JDK 25, which can't run Godot 4.8's Gradle 8.14. AAB builds need JDK 17.
- Godot exits 0 on script errors, and a `--script` run that errors before `quit()` never exits.
- Without `--fixed-fps`, even an empty headless scene shows about 7 ms per frame.
- First drafts of `game-design` and `game-verify` led to very long simulations and benchmarks. Both now set limits.

## Remaining
- JDK 17, only when a Play Store bundle (AAB) is needed. Debug APK export works with this machine's own settings.
- `C:\Dev\Sandemonium\Godot\sandemonium` has the plugin installed and working. It still needs ETC2/ASTC import and an
  Android export preset.

## Not verified
- The installed plugin in an interactive session. A headless session in Sandemonium loaded and ran it.
- A release AAB, a physical phone, real performance, touch, haptics and sound.
- Status bar, chat sidebar, notifications and herdr in an interactive session.
- ERP repo behaviour: no ERP Git repo was found under `C:\Dev`. Gitflow and Superpowers still show as enabled in `status-bar`.
