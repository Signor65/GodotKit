# Export

`-Mode export -Source <x.py|x.blend> -To <game>/assets/<name>.glb` builds in a run folder and copies the finished file in one step, only after every check passed.
A failure leaves the file in the game as it was. The version that was there stays in the run folder as `previous.glb`.

## Where things live
- **Art folder next to the game**, for example `C:\Dev\MyGame-art\` beside `C:\Dev\MyGame\`: generators, `.blend` files, texture sources, licences. Version it if the
  game is versioned; ask before adding Git LFS or a new repository.
- If it has to be inside the game's repository: one folder with an empty `.gdignore` file. Otherwise Godot imports every `.blend` in it, and ships the result.
- `.asset/` in the art folder holds the runs: previews, `model.blend`, `model.glb`, logs. All of it is temporary, and Git ignores it. The last five runs of an asset are kept,
  and any that still runs or whose `.blend` was saved by hand (the script then warns: promote that file).
- **In the game**: one file per use, a `.glb` for 3D or a `.png` for 2D, with its `.import` file committed. Not both the `.blend` and the `.glb`.
- External textures, fonts or models: author, source and licence in `docs/credits.md`.

## Whose file is it
| Source | Who edits it | How it changes |
| :- | :- | :- |
| Generator `.py` | You | Edit it and export again. Hand edits to its output are lost, so the script refuses to export over them. |
| Artist's `.blend` | The artist | Only the artist saves it. The script reads it and exports. |
| Generated, then finished by hand | The user, from promote on | `-Mode promote -Source <run>/model.blend -To <art>/x.blend`, or `-Source x.py` to build it afresh. Then export the `.blend`; the generator is history. |

Promote never overwrites, with no way to force it. The new file has the model in a collection `Asset`, ready to export. Relative links to textures and libraries are adjusted to the new
folder, and pictures that existed only in memory or in the run folder go inside the file. It warns about links that lead nowhere. The first export of the promoted file over the old GLB needs `-Replace`, because its
source is another one; the names are the same, so it should list no other reason.

## Paths are the contract
Scenes and import settings refer to the file by path and UID, and to what is in it by node path and material name. Keep all of them. Without `-Replace` the script refuses, and lists every reason:
- a node path is gone, also when the node only got another parent, or changed what it is (mesh, empty, bone, collision). Paths are compared as Godot makes them, with its numbers for equal names;
- a material name is gone;
- the file comes from another source, or was changed after it was published, or wasn't made by this script. A file from GodotKit 2.2.0 has no fingerprint: if nobody edited it, `-Replace` once.

More nodes, children and materials are fine. Use `-Replace` when the user agreed to every line, or after you moved the source, and then repair the scenes. The summary repeats what was overridden.

**Not noticed**: which surface has which material (an override by surface number may land on another one), animation and shape key names, and a pivot or size that changed. Look at the summary and verify.

**While it runs**: the file is compared again just before it is replaced, and exports to one file take turns. If it changed, appeared or was removed meanwhile, nothing is written, also with `-Replace`. Run it again.
Only a program other than this script that saves in the last instant can still be overwritten; `previous.glb` then holds the version before.

**What the file says**: the source's file name, a short hash of its path, the kind, Blender's version, `-Set` values without paths, and the fingerprint. No folder names. The path counts from the game, so game and art folder can move together;
moving only one, or a source on another drive whose letter changes, makes it another source. A substitute drive or link to the same folder also counts as another path.

## The game's side goes in a wrapper scene
`props/dispenser.tscn`, with the imported scene as a child:

```
Dispenser (Node3D, dispenser.gd)     behaviour, @export values
├─ Model (instance of dispenser.glb)
├─ Body (StaticBody3D + BoxShape3D)  a few simple shapes, not the render mesh
└─ Outlet (Marker3D)                 sockets, effects, sound
```

The script reaches in by name (`$Model/Gate`) and changes only transforms and material overrides. Everything else stays outside `Model`, so that a new export can replace
it. Don't edit files in `.godot/imported`, and don't save the imported scene over itself. Game-wide import choices (materials, LODs, compression) belong in the Import dock.

## What the exporter is told
GLB, only the asset's objects, modifiers applied, Y up, no cameras, lights, custom properties or Draco compression (Godot can't read it); animations only if there are any. Tangents come from
Godot's import. Objects with shape keys keep them, and then their modifiers are not applied: the script warns.

Then verify: `verify.md`.
