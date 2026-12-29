# On an Android device

`adb` is in `<sdk>\platform-tools`. `pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/android-doctor.ps1"` finds the SDK and lists devices. No device or emulator
means no device result: give the user the commands and stop there. An emulator can check lifecycle and layout, never performance, heat, touch feel or haptics.

For the usual cases use the script. It exports, installs over the old copy, starts, reads only this app's log, and stops what it started:

```
pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/android-test.ps1" -Project <dir> -Avd <name> -Steps export,install,start,shot,resume
pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/android-test.ps1" -Project <dir> -Serial <serial> -Steps start,input,shot -Touch 'tap 540 1200','wait 500'
```

- `-Avd` boots an emulator without a window, throws its changes away and shuts it down: about two minutes in total. The preset needs `architectures/x86_64=true`.
- A physical phone only with `-Serial`, and only when the user asked for it. `install` keeps the app's data; `kill` loses unsaved progress.
- Look at the pictures it saves. After `resume` a black screen logs nothing. Injected taps don't test multitouch or feel.
- With `addons/godotkit_devtools` in the debug build, the tab at the left edge opens its panel, and `capture.ps1 -Pull` fetches a capture without root (`devtools.md`).
- Leave the device log and other apps alone: no `logcat -c`, and filter by package.

By hand: `adb -s <serial> shell getprop ro.product.model`, `adb -s <serial> logcat -d -s godot:V AndroidRuntime:E DEBUG:E libc:F`.

## Lifecycle checks
| Check | How | Expect |
| :- | :- | :- |
| Home and return | `adb shell input keyevent KEYCODE_HOME`, reopen | Paused, state intact, audio stopped while away |
| Killed in background | Home, `adb shell am kill <package>`, reopen | Progress saved, no crash |
| Force stop mid-play | `adb shell am force-stop <package>`, reopen | At worst the last moment is lost, save not corrupt |
| Back button | `adb shell input keyevent KEYCODE_BACK` | Does what the design says |
| Screen off and on | `KEYCODE_POWER` twice | As home and return |
| Offline | Turn on airplane mode by hand | Starts and plays |
| Update | Install the new build over the old one with `-r` | Save still loads |
| Interruptions | Call, notification shade, split screen | Pauses, layout holds |

## Measuring
- Use a release-template build with the game in its worst case. A debug APK is fine for finding the bottleneck.
- With the in-game tools: `perf-phone.ps1`, in `performance.md`, "On the phone". What follows is for a game without them, or a release build.
- `adb shell dumpsys gfxinfo` doesn't see a Godot game's frames, because the game draws to its own surface. Log percentiles from inside the
  game with the same method as `bench.gd`, and read them with logcat. Perfetto or Android GPU Inspector go deeper.
- Memory: `adb shell dumpsys meminfo <package>`, at the start and after ten minutes.
- Heat: `adb shell dumpsys thermalservice` and frame times over ten minutes, unplugged, normal brightness.
- Report model, Android version, refresh rate, build type and battery state with every number.
