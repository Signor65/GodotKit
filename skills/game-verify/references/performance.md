# Performance

Budget: 16.67 ms per frame at 60 FPS for everything, 11.1 ms at 90 Hz, 8.3 ms at 120 Hz. On a phone aim for about 70% of that, because heat lowers clock
speeds after a few minutes. Default target: steady 60 FPS on a mainstream Android phone.

## Method
1. **Scenario**: a scene and seed that show the problem every time, including the worst case (full board, most particles). Build a small
   benchmark scene if the game can't start in that state.
2. **Baseline** with `bench.gd`: at least 300 frames after warm-up, three runs. The spread between runs is the noise; a smaller difference isn't a result.
3. **Find the bottleneck before changing anything.** Compare:
   - headless against windowed: a similar time means scripts or simulation; much slower windowed means rendering.
   - half the grid, cells or particles: does the time follow?
   - half the resolution: faster means fill rate (overdraw, shaders).
   Then time the suspects with `Time.get_ticks_usec()` around them. With the editor open, its profiler names the slowest functions (`runtime.md`, Profiler).
   For one system's cost in every run, add a custom monitor (`bench.gd` header).
4. **Smallest change** that removes the bottleneck. One at a time.
5. **Same benchmark again**, then check that behaviour is unchanged (state hash or test) and take a screenshot if rendering changed.
6. **Report** p50, p95, p99, max and frames over budget before and after, with scene, seed, machine and build type. Not average FPS.

Name what was measured: headless throughput (simulation cost only), desktop frame time, GPU time (only from `gpu_ms` or the visual profiler, never derived from CPU time), or a real phone.
How fast a `--fixed-fps` run finishes isn't a frame rate.

## On the phone
A phone decides, and early: in the first phase that can show the worst case, and before expensive effects, finer simulation or more of anything are added. With the in-game tools in the game (`devtools.md`) and a scenario for its worst moment:

```
pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/perf-phone.ps1" -Project <dir> -Serial <serial> -Install -Scenario <worst>,<ordinary> -Vary 'sand.columns=108,120,144' -Repeat 2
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

**A miss** isn't fixed in passing. Report the highest value that holds and what costs the time, and offer an optimisation round of its own: same scenarios before and after, the rules unchanged (state hash). Until then use the highest value that holds as the default.

## Traps
- A `--script` run that hits an error before `quit()` never exits. Give your own scripts `--quit-after <frames>` and a command timeout. A long loop inside one
  frame isn't stopped by `--quit-after`, so also check the clock in the loop.
- Without `--fixed-fps`, frames are paced even in headless, and an empty scene shows about 7 ms. `bench.gd` reports `"paced": true` when that happens.
- `Performance.TIME_PROCESS` isn't a per-frame sample. Don't build percentiles from it.
- Editor and debug builds run GDScript slower than release. Compare like with like.
- A desktop CPU is several times faster than a mid-range phone. 6 ms on a desktop can miss the budget on a phone, so treat desktop numbers as relative.
- The first use of a material or particle can compile a shader. Measure it separately from steady state.

## Comparing algorithms
Put both behind the same function signature. Check that they give the same answers on random inputs across sizes and fill levels, including empty, full and
one big region. Time each on the same prebuilt inputs in one process, alternating the order, with a warm-up and enough repeats for each sample to last over 1 ms. Report
the median and p95 per size, where they cross over, memory, and code complexity. Recommend for the game's real size and not for the largest tested.

Keep the whole comparison to about a minute: the game's grid size and one larger, four or five fill patterns, and 20 to 50 samples each. Print each row as it is
measured. Put throwaway benchmark files in a temp folder, not in or beside the project. Run timing cases one after another, never in parallel, because they would slow each other down.

## Usual causes
| Symptom | Look at |
| :- | :- |
| Time grows with filled cells | Per-cell function calls, dictionaries as sets, full-grid scans of settled cells, flood fill repeated per cell |
| Time grows with grid size only | `set_pixel` per cell, full texture rebuild, no dirty region |
| Regular spikes | Allocation or `duplicate()` per step, region relabelling, saves on the main thread |
| Spiral into slow motion | Several physics steps per frame because one step is over budget |
| GPU-bound | Overdraw, screen-reading shaders, large transparent sprites, too high a render scale |
| Many draw calls | Materials or textures that break batching; use atlases, or `MultiMeshInstance2D` |
| Slower over time | Leaked nodes, growing arrays, tweens or timers never killed, or heat on a phone |
| Slow start | Large uncompressed textures, everything preloaded, shader compilation |

## Fix order
Do less (sleep, dirty regions, lower rate), then a better algorithm, then packed arrays and typed code with calls inlined in the hot loop, then move work to a shader, then threads, then C++.
The last two need evidence from a phone.

Battery: cap menus at 30 FPS or use low-processor mode, and stop simulating when settled. For heat, compare the first and tenth minute on a device.
