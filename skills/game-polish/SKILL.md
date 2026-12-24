---
name: game-polish
description: "Improve how a Godot game looks, sounds and feels: art, colours, UI, HUD, menus, layout, shaders, animation, particles, sound, music, haptics, juice. Use when something looks ugly, cluttered or hard to read, overlaps, sounds annoying or feels flat or unresponsive, when a screenshot should be judged, or when asked to make it prettier or more satisfying."
argument-hint: "[art|ui|critique|feel|audio] [scene, action or screenshot]"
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

`<godot> --path <project> --resolution 540x1200 --fixed-fps 60 --script "${CLAUDE_PLUGIN_ROOT}/scripts/shot.gd" -- --scene=res://main.tscn --frames=30,120 --out=<project>/.godot/godotkit/shots/<name>`

It opens a window briefly and works without the editor. One size is enough for most changes. For layout, compare a compact phone (540x960), a tall one (540x1200) and, if tablets matter, 900x1200. Raise the
resolution only to judge text, clipping or shader detail. Check clipping, overlap, safe areas, contrast, text size and whether touch targets are reachable.

For a state that is hard to reach from a scene file (mid-combo, an open menu, a playing animation), use the live game: `${CLAUDE_PLUGIN_ROOT}/skills/game-verify/references/runtime.md`. Its `get_ui_elements` gives exact rectangles,
which settle overlap questions better than a picture. Several frames of one effect show timing roughly; motion, sound and haptics still need a
person. If nothing can be rendered, say the advice comes from the code only.

## Work
1. Find the one or two problems that hurt most. Polishing everything equally polishes nothing.
2. Make small, visible changes, with values in `@export` so the user can tune them. Match the project's existing style and art notes.
3. Give a starting value and the reason for it, and say what "too much" looks like.
4. Compare before and after with the same scene and frame. Run
   `pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/verify.ps1" -Project <dir> -Mode Quick` after code changes.
5. Never delay the player's next input for an effect, and never cover the thing they need to see.
6. Respect the reduced-motion and haptics settings; add them with the first shake or vibration if they don't exist.

## Done when
The change is visible in a before-and-after image or is ready for the user to feel, its values are easy to tune,
and you have said what you saw and what you couldn't judge.
