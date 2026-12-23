---
name: game-release
description: Export, install and prepare Android builds of a Godot game. Use for a debug APK, release AAB, export presets, signing setup, SDK or export template problems, installing on a device, or Google Play readiness.
argument-hint: "[doctor|debug|install|release|readiness] [project]"
---

# Game release

Request: $ARGUMENTS

| Mode | Use for | Read |
| :- | :- | :- |
| doctor | Is this machine ready to export? | Nothing; run the doctor |
| debug, install | Debug APK, export presets, installing, crash logs, what ends up in the build | `${CLAUDE_SKILL_DIR}/references/export.md` |
| release | Signed AAB, versions, keystores | `export.md`, then `${CLAUDE_SKILL_DIR}/references/play-store.md` |
| readiness | Checklist before a store release | `${CLAUDE_SKILL_DIR}/references/play-store.md` |

Always start with the doctor. It changes nothing and names each missing piece:

`pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/android-doctor.ps1" -Project <dir>`

If something required is missing on the machine, report exactly what and how to get it, do any project-side work that doesn't depend on it, and stop. Don't
install SDKs, download export templates or change Godot's editor settings without asking.

Before a release: `pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/verify.ps1" -Project <dir> -Mode Full`, then an install and start on an emulator or device, then the contents check in `export.md`. If the game has `addons/godotkit_devtools`, that includes
`devtools.ps1 -CheckPackage <file>`, which has to exit 0.

## Never
- Publish, upload to a store or submit anything.
- Create, replace, move or delete a release keystore without a direct request. Losing one can end the ability to update a game.
- Put a password in a command, file, commit or reply. The user enters release passwords themselves, through Godot's export dialog or environment variables.
- Commit keystores, `.godot/export_credentials.cfg` or built packages.
- Uninstall the app from a device without saying that it deletes its saves.

## Done when
The file exists, its size, package name and version are reported from the file itself, and it is clear whether it was installed and started on a device or only
built. For readiness, give a short list of pass, fail and unverified, with unverified never counted as a pass.
