# UI and screenshot critique

What holds on every screen. Read it together with the file of the game's first platform: `ui-desktop.md` for Windows, `ui-mobile.md` for Android. They have the sizes, the reach, the input and the pictures to take. For a game with both, judge by the first, then name what the second needs differently.

## Critique a screenshot
Look at the actual image, then work in this order and stop when the list stops being useful:
1. **First glance**: what draws the eye first, second and third? Should it?
2. **State**: can a new player tell what they control, what is good and what is dangerous?
3. **Fit for the platform**: size, reach, density and input, from the platform's file. A layout made for the other platform is a finding, not a style.
4. **Text**: strong enough against every background it can sit on, and large enough for the distance?
5. **Edges and shapes**: what happens at the narrowest and the widest screen the game goes to?
6. **Consistency**: mixed pixel densities, outlines, corner radii, fonts or alignment.
7. **Noise**: what could be removed without losing information?

For each finding give the location, why it hurts play, and a concrete change with a number, worst first, five to seven at most. Say what works, so it
isn't lost. State what one still can't show: motion, response, other screens. Measure sizes against the image's own resolution, and say if
the screen's real size is a guess.

## On every platform
- Contrast: 4.5:1 for text, 3:1 for large text and icons that matter.
- Spacing in one step size (8 units) and its multiples.
- Containers and anchors, not fixed positions. One `Theme` for fonts, colours and `StyleBox`es, with type variations for exceptions.
- Every state that the platform's input has looks different: normal, pressed and disabled always.
- Leave room for text to grow by about 40% if it may be translated.
- The way to play, and to play again after losing, is the shortest one in the menus.
