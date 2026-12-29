# Inspect

`-Mode inspect -Source <x.py|x.blend|x.glb>` changes nothing but its own run folder. Look at `sheet.png`: front and right side, then
three-quarter and the game's camera, and below them the game's camera at the size the asset has on screen. Give the real camera with `VIEW` in the
generator or `-View yaw=,pitch=,fov=,pixels=`; otherwise the fourth picture is a guess and says so.

A `.blend` is opened with its scripts off and at once saved as a copy in the run folder; the original is never saved. What counts as the asset is the collection `Asset` or `-Collection`; without one, everything visible in renders.
Cameras, lights and objects hidden in renders (such as boolean cutters) are left out and listed.

## What the lines mean
- **Measured, from the exported file**: triangles as drawn, vertices, surfaces, materials, texture sizes, file size. Vertices are more than in Blender's
  statistics, because each hard edge, UV seam and material border splits them. Surfaces are draw calls before Godot batches anything.
- **Estimated**: texture memory (with mipmaps, 1 byte per pixel for ETC2 or ASTC 4x4, 4 uncompressed), and the share of triangles smaller than half a pixel.
  A high share means detail nobody sees: fewer bevel segments, a simpler mesh, or an LOD.
- **Problems** stop an export: missing textures, textures without UV, no faces, limits exceeded, and on parts marked `closed` also open edges, edges with three faces,
  faces that are flipped, doubled or without area, and solids that are inside out.
- **Warnings** need a decision: the same faults on parts that aren't marked closed (planes, leaves and open shells are fine), procedural nodes, wrong colour spaces,
  uneven or negative scale, instances that won't export, modifiers set differently for viewport and render (the viewport's are exported), two parts in the same place.

Don't "fix" scale and rotation with Apply on rigged, animated or parented objects: it moves pivots and breaks animation. Report it to the artist.

Not checked: overlapping UVs, texel density, stretched textures, rig weights, animation quality. Look, or say so.

## What it costs
Weigh numbers by use: how many are on screen, how much of the screen they cover, what else is drawn. For most small games draw calls, transparent layers and
shadow casters hurt before triangles do, on a phone much sooner than on a PC. A PC game can spend more on what is seen up close; the tight list below is for phones and for anything that appears many times.
- Many copies: share one mesh and material, use `MultiMeshInstance3D`, or merge parts that never move separately.
- Several materials that differ only in colour: one material with a small palette texture or vertex colours.
- Seen from near and far: Godot makes LODs at import, on by default. Look at the far one before building your own.
- Transparent or double-sided materials: only where the look needs them.

These are reasons to measure, not verdicts. `godotkit:game-verify` (perf) measures, and only the target hardware settles it.
