# Verify in Godot

A Blender picture says nothing about the game. Three steps, no Blender needed:

1. **Import and compare**: `-Mode verify -Project <game> -Asset res://assets/x.glb -Scene res://props/x.tscn`. It imports the file and compares every node with what the file holds:
   its place in the tree, position, rotation and scale, and each mesh's size, surfaces, triangles, material names and textures. With `-Scene` it also fails when the wrapper refers to nodes that are gone.
   Check the printed sizes and pivots yourself: is it the right height for this game, is the origin where it stands, is the asymmetric part in front (+Z)?
2. **Behaviour**: for a moving part, a short test in the game (`test/test_x.gd`, see `<kit>/skills/game-verify/references/testing.md`): instantiate the wrapper, move the part, assert that the pivot stayed
   and the far edge went the right way. Then `verify.ps1 -Mode Full`.
3. **Look**: the real scene and camera, or a small stage scene that inherits it, with
   `<godot> --path <game> --resolution 1280x720 --fixed-fps 60 --script "<kit>/scripts/shot.gd" -- --scene=res://<scene>.tscn --frames=30 --out=<dir>/x`
   Show it at rest and in its moved state, at the game's distance. Look for: readable at that size, right colours under the game's light, faces missing, black or
   shimmering surfaces, floating or sunk into the floor.

If Godot's picture differs from the sheet: colours follow the game's light, sky and tonemap; missing faces are flipped or one-sided; a dark metal has nothing to reflect (add a sky or lower
Metallic); a size that is off by a constant factor is Root Scale in the Import dock.

After a re-export, repeat step 1, and check that the wrapper's own values are still there.

## What a pass means
That Godot holds what the file holds, whoever made the file. Not that it looks right, or that the file is what you meant.
- **Allowed for**, with a NOTE: Root Scale, nodes skipped in the import settings, materials replaced by the game's own or extracted to files, and names with an instruction for Godot (`-col`, `-noimp`), whose node isn't compared.
- **Fails, and may be intended**: anything an import script changes. The output names the script.
- **Only partly**: rigs. The names of bones and meshes are checked, their positions aren't.
- **Not at all**: UVs, normals, texture contents, colours and other material values, animations, shape keys, LODs. Two materials with one name can't be told apart.
- With the wrapper: nodes that the scene file changes, and that every node of the model is there. Paths in scripts, such as `$Model/Gate`, only show in step 2.

The open editor (`godotkit:game-verify` (runtime)) helps only when the question is about the running game. An emulator picture shows that it starts and renders, not how fast a phone is. For a Windows game, `windows-test.ps1` shows the exported build.
