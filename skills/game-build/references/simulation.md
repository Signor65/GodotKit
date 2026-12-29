# Simulation: grids, timestep, determinism

## Falling-material grids
- Store cells in one `PackedByteArray` or `PackedInt32Array` indexed `y * width + x`. Not a node, object or dictionary per cell.
- Update in place from the bottom row up, so a grain moves once per step. For sideways moves, alternate or randomise the scan direction by row, or
  the pile leans one way.
- Every move is a swap or a write to an empty cell. Duplicated or lost grains nearly always come from: writing the target without clearing the
  source, two sources choosing the same target (common with separate read and write buffers), a grain processed twice because it moved into
  an unvisited cell, x wrapping to the next row, or input spawning over an occupied cell.
- Invariant: `count_before + spawned - cleared == count_after`, per material. Check it every step in tests and debug builds.
- Skip work that can't change: keep a dirty rectangle or active chunks, wake neighbours when a cell changes, sleep when nothing moved.
  A nearly full board is the worst case for a naive scan and the best case for sleeping.
- Draw it as one image updated once per frame: fill a `PackedByteArray`, `Image.set_data()`, `ImageTexture.update()`. Avoid `set_pixel()` per cell. A shader can map
  material IDs to colours, so only one byte per cell is uploaded.

## Connected regions
- Flood fill with an explicit stack and a visited `PackedByteArray` (not a dictionary, not recursion): simple, and cheap for one query.
- Union-find or run-based labelling: better when every region is needed each step.
- Decide 4- or 8-connectivity and say so. Only relabel when something settled.
- When comparing algorithms, first prove they agree on random boards at several fill levels, then time them on the same boards.

## Timestep
- Rules and simulation go in `_physics_process` at a fixed rate; visuals interpolate. A simulation that needs its own rate gets an accumulator
  with a cap on steps per frame, so one slow frame can't snowball.
- If steps cost more than their share of the frame, `max_physics_steps_per_frame` (default 8) makes things worse before it helps: the game slows down.

## Determinism
- Use one seeded `RandomNumberGenerator` per system, never the global `randf()`. Visual effects get their own, so a particle can't change the game.
- Avoid depending on frame time, on dictionary order from mixed sources, or on node order that can change.
- Integers for rules. Floats are repeatable on one machine and build, but not guaranteed across CPUs.
- Test: same seed and inputs, compare a hash of the state after N steps.

## Going faster, in this order
1. A better algorithm or less work. 2. Typed code, packed arrays, no allocation in the inner loop, local variables instead of members.
3. A lower simulation rate or resolution. 4. `WorkerThreadPool` on independent chunks, never touching the scene tree. 5. GDExtension C++ or a compute shader.
Steps 4 and 5 need a profile showing the cost, and a benchmark on the target hardware.
