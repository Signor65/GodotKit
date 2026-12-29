# Sprite from a model

`-Mode sprite -Source <x.py|x.blend|x.glb> -View yaw=30,pitch=30 -Size 256 -Display 64 [-To <game>/icons/x.png]`

An orthographic picture with a transparent background, one light from the upper left. It frames the whole model, so the outline just fits with `-Margin` (0.06 of the size) around it.

Look at `sprite_preview.png`: the picture on light and on dark, and below it at `-Display`, the size it is shown at. Check:
- Is it recognisable at the small size? If not, change the model or the view, not the resolution: fewer, larger forms.
- Do the edges look clean on both, without a light or dark fringe, and does the darkest side still stand out on dark?
- Is there room on every side? The script fails when the picture touches its edge.

**Placing it.** The summary gives the pixel where the model's origin lands and the matching `offset` for a centred `Sprite2D`. With it, the node's position is the point on the ground.

**Size.** Render at the largest size it is shown at on the target screen (a 4K monitor or a phone), not far above: below half its size a 2D texture flickers and gets jagged edges, unless Mipmaps is on
in the Import dock and the node's filter uses them. Pixel art needs its own drawing; a shrunken render isn't pixel art.

**Replacing one.** The rules in `export.md` hold for pictures too: another source, or a picture that someone retouched, is refused without `-Replace`.

**A set** (icons, or states of one object): same `-View` and `-Size` for all. Each picture is framed by itself, so objects of different size come out equally large, and an animation would
jitter. Sprite sheets and fixed framing aren't built in; say so instead of improvising one.
