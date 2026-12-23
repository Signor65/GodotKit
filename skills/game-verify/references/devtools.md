# In-game development tools

An optional addon, `res://addons/godotkit_devtools`: a panel in the running game for tuning, scenarios and metrics, and captures of the last seconds that can be replayed. Off unless installed, asleep in release
templates, and left out of release exports. Worth it for a game with a simulation, or values that need tuning by feel. For one value, edit the source.

```
pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/devtools.ps1" -Project <dir> [-Status|-Install|-Update|-Remove]      # install only when asked; editor closed
pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/play.ps1" -Project <dir> -ListScenarios | -Scenario <id> [-Seed n] [-Preset <name>] [-Headless -Ticks n -Until <condition>]
pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/capture.ps1" -Project <dir> -List | -Latest | -Id <id> [-Replay [-StopAtTick n] [-Show]] | -Pull [-Preset <name>] [-Serial <device>]
```
Options and exit codes are at the top of each script. In the game: F3 panel, F2 capture, F4 metrics, F9 pause, F10 one tick; on a phone, the tab at the left edge. `Shift+F3` lets the keyboard into the panel.

## Investigate a capture
"Investigate the latest capture" means:
1. `capture.ps1 -Latest`: tick, seed, preset, changed settings, failed check, errors, and what is missing. It starts nothing. Look at `screenshot.png` if the problem is visible. From a phone: `-Pull` first; it never deletes the copy on the device.
2. `-Replay`. Its first word is the verdict:

   | | Exit | Means |
   | :- | :- | :- |
   | `REPRODUCED` | 1 | The same check fails at the same tick. Go on |
   | `FIXED` | 0 | Proven: other code, every state up to the tick before the failure as recorded, that tick ends differently, and the same check ran there and held |
   | `SAME`, `SAME SO FAR` | 0 | What was compared agrees, to the end or to `-StopAtTick`, and no check had failed. The picture or the note says what was wrong |
   | `INCONCLUSIVE`, `DIFFERS` | 1 | Not shown to be fixed, and `lacks` in the JSON says why: another course before the failure, ticks that nobody compared, a check that is gone, changed or skipped, unknown code, or errors in the run |
   | `NOT REPRODUCED` | 1 | Same code, no failure: what decides it isn't in the recording |
   | `NEW FAILURE`, `OTHER FAILURE` | 1 | A check fails that didn't, or at another tick |
   | `TOO LATE` | 1 | It failed before the recording starts. Raise `history_seconds`, or run the scenario headless, which captures the first failure |
   | `INCOMPATIBLE`, `BROKE OFF` | 2 | No usable recording, another project, scene, rate or tolerance; an entry that can't be played (its number and tick are named); a crash, or no end within the time |

3. `-StopAtTick` one before the failure and at it: compare the two states, and name the cause.
4. Write the smallest test that fails now, **without the tools and without the capture**: the start of the scenario (or a small board built by hand), its seed, and the few commands that matter, from `entries` in the capture's `replay.json`
   (`[tick, "command", name, data]`). Form: `scenario.md`. Then fix if asked, run the test, and `-Replay` once more. `FIXED` needs a `hash` in the adapter from before the capture; without it, a real fix gives `INCONCLUSIVE`, and the test decides.
   Never change a check, its `every` or the tolerance to get another verdict.

Captures are in the user's folder, not in the project: `user://devtools`. They can hold what the player typed, device details and pictures, so don't commit them. Keep the test instead. The oldest go when there are more than 20;
`-Protect` keeps one. Those of another project, and folders with anything else in them, are never removed.

## The adapter
`res://devtools/adapter.gd` belongs to the game and says what the tools may see. Nothing in the game may refer to it, to `/root/GodotKitDevtools` or to `res://devtools/`: releases have none of them. Register what is there; don't add mechanics,
and don't restructure a game for it. If the state isn't in one place yet, settings and metrics alone are useful.

```gdscript
extends RefCounted

func setup(tools: Object) -> void:                       # once
	tools.scenario("full_board", {"about": "Nearly full", "tags": ["stress"], "start": _start.bind(110), "seed": 7, "ticks": 600})

func scene(tools: Object, root: Node) -> void:           # each time a scene has started; it all goes away with the scene
	var sim: RefCounted = root.sim
	tools.value("sim.fall_every", {"unit": "ticks", "min": 1, "max": 30, "get": func() -> int: return sim.fall_every, "set": sim.set_fall_every, "source": "res://sim.gd"})
	tools.metric("sim.grains", {"get": sim.grains, "warn": 90, "pin": true})
	tools.check("mass", {"get": sim.lost_grains})        # "" while the rule holds
	tools.simulation({"tick": func() -> int: return sim.tick, "step": root.advance, "save": sim.save, "load": sim.restore, "apply": sim.apply, "hash": func() -> int: return hash(sim.save()),
		"seed": func() -> int: return sim.game_seed, "rate": 60})
	sim.ticked.connect(tools.ticked)                     # after each tick
	sim.command_used.connect(tools.command)              # when a tick uses a command: name, plain data

func _start(root: Node, run: Dictionary, grains: int) -> void:
	root.sim.start(run.seed, grains)
```

