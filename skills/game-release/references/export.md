# Exporting for Android with Godot 4.8

## What Godot needs
- Export templates for the exact version, in `%APPDATA%\Godot\export_templates\4.8.stable`. Install with Editor > Manage Export Templates.
- JDK 17 recommended. Newer works for a plain APK. Gradle builds use Gradle 8.14, which doesn't run on JDK 25, the version current Android Studio bundles.
- Android SDK with these exact packages, even for a plain APK: `platform-tools`, `build-tools/36.1.0`, `platforms/android-36` and `cmdline-tools/latest`. Newer versions
  alone don't count. In Android Studio's SDK Manager, tick Show Package Details to pick them.
- Godot looks for the SDK in its editor setting, then `ANDROID_HOME`, then its own `%APPDATA%\Godot\android-sdk`. It does **not** look in Android Studio's
  `%LOCALAPPDATA%\Android\Sdk`: set Editor Settings > Export > Android > Android SDK Path.
  That setting and Manage Export Templates don't exist in the Project Manager: open a project first, and turn on Advanced Settings (top right). Close the editor before editing its settings file, or it will overwrite the change.
- Alternatively, Project > Setup Android Build in 4.8 downloads its own SDK and JDK.
- Debug keystore: Godot makes one itself.

## Preset
Easiest from the editor: Project > Export > Add > Android. If writing `export_presets.cfg` by hand, start small, let Godot fill in defaults, and leave out keystore fields:

```ini
[preset.0]

name="Android"
platform="Android"
runnable=true
export_filter="all_resources"
include_filter=""
exclude_filter="test/*, tests/*, addons/gut/*, addons/gdUnit4/*, addons/godot_ai/*, prototypes/*"
export_path="builds/game-debug.apk"

[preset.0.options]

gradle_build/use_gradle_build=false
architectures/armeabi-v7a=false
architectures/arm64-v8a=true
architectures/x86_64=false
version/code=1
version/name="0.1.0"
package/unique_name="com.example.game"
package/signed=true
screen/immersive_mode=true
```

- Ask for the package name before a first public build; it can't change after publishing. A placeholder is fine for a debug build.
- `project.godot` needs `rendering/textures/vram_compression/import_etc2_astc=true`.
- Turn on `architectures/x86_64` to run on a PC emulator.
- Without a project icon (`config/icon`) the export logs an error.
- Permissions: only what the game uses. Offline games don't need `INTERNET`. Haptics need `VIBRATE`.

- Development addons: the godot-ai addon removes its `_mcp_game_helper` autoload from every export by itself, but its 342 files (1.6 MB) ship unless `addons/godot_ai/*` is excluded, as above. Excluding
  the folder is safe: the game starts without errors. The addon must be present while exporting, or the autoload stays in and fails at start.

- GodotKit's in-game tools (`addons/godotkit_devtools`) leave themselves and `res://devtools/` out of release exports; no filter is needed. Check the file: `pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/devtools.ps1" -Project <dir> -CheckPackage <file>`
  has to exit 0. For a debug build without them, give its preset the custom feature `no_devtools`.

## What is in the build
`& $env:SystemRoot\System32\tar.exe -tf builds\game-debug.apk | Select-String 'godot_ai|gut/|gdUnit|test|prototype|keystore|\.md'` should print nothing of yours. Before a release also look for debug keys, cheats and
`print` spam that aren't behind `OS.is_debug_build()`.

## Debug APK
`pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/android-test.ps1" -Project <dir> -Steps export` does the export and judges the result. Add `install,start` with `-Avd <name>` or `-Serial <serial>` to try it. By hand:

```
mkdir builds
<godot> --headless --path <dir> --export-debug "Android" builds/game-debug.apk
```
The output path is relative to the project folder, and its folder must exist. Don't trust the exit code: search the output for `ERROR`, and check that the file is new.
Then verify the file itself:

```
<sdk>\build-tools\<v>\aapt2.exe dump badging builds\game-debug.apk      # package, version, SDK levels, permissions
<sdk>\build-tools\<v>\apksigner.bat verify --verbose builds\game-debug.apk
<sdk>\platform-tools\adb.exe install -r builds\game-debug.apk
<sdk>\platform-tools\adb.exe shell monkey -p <package> -c android.intent.category.LAUNCHER 1
<sdk>\platform-tools\adb.exe logcat -d -s godot:V AndroidRuntime:E DEBUG:E libc:F
```

## Release AAB
Needs `gradle_build/use_gradle_build=true`, `gradle_build/export_format=1` (AAB) and the build template: Project > Setup Android Build, or `--install-android-build-template`
with the export command. Raise `version/code` for every upload. The user sets the release keystore in the export dialog, or through
`GODOT_ANDROID_KEYSTORE_RELEASE_PATH`, `_USER` and `_PASSWORD`; the store and key passwords must be the same. Export with `--export-release`.
An AAB can't be installed directly: test a release APK, or use bundletool or Play's internal testing.

If the user asks for a new keystore, give them this to run, and tell them to back up the file and password in two places outside the repo:
`keytool -v -genkey -keystore mygame.keystore -alias mygame -keyalg RSA -validity 10000`

## Failures
| Message or symptom | Cause |
| :- | :- |
| "No export template found" | Templates missing, or for another version |
| "Unable to find Android SDK package ..." | That exact package is missing, or the SDK path isn't set in Godot |
| "Unsupported class file major version" | Gradle running on a JDK that is too new |
| `INSTALL_FAILED_UPDATE_INCOMPATIBLE` | Installed copy signed with another key. Uninstalling fixes it and deletes its saves |
| `INSTALL_FAILED_NO_MATCHING_ABIS` | An arm64-only APK on an x86_64 emulator |
| Black screen, or closes at start | Read logcat. Often a missing file whose name differs in case, a filtered resource, or an unsupported renderer |
| Works in the editor, not on the phone | `res://` is read-only in a build; files opened with `FileAccess` need an export filter; path case matters |
