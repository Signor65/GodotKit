# The game on Windows

`verify.ps1` runs the project. This is about the exported game and the desktop around it: window, focus, starting, closing, and how fast it is.

```
<gk> windows-test                                   # export, start, picture, minimise and back, close
<gk> windows-test -Steps start,shot -Size 2560x1080  # the same build in another shape
<gk> windows-test -Release
```

- A window opens for some seconds: say so first if the user is at the PC. The player's own saves aren't touched, unless `-OwnUserData`.
- Look at the pictures it saves. A black window logs nothing.
- Needed when the change is about the window, display modes, focus, input devices, starting, closing or the export. Not for a rule, a value or a menu's text.
- It can't show how mouse, keyboard or controller feel, a real Alt+Tab from exclusive fullscreen, a second screen, or another PC. Name what is left for a person.

## By hand
| Check | How | Expect |
| :- | :- | :- |
| Alt+Tab in play | From fullscreen and from a window, and back | As designed: paused, mouse free, no key still held down, sound as set |
| Fullscreen and back | Alt+Enter, twice quickly | Same size and place, nothing cut off |
| Resize | Drag a corner in the menu and in play | Layout follows; not below the smallest size |
| Another shape | 21:9 and 16:10 | HUD in reach of the eye, nothing unfinished at the edges |
| Display scale | Windows at 150% | Sharp, right size |
| Controller | Plug in during play, use it, pull it out | Prompts change; pulling out pauses |
| Close in play | X and Alt+F4 | Ends at once; the save has what the design promises |
| Killed | Task Manager, then start again | At worst the last moment is lost, save not corrupt |
| Unplugged second screen | Start it after that | The window opens where one can see it |

## Measuring
With the in-game tools in the game (`devtools.md`) and a scenario for its worst moment:

```
<gk> play -Scenario <worst> -Measure [-Seconds 20] [-Fps 60] [-Set 'sand.columns=144+light.rays=true']
```
It plays the scenario in a window in real time and says HOLDS, CLOSE, MISSES or UNMEASURED, by the same rules as on a phone (they are in the script's header). Nobody should use the PC meanwhile.
- Without the tools: `bench.gd` on a scene (`performance.md`), windowed, at the size it is played at: `--resolution 1920x1080`, and `2560x1440` if that is promised.
- This is a run from the project, with a debug engine on the developer's PC. It finds the cause and compares two values; what players get is a release build on their machine. Say which PC and graphics card it was, and leave the minimum requirements open until someone has tried one.
- Graphics card or processor? Half the window's size and faster: graphics. The same: scripts, physics or draw calls.
- Uneven frames with a good average: shader compilation (only the first time), loading in play, garbage in bursts, or physics at 60 with a screen at 144 Hz (turn on `physics/common/physics_interpolation`).
