# Automated tests

## Framework
Use whatever the project already has. Otherwise start with `harness.gd` (below), and add a framework when there are more than a few test files.

- **GUT is the default**: small, plain output, runs headless as is, and exits 1 on failure. Version 9.7.1 is published for 4.7, and no 4.8 release existed in
  December 2026, but it ran on 4.8 here with correct pass, fail and exit codes. Check for a 4.8 release before installing.
- **gdUnit4** suits projects that need scene and input simulation, or C#. 6.2.3 also ran on 4.8; it needs `--ignoreHeadlessMode` and exits 100 on failure.
- Never both. Install from the release archive into `addons/`, and tell the user, since it adds a dependency.

GUT: tests in `res://test/test_*.gd`, `extends GutTest`, functions named `test_*`.

## Run
```
pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/verify.ps1" -Project <dir> -Mode Test -Target test_scoring
pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/verify.ps1" -Project <dir> -Mode Test -Target test_scoring:test_empty_board
pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/verify.ps1" -Project <dir> -Mode Full
```
It imports if files changed, and runs GUT, gdUnit4 and plain test scripts from `test/` or `tests/`. It also fails when a test file ran nothing, doesn't parse, stops early or hangs, which the frameworks alone can miss.
`NONE` means there are no tests: that isn't a pass. A game with special needs can add `test/run.ps1`, which then decides. Run only the relevant file while working.

## Without a framework
Copy `${CLAUDE_PLUGIN_ROOT}/templates/tests/harness.gd` to `res://test/`. Its first lines show a test file. It has `check`, `equal`, `near`, `run_ticks` for simulations and `expect_error` for errors
provoked on purpose. Don't use `assert()`: it is stripped from release builds and doesn't set the exit code.

## What is worth testing
- Rules: scoring, matching, clearing, win and fail. Table of inputs and expected results.
- Invariants over many random steps with a fixed seed: material count, bounds, no overlaps, score never falls. Print the seed and step on failure.
- Edges: empty, full, one cell, corners, simultaneous events, zero and huge delta, input during a transition.
- Saves: round trip, missing file, corrupt file, older version, interrupted write.
- Regressions: each fixed bug gets the smallest case that failed before. Run it before the fix to see it fail.
- Determinism: same seed twice, same state hash.
- Long runs: thousands of steps, watching memory and orphan nodes (`Performance.OBJECT_ORPHAN_NODE_COUNT`).

Skip tests for colours, easing, layout constants and engine behaviour. If logic can't be tested without the whole scene, moving the rule into
a `RefCounted` class is usually the smaller job.

## Trust the test
See it fail once for the right reason, by running it against the bug or breaking the rule on purpose. Await signals and frames, not wall-clock sleeps.
