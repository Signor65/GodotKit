# Repeatable scenarios

A scenario is a test with a fixed seed, start state, inputs and number of ticks, plus a rule checked at every tick. It turns "sometimes grains vanish" into "seed 7, tick 212".
It lives in the game's `test/` folder. GodotKit only supplies the runner.

Works best when the simulation is a plain class with `step()`. If the rules sit in a scene, instantiate it in the test and `await physics_frame`, or move the rule into a class if that is small.

```gdscript
extends "res://test/harness.gd"

const INPUTS := {10: "left", 11: "left", 40: "drop"}   # tick: action

func test_pieces_never_lose_grains() -> void:
	for seed_value in [1, 7, 42]:
		var game := Board.new(seed_value)
		run_ticks("seed %d" % seed_value, 600,
			func(tick: int) -> void: game.step(INPUTS.get(tick, "")),
			func() -> String: return "" if game.grains() == game.spawned - game.cleared else game.summary())

func test_same_seed_same_game() -> void:
	equal(play(7, 600), play(7, 600), "state hash after 600 ticks")   # hash(cells) at the end
```

With GUT or gdUnit4, write the same loop with their assertions. `harness.gd` is in `${CLAUDE_PLUGIN_ROOT}/templates/tests`.

## Rules
- Print a one-line summary on failure (tick, seed, counts, pending clears, score), never the grid.
- To find the cause, rerun the failing seed up to the bad tick, and compare the state just before and after it.
- Keep a found case: smallest board and fewest inputs that still fail.
- A few hundred to a few thousand ticks and a handful of seeds. Set a limit; no open-ended soak runs unless asked.
- Useful checks for falling-piece games, if the game has the rule: nothing outside the board, moves legal, material count, a clear only for a connected region that touches both walls, disconnected regions left alone,
  chains end, everything settles, same seed gives the same pieces, pause changes nothing. The game's own rules decide which apply.

In a game with `addons/godotkit_devtools`, `play.ps1 -Scenario <id> -Headless` runs its registered scenarios with their checks and captures the first failure (`devtools.md`). What has to stay fixed still becomes a test here.

## What repeats and what doesn't
| | Repeats |
| :- | :- |
| Same inputs on the same ticks | The input only. The result also depends on everything below |
| `--fixed-fps`, frame stepping | How much time each frame gets. Not the order of threads, or what unseeded random calls return |
| Integer rules, own seeded generator, fixed tick order | Yes, on every platform |
| Float rules | On one machine and build. Compare with a tolerance across platforms |
| Godot or Jolt rigid bodies | Not guaranteed. Test outcomes with a tolerance, not exact states |
| Wall-clock timers, `delta` sums, `randf()` | No. Replace them in the rules |
