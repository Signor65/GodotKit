---
name: game-prototype
description: "Build a rough playable that shows whether a game idea or mechanic works, or compare variants side by side. Use for a new unproven idea, 'let me try', 'what if', 'a quick version of', 'mock up', 'experiment with' or 'which one feels better'. Not for finished features in an existing game; that is game-build."
argument-hint: "[plan|build|compare|evaluate] [mechanic or hypothesis]"
---

# Game prototype

Request: $ARGUMENTS

Goal: the shortest route to something playable that answers one question. `plan` stops after the brief.
`build` (the default) goes on to a playable. `compare` puts alternatives behind a switch. `evaluate` judges existing
evidence. If the request only asks for a plan, don't build.

## 1. Brief, in chat, about ten lines
- **Hypothesis**: "Players will find X satisfying because Y." One claim, and it must be possible for it to be false.
- **Player experience**: what someone does and feels in the first 30 seconds.
- **Minimum build**: what is in, and what is deliberately faked or left out.
- **Watch for**: behaviour to observe, such as replaying without being asked, hesitating, or misreading the board.
- **Continue if / stop if**: thresholds set before playing.
- **If it fails**: the first thing to change.

If the request is for the current experiment in the game's `docs/brief.md`, that text is this brief. The first playable of a new game from a document: `/godotkit:game-build`.

If the riskiest question is really technical (can the phone run it?), say so and test that instead.

## 2. Build
- One scene and as few scripts as possible. In an existing game, keep it in `prototypes/<name>/` and don't
  touch production scenes. For a new project: `project.godot`, one scene, portrait if it is for a phone.
- Put every value worth tuning in `@export` variables with ranges, or on keys or sliders while the game runs.
  A prototype with many of them can have the in-game panel (`new-game.ps1 -DevTools`, or `${CLAUDE_PLUGIN_ROOT}/skills/game-verify/references/devtools.md`); ask first, and not for one or two values.
- One action restarts instantly. Seed the randomness, and show the seed if results depend on it.
- Placeholder shapes, but readable: distinct colours and outlines, a clear player object, visible cause and effect.
  Add one cheap feedback cue (flash, scale pop, sound) where the hypothesis is about satisfaction, because a mute
  prototype gives a false negative.
- Use the real input method. For a phone game, that is touch or a mouse standing in for one finger.
- Leave out menus, saves, progression, settings, monetisation, extra content and architecture for later.
- Duplicated or crude code is fine. Label it as a prototype so nobody ships it by accident.

For `compare`, change one thing only, use the same seed and starting state, switch variants with a key in the same
build, and vary which one is tried first.

## 3. Check that it runs
`pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/verify.ps1" -Project <dir> -Mode Quick -Scene <scene>`: Godot exits 0 even when
scripts are broken, so don't trust its exit code. Look at one screenshot (`scripts/shot.gd`, usage in its header) to see that it is readable. To check that the controls respond, drive a few inputs from a
short script, or in the open editor (`${CLAUDE_PLUGIN_ROOT}/skills/game-verify/references/runtime.md`). No test suite for something that may be thrown away. Then give the user the exact command to play it, the controls and what to watch for.

## 4. Decide
Recommend **continue**, **iterate** (name the change), **pivot** (name the new hypothesis) or **discard**, citing
what was observed and by whom. Without a human playtest, say the verdict is open. Automated runs can show that it
works and how it behaves, never that it is fun. When continuing, say what to rewrite and what to keep.

## Done when
It is playable, passes the check, and the user knows how to run it, what to look for and what result means stop.
