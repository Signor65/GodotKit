# Create a model

## Brief first, in a few lines
Take these from the game where you can (camera node, existing assets, `docs/art.md`), and state what you assumed:
- What it is, what the player must read from it, and which part moves.
- Camera: yaw, pitch, field of view, and how many pixels the asset covers on the target phone.
- Size in metres (1 Blender unit is 1 metre unless the game has another convention), origin, which side is the front.
- Palette with hex values, one or two materials, what may be the brightest or most saturated spot.
- Limits for this asset. They are this asset's targets, not Android's.

## The generator
One `.py` per asset in the game's art folder, next to the game (see `export.md`). Start from
`${CLAUDE_SKILL_DIR}/examples/sand_dispenser.py`: read it once, then write what this asset needs. The contract is small:

- `PARAMS`: a dict of defaults. `-Set width=0.9` overrides one, read as the default's type.
- `build(p)`: makes the objects and returns the list to export. Check ranges and `raise ValueError` with the allowed ones.
- `VIEW = {"yaw":, "pitch":, "fov":, "pixels":}`: the game's camera. `LIMITS = {"triangles":, "materials":, "texture":}`: more than this fails.
- `ob["closed"] = True` on every solid part: holes, doubled or flipped faces then stop the export.

It starts in an empty scene. The runner adds the lights, cameras, pictures, checks and export: don't put those in the generator, and don't write a modelling
library around it. A helper shared by several assets may be a module in the same folder.

- Axes: front is -Y, up is +Z. In Godot that becomes front +Z, up +Y.
- A part that moves is its own object with its origin on the hinge and no rotation when at rest, so the game only sets one angle.
- Prefer `bmesh`, curves, modifiers and `bpy.data`. If only an operator will do it, set the mode, selection and active object first, or use `bpy.context.temp_override`.
- Stable, plain names for objects and materials: scenes refer to them. Avoid endings such as `-col`, `-rigid` or `-noimp`, which Godot obeys.
- Modifiers are applied in the export only, with their viewport settings. Set `levels` and `render_levels` of a Subdivision modifier to the same number. Instances made by Geometry Nodes aren't exported: add Realize Instances.

## Looking up Blender's API
`pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/blender-api.ps1"` answers from the installed Blender without starting it. Use it for names, arguments and sockets you aren't sure of, and after an error. Not for calls you know.

- `-Type BevelModifier -Member segments`, `-Operator export_scene.gltf -Member export_apply`, `-Symbol bmesh.ops.bevel`, `-Symbol mathutils.Vector.slerp`, `-Search "weighted normal"`
- `-Node ShaderNodeBsdfPrincipled` lists sockets with index, type and default. Sockets that depend on a setting: `-Node ShaderNodeMix -Set data_type=RGBA`.
- `-CheckScript <generator.py>` compares a script's operators, keywords, enum values, node types and socket names with this Blender, without running it. Worth it for a new generator with nodes or
  exporter arguments. It is no replacement for `-Mode inspect`, which really runs it.
- `UNKNOWN (inconclusive)`, in JSON `conclusive: false`: the data never has such names (panels, `bpy.app`, `bpy.data...`, `gpu`, `bpy_extras`, sockets of node groups), so it doesn't mean that Blender lacks them. Look in the official docs
  or try it. "Not checked" from `-CheckScript` is the same: neither right nor wrong.
- Exit code 3: run the command that the answer gives (once per Blender version, a few seconds). One question per call.
- If Pyright checks `.py` files here, its types may be missing or incomplete for this Blender: this lookup and `-Mode inspect` count, not its complaints about `bpy`.

## Shape
1. **Silhouette first.** Block out the large forms and look at the sheet. At actual size (the strip below the four views), can you tell what it is and where
   the active part is? A face that points at the ground, or a plate seen edge-on from the game camera, is the usual fault.
2. **Then secondary forms with a purpose**: a rim that says "put it in here", a hinge, a few large bolts. Exaggerate; true-to-life detail vanishes on a phone.
3. **One bevel width** over the whole asset, about 1 to 2% of its height, two segments. It catches light and hides hard edges better than extra geometry.
   A bevel wider than half the shortest edge next to it collapses faces; the check reports them as degenerate.
4. Build one solid where you can (stacked cross-sections, extrusions, insets), not a heap of boxes pushed into each other. A few deliberate overlaps are fine.
5. Shade smooth plus a Weighted Normal modifier, so that large faces look flat and only bevels turn.
6. No subdivision for its own sake, no detail smaller than a pixel or two at game size.

## Material
- Principled BSDF with plain values, or image textures into Base Color, Metallic, Roughness, Normal, Alpha and Emission. Nothing else is sure to survive glTF.
- Separate parts by lightness first, then hue. One metal and one paint often suffice.
- Noise, ramps and other procedural nodes don't export. Bake them to an image or drop them. Colour images are sRGB; normal, roughness and metallic are Non-Color.
- Turn on Backface Culling, unless both sides are meant to show.
- A texture needs a UV map. Reuse one atlas for a family of assets; add normal maps only where the camera comes close.

## Rounds
Round 1: silhouette, camera view and gross errors. Round 2: the one or two largest remaining problems. More only if the user asks. For variants, change parameters, not copies of the file.

To finish it by hand instead, `-Mode promote` saves an editable `.blend` in the art folder, which then becomes the source: see "Whose file is it" in `export.md`.
Never point the user at `model.blend` in the run folder for that. It is temporary.
