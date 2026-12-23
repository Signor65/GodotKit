# UI and screenshot critique

## Critique a screenshot
Look at the actual image, then work in this order and stop when the list stops being useful:
1. **First glance**: what draws the eye first, second and third? Should it?
2. **State**: can a new player tell what they control, what is good and what is dangerous?
3. **Touch**: are targets big enough and apart, does the thumb reach them, and does it cover the play area?
4. **Text**: legible at arm's length, and strong enough against every background it can sit on?
5. **Edges**: is anything under a cutout, rounded corner or gesture bar? How will it look at 16:9 and 21:9?
6. **Consistency**: mixed pixel densities, outlines, corner radii, fonts or alignment.
7. **Noise**: what could be removed without losing information?

For each finding give the location, why it hurts play, and a concrete change with a number, worst first, five to seven at most. Say what works, so it
isn't lost. State what one still can't show: motion, response, other screens. Measure sizes against the image's own resolution, and say if
the device density is a guess.

## Numbers to start from
At a 720-wide portrait base, 1 dp is about 1.75 to 2 units on typical phones.
- Touch targets: at least 48 dp (about 90 to 96 units), with 8 dp or more between them. The touch area can be larger than the drawing.
- Body text at least 14 to 16 dp (about 28 to 32 units); key numbers 1.5 to 2 times that.
- Contrast: 4.5:1 for text, 3:1 for large text and icons that matter.
- Spacing in one step size (8 units) and its multiples.
- One-handed portrait play: primary actions in the lower-middle, rarely used ones at the top, nothing vital in the bottom 5%.

## Godot
- Containers and anchors, not fixed positions. One `Theme` for fonts, colours and `StyleBox`es, with type variations for exceptions.
- Every button has normal, pressed and disabled states; pressed must be visible around a finger. Phones have no hover. Focus matters only for controllers and keyboards.
- Full-screen `Control`s swallow touches: set `mouse_filter` to Ignore on decorative ones.
- Apply safe-area margins in one place, on the root `MarginContainer`.
- Leave room for text to grow by about 40% if it may be translated.
- Menus: get to play in one tap, restart in one tap after losing, and put settings behind one icon.

## Check
Render 16:9 (`540x960`), 20:9 (`540x1200`) and a square-ish foldable (`840x960`). Overlaps and gaps nearly always show in one of these.
