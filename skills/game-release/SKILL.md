---
name: game-release
description: "Build, export and install a Godot game for Windows or Android. Use for a debug or test build, an .exe or a zip to give away, an APK or release AAB, export presets, signing setup, SDK or export template problems, installing on a device, a build that won't start, or readiness for a release or a store."
argument-hint: "[doctor|debug|install|release|readiness] [project]"
---

# Game release

Paths: `references/` is beside this file, and `<kit>` is the folder two levels above it, with `scripts/`, `templates/` and the other skills. `<godot>` is the console build that the game's `AGENTS.md` or `CLAUDE.md` names. `<gk> verify -Mode Quick` is `pwsh -NoProfile -File godotkit.ps1 verify -Mode Quick` in the game's folder: that picks the copy of GodotKit that the game works with. Only where there is no `godotkit.ps1`: `pwsh -NoProfile -File "<kit>/scripts/verify.ps1" -Project <dir> -Mode Quick`.

**Platform first.** What the game is made for is in its `.gamekit.json`: the platforms, which one comes first, and the `input` of each. It counts over what `AGENTS.md` says, and the player has only the inputs listed there. No such file: `AGENTS.md`, else `<gk> doctor`. Still unclear: ask, never assume. Read only that platform's reference. With several platforms the first sets the design, and the others get only what they need; work that the user wants for one of the others is built and checked for that one, and changes nothing about the first.

| Mode | Windows | Android |
| :- | :- | :- |
| debug, install: a build to test, presets, what is in it, crashes at start | `references/windows.md` | `references/android.md` |
| release | `references/windows.md` | Signed AAB, versions, keystores: `references/android.md`, then `references/play-store.md` |
| readiness: a checklist before giving it away or a store | `references/windows.md`, "Readiness" | `references/play-store.md` |

"A build" without a platform means the game's first one. Another target only when the user names it, and then say which one was built.

Always start with the doctor. It changes nothing, looks only for what this game's platforms need, and names each missing piece:

`<gk> doctor`

If something required is missing on the machine, report exactly what and how to get it, do any project-side work that doesn't depend on it, and stop. Don't
install SDKs, download export templates or change Godot's editor settings without asking.

A debug build: `windows-test.ps1` or `android-test.ps1`, which export, start and check it. Before a release: `<gk> verify -Mode Full`, then a start where it will run, then the contents check in the platform's file. If the game has `addons/godotkit_devtools`, that includes
`devtools.ps1 -CheckPackage <file>`, which has to exit 0.

## Never
- Publish, upload to a store or submit anything.
- Create, replace, move or delete a release keystore or signing certificate without a direct request. Losing one can end the ability to update a game.
- Put a password in a command, file, commit or reply. The user enters release passwords themselves, through Godot's export dialog or environment variables.
- Commit keystores, `.godot/export_credentials.cfg` or built packages.
- Uninstall the app from a device without saying that it deletes its saves.

## Done when
The file exists, its size, version and, for Android, package name are reported from the file itself, and it is clear whether it was started, on which machine or device, or only
built. For readiness, give a short list of pass, fail and unverified, with unverified never counted as a pass.
