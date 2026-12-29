# Art direction

## New look
Offer two or three directions that differ in shape language, light and material, not just palette. For each: a one-line
idea, palette, shapes, what the core object looks like, the hardest asset to make, and the cost for one person. Recommend one.
Pick what one person can produce consistently; a narrow style done fully beats a rich one done halfway.

## Readability order
1. What the player controls. 2. What can hurt or score. 3. Where they can go. 4. Everything else, quieter.
Test it: shrink the screenshot to thumbnail size and turn it grey. The order must survive both.

## Palette
- Assign roles before colours: background, terrain, player, danger, reward, text, disabled. Five to eight colours are usually enough.
- Separate by value (light and dark) first, then hue. Save the most saturated colour for what matters most.
- If colours are game pieces, give each a second cue: a shape, pattern, icon or brightness step. Red with green, and blue with purple, are the usual
  colour-blind failures.
- Keep the palette in one `Theme`, resource or constants file, so a change is one edit.

## Specify what the project needs, briefly
Sprite sizes and pixels per unit, grid, outline (colour, width, or none), light direction, shadow style, material treatment, animation frames and
timing, background contrast, feedback colours, UI spacing. A short `docs/art.md` is worth having once more than a few assets exist.

## Pixel art
One pixel density everywhere, including UI and particles. No rotation or fractional scale without a decision to allow it. Nearest filtering, integer scale.
Two to four frames often suffice when the timing is good.

## Procedural and shaders
- Good for solo work: gradients, noise, signed-distance shapes, palette mapping, dissolve, outline, wobble by vertex offset.
- Cost is pixels covered times texture reads. On phones avoid full-screen passes that read the screen texture (blur, distortion), and stacked transparent layers. On a PC a few are fine: measure them at 1440p or 4K, and give them a switch.
- Expose uniforms with ranges. Add per-object variation from position or an instance uniform, not a new material each.

## Assets and image prompts
For a commissioned or generated asset give: subject, view angle, size in pixels, background, palette hex values, light direction, outline, what to avoid, and the
file name. Ask for one object per image on a flat background, and expect to clean it up.
Record the source, author and licence of every external asset in `docs/credits.md` when it is added. Check that a licence allows commercial use before using it.
