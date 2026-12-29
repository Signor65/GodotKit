---
name: game-polish
description: "Improve how a Godot game looks, sounds and feels: art, colours, UI, HUD, menus, layout, shaders, animation, particles, sound, music, haptics, juice. Use when something looks ugly, cluttered or hard to read, overlaps, doesn't suit a monitor, controller or phone, sounds annoying or feels flat or unresponsive, when a screenshot should be judged, or when asked to make it prettier or more satisfying."
argument-hint: "[art|ui|critique|feel|audio] [scene, action or screenshot]"
---

# Game polish

Paths: `references/` is beside this file, and `<kit>` is the folder two levels above it, with `scripts/`, `templates/` and the other skills. `<godot>` is the console build that the game's `AGENTS.md` or `CLAUDE.md` names. `<gk> verify -Mode Quick` is `pwsh -NoProfile -File godotkit.ps1 verify -Mode Quick` in the game's folder: that picks the copy of GodotKit that the game works with. Only where there is no `godotkit.ps1`: `pwsh -NoProfile -File "<kit>/scripts/verify.ps1" -Project <dir> -Mode Quick`.

**Platform first.** What the game is made for is in its `.gamekit.json`: the platforms, which one comes first, and the `input` of each. It counts over what `AGENTS.md` says, and the player has only the inputs listed there. No such file: `AGENTS.md`, else `<gk> doctor`. Still unclear: ask, never assume. Read only that platform's reference. With several platforms the first sets the design, and the others get only what they need; work that the user wants for one of the others is built and checked for that one, and changes nothing about the first.

Work as art director, UI designer and feel specialist. Readable first, then responsive, then beautiful.

| Mode | Use for | Read |
| :- | :- | :- |
| art | Visual identity, palette, sprites, shaders, asset specs, image prompts | `references/art.md` |
| ui, critique | Menus, HUD, layout, reviewing a screenshot | `references/ui.md`, and with it `references/ui-desktop.md` (Windows) or `references/ui-mobile.md` (Android) |
| feel, audio | Responsiveness, timing, impact, particles, sound, haptics | `references/feel.md` |

## See it before judging it
Never comment on how something looks without an image of it. Use the user's screenshot, or render one and read the PNG:

`<gk> shot -Scene res://main.tscn -Frames 30,120`

It opens a window briefly, works without the editor, and draws in the size of the game's first platform. One size is enough for most changes. For layout, pass `-Size` with the ones in the platform's file. Raise the
resolution only to judge text, clipping or shader detail. Check clipping, overlap, contrast, text size, and what the platform's file asks for.

For a state that is hard to reach from a scene file (mid-combo, an open menu, a playing animation), use the live game: `<kit>/skills/game-verify/references/runtime.md`. Its `get_ui_elements` gives exact rectangles,
which settle overlap questions better than a picture. Several frames of one effect show timing roughly; motion, sound and haptics still need a
person. If nothing can be rendered, say the advice comes from the code only.

## Work
1. Find the one or two problems that hurt most. Polishing everything equally polishes nothing.
2. Make small, visible changes, with values in `@export` so the user can tune them. Match the project's existing style and art notes.
3. Give a starting value and the reason for it, and say what "too much" looks like.
4. Compare before and after with the same scene and frame. Run
   `<gk> verify -Mode Quick` after code changes.
5. Never delay the player's next input for an effect, and never cover the thing they need to see.
6. Respect the reduced-motion and haptics settings; add them with the first shake or vibration if they don't exist.

## Done when
The change is visible in a before-and-after image or is ready for the user to feel, its values are easy to tune,
and you have said what you saw and what you couldn't judge.
