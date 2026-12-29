# On an Android device

`adb` is in `<sdk>\platform-tools`. `<gk> android-doctor` finds the SDK and lists devices. No device or emulator
means no device result: give the user the commands and stop there. An emulator can check lifecycle and layout, never performance, heat, touch feel or haptics.

For the usual cases use the script. It exports, installs over the old copy, starts, reads only this app's log, and stops what it started:

```
<gk> android-test -Avd <name> -Steps export,install,start,shot,resume
<gk> android-test -Serial <serial> -Steps start,input,shot -Touch 'tap 540 1200,wait 500'
```

- `-Avd` boots an emulator without a window, throws its changes away and shuts it down: about two minutes in total. The preset needs `architectures/x86_64=true`. One Android test at a time: exports and tests share `adb`.
- `CANNOT RUN` with words of adb: the connection was lost, and nothing is known about the game. Repeat it alone. If the emulator can't use this PC's GPU: `GODOTKIT_EMULATOR_GPU=swiftshader`; a pass there is one with that renderer, so say so.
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
With the in-game tools in the game (`devtools.md`) and a scenario for its worst moment:

```
<gk> perf-phone -Serial <serial> -Install -Scenario <worst>,<ordinary> -Vary 'sand.columns=108,120,144' -Repeat 2
```

It plays each scenario in real time for each value and says HOLDS, CLOSE, MISSES or UNMEASURED and why (the rules are at the top of the script), with the renderer's time, the GPU's and every metric of the game in ms. Only with a phone that the user offered: it installs over the game that is there and keeps its data.
- **The player's own progress**: a scenario plays in the installed game. First read what the game saves on a timer, at game over and in the background, and whether a scenario writes elsewhere. If it doesn't, say so and ask before the first run, or change the adapter to use a test folder. The script copies the game's files to this computer first and lists what changed.
- Before: battery above about 50%, no power saving, unlocked, Stay awake on, nobody touching it. Charging warms it, so say when it was plugged in.
- Which is it? The game's step near or over a tick, and speed below 100%: simulation. `gpu` near the budget: rendering; compare a cheaper look with `-Set`. Neither, but late frames: something in between, such as uploads, saving or loading.
- Frames wait for the screen, and phones change its refresh rate as they like, so p50 says little. Look at the worst second, the late frames and the speed.
- The game's own times are read once a frame: at 120 Hz most ticks count twice, and of several in one frame only the last. They point to a cause; the verdict doesn't use them.
- A value whose game ends sooner is measured for less long. The line says so; compare such values with care.
- The build is a debug build. A release is somewhat faster, so a near miss there may hold. And a run of seconds on a cool phone doesn't show what ten minutes do. Say both.
- The script switches the tools' rolling recording off. In ordinary play of a debug build it is on, and its checkpoint each second can cost a large game a frame. So for judging smoothness by hand, set `"record": false` in `devtools/devtools.json` of the test build.
- Then a person plays for five to ten minutes, for touch, stutter and heat in the hand. No script shows that.

Without those tools, or for a release build:
- Use a release-template build with the game in its worst case. A debug APK is fine for finding the bottleneck.
- `adb shell dumpsys gfxinfo` doesn't see a Godot game's frames, because the game draws to its own surface. Log percentiles from inside the
  game with the same method as `bench.gd`, and read them with logcat. Perfetto or Android GPU Inspector go deeper.
- Memory: `adb shell dumpsys meminfo <package>`, at the start and after ten minutes.
- Heat: `adb shell dumpsys thermalservice` and frame times over ten minutes, unplugged, normal brightness.
- Report model, Android version, refresh rate, build type and battery state with every number.
