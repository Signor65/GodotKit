---
name: game-asset
description: Make, inspect, export and verify 3D models and rendered sprites for a Godot game with Blender in the background.
argument-hint: "[doctor|create|inspect|export|verify|sprite] [asset, file or question]"
disable-model-invocation: true
---

# Game asset

Request: $ARGUMENTS

Optional: a game needs none of this, and drawn or procedural 2D art belongs in `/godotkit:game-polish art`. Blender runs in the
background through one script, in batches: it builds, checks, measures and draws, and prints a summary with paths.

`pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/asset.ps1" -Mode <mode> ...`

| Mode | Use for | Script | Read first |
| :- | :- | :- | :- |
| doctor | Is Blender there, and does it work? | `-Mode doctor` | |
| create | A new model or variant | write a generator, then `-Mode inspect -Source x.py` | `${CLAUDE_SKILL_DIR}/references/create.md` |
| inspect | Shape, shading, scale, Android cost of a .py, .blend or .glb | `-Mode inspect -Source <file>` | `${CLAUDE_SKILL_DIR}/references/inspect.md` |
| export | Put a GLB in the game, or update one | `-Mode export -Source <file> -To <game>/assets/x.glb` | `${CLAUDE_SKILL_DIR}/references/export.md` |
| verify | Did it arrive right, and how does it look in the game's camera? | `-Mode verify -Project <game> -Asset res://assets/x.glb` | `${CLAUDE_SKILL_DIR}/references/verify.md` |
| sprite | A transparent PNG of a model | `-Mode sprite -Source <file>` | `${CLAUDE_SKILL_DIR}/references/sprite.md` |

Without a mode, infer it. "Make me an X for the game" is create, export and verify. All options: the comment at the top of the script.
If Blender is missing, say so and stop. Don't install, update or download it, or `pip install bpy`. If several are found, ask which.

## Rules
- **Whose file is it?** `.py` generators are ours to edit. A `.blend` belongs to its artist: the script opens a copy, and you never
  save, rename or overwrite the original. If a model was built by a generator and then edited by hand, the `.blend` is the source from then on.
- Run only scripts that you wrote or the user trusts. Blender's flags don't sandbox a script. No downloaded scripts, assets or services.
- Nothing reaches the game unless its checks pass. If the script refuses to replace a file, find out why before `-Replace`.
- Look at `sheet.png` once per round before judging. Read the summary, not `report.json` or the log, unless something is unclear.
  Never print vertices or whole scenes.
- At most two rounds of visual corrections, the largest problem first. Stop early when the brief is met.
- Characters, complex rigs and hero pieces need an artist. Offer preparation, variants, clean-up, baking, previews and checks instead,
  and don't promise that a generated model looks finished.

## Done when
The asset passed its checks, you looked at it (in the game's camera for anything that is in the game), and you gave the paths, the measured numbers,
what is only estimated, and what you didn't check, such as a real phone.
