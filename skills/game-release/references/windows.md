# Exporting for Windows with Godot 4.8

Needs only the export templates for the exact version (`%APPDATA%\Godot\export_templates\4.8.stable`; with a project open: Editor > Manage Export Templates). No SDK, no signing.

## Preset
A new game has one named `Windows`. For another, copy `<kit>/templates/platforms/windows/export_preset.cfg` into `export_presets.cfg` with the next free number, or use Project > Export > Add > Windows Desktop.
- One file or two: `binary_format/embed_pck=true` puts everything into the `.exe`. The `.exe` with its data has to stay under about 3.75 GB, and some virus scanners dislike it more. Without it, the `.pck` beside it must travel along.
- The icon comes from `config/icon`; for clean small sizes make an `.ico` and set `application/icon`. Set `application/product_name`, `file_version` and `product_version` (as `1.0.0.0`) before giving it away.
- `x86_64` is right for nearly every PC. `arm64` is an additional build and doesn't run on the others.
- Development addons stay out through `exclude_filter`. GodotKit's in-game tools leave release builds by themselves: `<gk> devtools -CheckPackage <file>` has to exit 0.

## Debug build
`<gk> windows-test` exports to `builds/windows/<name>-debug.exe`, starts it with an empty user folder, takes pictures, minimises and restores it, and closes it. Look at the pictures. `-Steps export` only builds. By hand:

```
<godot> --headless --path <dir> --export-debug "Windows" builds/windows/game-debug.exe
```
The folder must exist. Don't trust the exit code: search the output for `ERROR`, and check that the file is new.

## Release build
1. `verify.ps1 -Mode Full`, then `windows-test.ps1 -Release`.
2. The contents: no test scenes, debug keys or cheats that aren't behind `OS.is_debug_build()`.
3. Once by hand on a PC without Godot, better a second one with another graphics card and another screen. This is where a missing file, a driver fault or a folder without write access shows.

It writes its save under `user://`; decide the folder's name before the first public build (`<kit>/skills/game-build/references/desktop.md`, "Files").

## Giving it away
- To friends: a zip of the build. Windows SmartScreen warns about an unknown program that isn't signed: "More info", then "Run anyway". That is expected, so say it beforehand.
- itch.io: upload the zip and mark it as Windows. A store brings its own requirements (Steam: its own tool, build and review); look them up when it comes to that, and don't add a store's SDK unasked.
- Signing needs a certificate, which costs money and belongs to the user. Never enter its password, and don't set up signing unasked.

## Readiness
Pass, fail or unverified, with the evidence for each:
- **Starts** from the zip on a clean PC, also from a folder with spaces and with a user name outside ASCII.
- **Screen**: windowed, fullscreen and back, resized, 16:10 and 21:9, a scaled desktop (150%), two screens, Alt+Tab from fullscreen.
- **Input**: playable from start to quit with each device it promises; a controller plugged in and pulled out in play; the prompts change with it.
- **Performance**: steady on the weakest machine it promises, with that machine named.
- **Files**: settings and saves survive a restart and an update, a damaged save doesn't stop it, closing in the middle loses at most the last moment.
- **Finish**: icon, version, product name, quit in the menu, volume settings, credits, licences and Godot's own notice (`Engine.get_license_text()`).

## Failures
| Symptom | Cause |
| :- | :- |
| "No export template found" | Templates missing, or for another version |
| Closes at once, no window | Run it from a terminal with `--verbose`, or `--log-file <path>`. Often a missing `.pck`, or a script error at start |
| Black or no picture on an old PC | No Vulkan or D3D12 driver. Forward+ and Mobile fall back to Compatibility by themselves; try `--rendering-method gl_compatibility` to see whether that is it |
| Works in the editor, not in the build | `res://` is read-only in a build; files opened with `FileAccess` need an export filter; upper and lower case in paths count there |
| Stutters at the first effect | A shader compiled late. Show each effect once behind the loading screen, and measure the second time |
