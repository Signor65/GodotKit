---
name: game-asset
description: "Make, inspect, export and verify 3D models, rendered sprites and icons for a Godot game with Blender in the background. Use when asked for a model, a prop, a sprite or icon rendered from 3D, or for work on a .blend or .glb file. Not for drawn, procedural or shader art; that is game-polish."
argument-hint: "[doctor|create|inspect|export|verify|sprite|promote] [asset, file or question]"
---

# Game asset

Paths: `references/` is beside this file, and `<kit>` is the folder two levels above it, with `scripts/`, `templates/` and the other skills. `<godot>` is the console build that the game's `AGENTS.md` or `CLAUDE.md` names. `<gk> verify -Mode Quick` is `pwsh -NoProfile -File godotkit.ps1 verify -Mode Quick` in the game's folder: that picks the copy of GodotKit that the game works with. Only where there is no `godotkit.ps1`: `pwsh -NoProfile -File "<kit>/scripts/verify.ps1" -Project <dir> -Mode Quick`.

**Platform first.** What the game is made for is in its `.gamekit.json`: the platforms, which one comes first, and the `input` of each. It counts over what `AGENTS.md` says, and the player has only the inputs listed there. No such file: `AGENTS.md`, else `<gk> doctor`. Still unclear: ask, never assume. Read only that platform's reference. With several platforms the first sets the design, and the others get only what they need; work that the user wants for one of the others is built and checked for that one, and changes nothing about the first.

Optional: a game needs none of this, and drawn or procedural 2D art belongs in `godotkit:game-polish` (art). Blender runs in the
background through one script, in batches: it builds, checks, measures and draws, and prints a summary with paths.

`<gk> asset -Mode <mode> ...`

| Mode | Use for | Script | Read first |
| :- | :- | :- | :- |
| doctor | Is Blender there, and does it work? | `-Mode doctor` | |
| create | A new model or variant | write a generator, then `-Mode inspect -Source x.py` | `references/create.md` |
| inspect | Shape, shading, scale, cost of a .py, .blend or .glb | `-Mode inspect -Source <file>` | `references/inspect.md` |
| export | Put a GLB in the game, or update one | `-Mode export -Source <file> -To <game>/assets/x.glb` | `references/export.md` |
| verify | Did it arrive right, and how does it look in the game's camera? | `-Mode verify -Project <game> -Asset res://assets/x.glb` | `references/verify.md` |
| sprite | A transparent PNG of a model | `-Mode sprite -Source <file>` | `references/sprite.md` |
| promote | Finish a generated model by hand | `-Mode promote -Source <run>/model.blend -To <art>/x.blend` | "Whose file is it" in `references/export.md` |

Without a mode, infer it. "Make me an X for the game" is create, export and verify. All options: the comment at the top of the script.
Everything but verify needs Blender. If it is missing, say so, and still offer verify: that needs only Godot and the GLB in the game.
Don't install, update or download Blender, or `pip install bpy`. If several are found, ask which.

## Rules
- **Whose file is it?** `.py` generators are ours to edit. A `.blend` outside `.asset` belongs to its artist: the script reads it and works on a copy,
  and you never save, rename or overwrite it. `model.blend` in a run folder is temporary: before anyone edits it by hand, promote it. From then on the
  promoted file is the source, and the generator isn't.
- Run only scripts that you wrote or the user trusts. Blender's flags don't sandbox a script. No downloaded scripts, assets or services.
- Nothing reaches the game unless its checks pass. If the script refuses to replace a file, settle each reason it lists before `-Replace`, which
  overrides all of them. If the file is one that someone edited, ask first. "Changed while this ran" needs a new run, not `-Replace`.
- Look at `sheet.png` once per round before judging. Read the summary, not `report.json` or the log, unless something is unclear.
  Never print vertices or whole scenes.
- At most two rounds of visual corrections, the largest problem first. Stop early when the brief is met.
- Characters, complex rigs and hero pieces need an artist. Offer preparation, variants, clean-up, baking, previews and checks instead,
  and don't promise that a generated model looks finished.

## Done when
The asset passed its checks, you looked at it (in the game's camera for anything that is in the game), and you gave the paths, the measured numbers,
what is only estimated, and what you didn't check, such as the target hardware.