| Call | Keys, all optional but `get` (for a scenario `about` or `start`) |
| :- | :- |
| `value(id, …)` | `set` (without it: shown only), `min`, `max`, `step`, `options`, `type`, `label`, `unit`, `group`, `help`, `check` (returns why not, or ""), `restart` (applies at the next start), `source`, `aliases` (older ids, for old presets) |
| `metric(id, …)` | `label`, `unit`, `kind` (what it measures), `warn`, `bad`, `below` (low is bad), `pin` |
| `scenario(id, …)` | `scene`, `start(root, run)` with `run.seed`, `seed`, `ticks`, `until`, `commands` `[[tick, name, data]]`, `tags` |
| `check`, `condition`, `view` | A rule for every tick, or each `every` ticks: `get` returns a text, `""` while it holds; something to run `-Until`; a debug drawing to switch |
| `simulation` | `tick`; `step` for single ticks, headless speed and replay; `save` and `load`, `apply` for commands, `seed`, `refresh`, `rate`; `hash`: a number of the whole state after every tick, for `FIXED` and the exact first difference; `tolerance` for float physics |

- **A replay is exact only if `save` holds everything that decides the next tick**: the generator's `state`, timers, queues, pending effects. `SAME` on a fresh capture supports that for what happened in those seconds, no more; `DIFFERS` names the
  first tick, and the first field if the capture has that state. Rules on `delta`, wall-clock time or `randf()` can't be replayed (`scenario.md`); the capture says so, and stays useful as a picture with values.
- **`hash`** covers the same as `save`, the generator too. `hash(sim.save())` is right for a small state; with a large one, measure it, since it runs every tick while recording, or keep a running number in the simulation.
- **Input goes through commands**: the game turns input into a command, and the tick uses it. A rule that polls `Input` itself is neither recorded nor kept from the panel. Data of commands and events is
  plain (numbers, text, vectors, arrays, dictionaries) and copied, so buffers can be used again. A command with an object in it ends the recording.
- After writing it: `play.ps1 -ListScenarios`, one `-Scenario <id> -Headless`, and `verify.ps1 -Mode Quick`. A wrong registration is an error that names the id and the reason.

`devtools/devtools.json`: `project_id` (keep it), `record` (true: always recording), `history_seconds` 30, `history_mb` 8, `checkpoint_seconds` 1, `keep_captures` 20, `ui_scale`, `touch_button`, `scenes` (besides the main scene and those of scenarios, what a replay may
open), `shortcuts`.

## Settings and presets
Presets are in `user://devtools/presets`, only the differences from the defaults, and the source stays as it is. `play.ps1 -ListPresets` and `-ComparePresets 'a,b'` show them, and `capture.ps1 -Pull -Preset <name>` fetches one from a phone. **Put values into the source only when asked**, then only the ones named: `source` says where,
edit the default there, and run the tests of that rule. Afterwards that preset has nothing left to change.

## From Claude into the running game
In this order: the scripts above; then, if the game already runs from the open editor (`runtime.md`: `session_id` on every call), the same operations through `editor_manage(op="game_eval")`:

```gdscript
return await get_node("/root/GodotKitDevtools").run("status")          # also metrics, values, scenarios, captures
return await get_node("/root/GodotKitDevtools").run("set", {"id": "sim.fall_every", "value": 9})
return await get_node("/root/GodotKitDevtools").run("start", {"id": "full_board", "seed": 7})
return await get_node("/root/GodotKitDevtools").run("run", {"ticks": 300, "until": "cleared", "timeout": 5})
return await get_node("/root/GodotKitDevtools").run("capture", {"note": "grains float"})
```
Every answer has `error` if it failed. An unknown name lists the operations. Keep a call under about 8 s, or start it without `await` and read `run("result")` later.

## Updating
Parse errors in `addons/godotkit_devtools` such as `cannot be assigned to a variable of type "Hud"` mean an addon before 1.1.1 and a game class with the name of one of its scripts. `devtools.ps1 -Update` fixes it; don't rename the game's class.

From 2.5.0: `devtools.ps1 -Update` in each game, then add `hash` to the adapter. Old captures still open and replay. They can show `REPRODUCED`, but `FIXED` only if their adapter had a `hash`, or a checkpoint lies one tick before the failure. For proof, capture
again with the defect in place; `-Scenario <id> -Headless` does it when the scenario fails.

## Releases
The export plugin leaves out the addon, all of `res://devtools/`, the autoload and the plugin entry, from every release export, and from a debug export whose preset has the custom feature `no_devtools`. If someone turned the plugin off, the files
get in, though they stay asleep. So check the file itself: `devtools.ps1 -Project <dir> -CheckPackage <apk|aab|exe|pck>` has to exit 0.

## Limits
- The tools' layer is always the last child of `root`, so that its input comes first. A game or test that finds its scene with `get_child(-1)` has to use `current_scene`.
- With `window/stretch/mode="viewport"` and a small base size, the panel has the game's few pixels. Raise `ui_scale`, or use the scripts.
- Threads, tweens, particles, audio and rigid bodies aren't part of a replay unless `save` and `load` cover them.
- A frame time measured with the panel open includes the panel. For benchmarks: `performance.md`, with recording off.
