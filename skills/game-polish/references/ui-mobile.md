# Interface on Android

With `ui.md`. The player holds a small screen in one or two hands, often for a minute, often outside and with the sound off. The finger that acts also hides what it touches.
Judge only for the devices in this target's `input` (`.gamekit.json`). With `gamepad` beside `touch`: one clear focused control too, and prompts for the device in use, as in `ui-desktop.md`. Without `touch`: focus instead of touch targets and thumb reach.

## What to look at in a picture
- **Touch**: are targets big enough and apart, does the thumb reach them, and does it cover the play area?
- **Text**: legible at arm's length, in sunlight, on the smallest phone?
- **Edges**: is anything under a cutout, rounded corner or gesture bar? How will it look at 16:9 and 21:9?
- **Room**: one main thing per screen. What could wait for a second page?

## Numbers to start from
At a 720-wide portrait base, 1 dp is about 1.75 to 2 units on typical phones.
- Touch targets: at least 48 dp (about 90 to 96 units), with 8 dp or more between them. The touch area can be larger than the drawing.
- Body text at least 14 to 16 dp (about 28 to 32 units); key numbers 1.5 to 2 times that.
- One-handed portrait play: primary actions in the lower-middle, rarely used ones at the top, nothing vital in the bottom 5%.

## Godot
- Pressed must be visible around a finger. Phones have no hover: nothing may be found only by hovering. Focus matters only for controllers and keyboards.
- Full-screen `Control`s swallow touches: set `mouse_filter` to Ignore on decorative ones.
- Apply safe-area margins in one place, on the root `MarginContainer` (`safe_margins()` in `<kit>/skills/game-build/references/mobile.md`).
- Get to play in one tap, restart in one tap after losing, and put settings behind one icon. The back button does what players expect: closes, then pauses.

## Check
Portrait: 16:9 (`540x960`), 20:9 (`540x1200`) and a square-ish foldable (`840x960`); if tablets matter, `900x1200`. Landscape: the same turned round. Overlaps and gaps nearly always show in one of these.
A desktop picture shows no cutout and no finger. On a device or emulator: `android-test.ps1`, `<kit>/skills/game-verify/references/device.md`.
