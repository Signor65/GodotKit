# On an Android device

`adb` is in `<sdk>\platform-tools`. `pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/android-doctor.ps1"` finds the SDK and lists devices. No device or emulator
means no device result: give the user the commands and stop there. An emulator can check lifecycle and layout, never performance, heat, touch feel or haptics.

```
adb install -r game.apk
adb shell monkey -p <package> -c android.intent.category.LAUNCHER 1      # start
adb logcat -c                                                            # clear before reproducing
adb logcat -d -s godot:V AndroidRuntime:E DEBUG:E libc:F                 # Godot output, Java and native crashes
adb exec-out screencap -p > shot.png                                     # from Git Bash or cmd, not Windows PowerShell 5.1
adb shell getprop ro.product.model
```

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
- `adb shell dumpsys gfxinfo` doesn't see a Godot game's frames, because the game draws to its own surface. Log percentiles from inside the
  game with the same method as `bench.gd`, and read them with logcat. Perfetto or Android GPU Inspector go deeper.
- Memory: `adb shell dumpsys meminfo <package>`, at the start and after ten minutes.
- Heat: `adb shell dumpsys thermalservice` and frame times over ten minutes, unplugged, normal brightness.
- Report model, Android version, refresh rate, build type and battery state with every number.
