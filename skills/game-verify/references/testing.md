# Automated tests

## Framework
Use whatever the project already has. Otherwise start with a plain headless check, and add a framework when there are more than a few tests.

- **GUT is the default**: small, plain output, runs headless as is, and exits 1 on failure. Version 9.7.1 is published for 4.7, and no 4.8 release existed in
  December 2026, but it ran on 4.8 here with correct pass, fail and exit codes. Check for a 4.8 release before installing.
- **gdUnit4** suits projects that need scene and input simulation, or C#. 6.2.3 also ran on 4.8; it needs `--ignoreHeadlessMode` and exits 100 on failure.
- Never both. Install from the release archive into `addons/`, and tell the user, since it adds a dependency.

GUT: tests in `res://test/test_*.gd`, `extends GutTest`, functions named `test_*`.

```
<godot> --headless --path <dir> --import
<godot> --headless --path <dir> -s addons/gut/gut_cmdln.gd -gdir=res://test -gexit
<godot> --headless --path <dir> -s addons/gut/gut_cmdln.gd -gtest=res://test/test_x.gd -gexit
```

Run only the relevant file while working. Import first when classes were added, or they won't be found. A test file that doesn't parse can be skipped
quietly, so check that the number of tests run is what you expect.

## Without a framework
A `SceneTree` script, run with `--headless --script res://test/check_x.gd`, that prints failures and calls `quit(1)`. Count failures yourself: `assert()` is
stripped from release builds and doesn't set the exit code. Add `--quit-after 600`, because an error before `quit()` leaves the process running.

## What is worth testing
- Rules: scoring, matching, clearing, win and fail. Table of inputs and expected results.
- Invariants over many random steps with a fixed seed: material count, bounds, no overlaps, score never falls. Print the seed and step on failure.
- Edges: empty, full, one cell, corners, simultaneous events, zero and huge delta, input during a transition.
- Saves: round trip, missing file, corrupt file, older version, interrupted write.
- Regressions: each fixed bug gets the smallest case that failed before.
- Determinism: same seed twice, same state hash.
- Long runs: thousands of steps, watching memory and orphan nodes (`Performance.OBJECT_ORPHAN_NODE_COUNT`).

Skip tests for colours, easing, layout constants and engine behaviour. If logic can't be tested without the whole scene, moving the rule into
a `RefCounted` class is usually the smaller job.

## Trust the test
See it fail once for the right reason, by running it against the bug or breaking the rule on purpose. Await signals and frames, not wall-clock sleeps.
