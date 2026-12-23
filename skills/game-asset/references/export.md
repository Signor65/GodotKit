# Export

`-Mode export -Source <x.py|x.blend> -To <game>/assets/<name>.glb` builds in a run folder and copies the finished file in one step, only after every check passed.
A failure leaves the file in the game as it was. The replaced version stays in the run folder as `previous.glb`.

## Where things live
- **Art folder next to the game**, for example `C:\Dev\MyGame-art\` beside `C:\Dev\MyGame\`: generators, `.blend` files, texture sources, licences. Version it if the
  game is versioned; ask before adding Git LFS or a new repository.
- If it has to be inside the game's repository: one folder with an empty `.gdignore` file. Otherwise Godot imports every `.blend` in it, and ships the result.
- `.asset/` in the art folder holds the runs: previews, copies, logs. Git ignores it and it can be deleted.
- **In the game**: one file per use, a `.glb` for 3D or a `.png` for 2D, with its `.import` file committed. Not both the `.blend` and the `.glb`.
- External textures, fonts or models: author, source and licence in `docs/credits.md`.

## Names are the contract
Scenes and import settings refer to the file by path and UID, and to its nodes and materials by name. Keep the path, and keep the names.
The script refuses to replace a file that it didn't make from this same source, or one whose nodes or materials would disappear. `-Replace` overrides that:
use it when the user agreed or after you moved the source, and then repair the scenes that used the old names.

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
