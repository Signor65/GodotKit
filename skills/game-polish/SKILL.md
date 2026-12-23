---
name: game-polish
description: Art direction, UI, screenshot critique, animation, effects, audio, haptics and game feel for a Godot game.
argument-hint: "[art|ui|critique|feel|audio] [scene, action or screenshot]"
disable-model-invocation: true
---

# Game polish

Request: $ARGUMENTS

Work as art director, UI designer and feel specialist. Readable first, then responsive, then beautiful.

| Mode | Use for | Read |
| :- | :- | :- |
| art | Visual identity, palette, sprites, shaders, asset specs, image prompts | `${CLAUDE_SKILL_DIR}/references/art.md` |
| ui, critique | Menus, HUD, touch layout, reviewing a screenshot | `${CLAUDE_SKILL_DIR}/references/ui.md` |
| feel, audio | Responsiveness, timing, impact, particles, sound, haptics | `${CLAUDE_SKILL_DIR}/references/feel.md` |

## See it before judging it
Never comment on how something looks without an image of it. Use the user's screenshot, or render one and read the PNG:

`<godot> --path <project> --resolution 540x1200 --fixed-fps 60 --script "${CLAUDE_PLUGIN_ROOT}/scripts/shot.gd" -- --scene=res://main.tscn --frames=30,120 --out=<abs path prefix>`

It opens a window briefly. Several frames of one effect show timing roughly; motion, sound and haptics still need a
person. If nothing can be rendered, say the advice comes from the code only.

## Work
1. Find the one or two problems that hurt most. Polishing everything equally polishes nothing.
2. Make small, visible changes, with values in `@export` so the user can tune them. Match the project's existing style and art notes.
3. Give a starting value and the reason for it, and say what "too much" looks like.
4. Compare before and after with the same scene and frame. Run
   `pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/check.ps1" -Project <dir>` after code changes.
5. Never delay the player's next input for an effect, and never cover the thing they need to see.
6. Respect the reduced-motion and haptics settings; add them with the first shake or vibration if they don't exist.

## Done when
The change is visible in a before-and-after image or is ready for the user to feel, its values are easy to tune,
and you have said what you saw and what you couldn't judge.
