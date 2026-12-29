# Android behaviour

How a phone game takes touch, fits the screen and survives being interrupted. How it should look and read: `<kit>/skills/game-polish/references/ui-mobile.md`.
**Only the devices in this target's `input` count** (`.gamekit.json`). With `gamepad` or `keyboard-mouse` beside `touch` or instead of it: also "Mouse, keyboard and controller" and "Menus without a mouse" in `desktop.md`, for that device. Without `touch`: no gestures or on-screen controls; the screen and lifecycle below still hold.

## Touch
- Handle either touch events or mouse events for the same action. `emulate_mouse_from_touch` is on by default, so handling both fires twice on a phone.
- Track `InputEventScreenTouch.index`; ignore extra fingers or define what they do. Handle `canceled` like a release that does nothing.
- Convert positions: `get_canvas_transform().affine_inverse() * event.position` for world space.
- Give immediate feedback on touch down, act on touch up where a mistake is costly, and let the player slide off to cancel. Set drag thresholds as a physical
  size (about 2 to 3 mm), not raw pixels.
- Keep the active area away from the bottom and side edges, where system gestures start.
- `VirtualJoystick` is built in from 4.7, so don't write one.

## Screens
- Base 720x1280 portrait, stretch `canvas_items`, aspect `expand`. Phones run from 16:9 to about 21:9, and foldables are nearly square. Anchor UI with containers.
- Keep controls inside the safe area, recalculated when the viewport's `size_changed` fires:

```gdscript
## Left, top, right, bottom margins in canvas units.
func safe_margins() -> Vector4:
	var window := Vector2(DisplayServer.window_get_size())
	var origin := Vector2(DisplayServer.window_get_position())
	var safe := Rect2(DisplayServer.get_display_safe_area())
	var to_canvas := get_viewport().get_visible_rect().size / window
	var near := (safe.position - origin).max(Vector2.ZERO) * to_canvas
	var far := (window - (safe.end - origin)).max(Vector2.ZERO) * to_canvas
	return Vector4(near.x, near.y, far.x, far.y)
```

## Lifecycle
- Android can kill a paused app without warning. Save in `_notification()` on `NOTIFICATION_APPLICATION_PAUSED`, and also at meaningful moments.
  `NOTIFICATION_WM_CLOSE_REQUEST` never arrives on mobile.
- Pause gameplay on `NOTIFICATION_APPLICATION_PAUSED` or `NOTIFICATION_APPLICATION_FOCUS_OUT`, and come back to a pause screen, not live action.
- Back button: set `application/config/quit_on_go_back=false` and handle `NOTIFICATION_WM_GO_BACK_REQUEST`: close a dialog, then pause, then quit from the main menu.
- Don't use real time for countdowns that shouldn't run while the app is away.
- What to write and how: `saves.md`.

## Memory, heat and battery
- Phones slow down after minutes under load. Leave room (`<kit>/skills/game-verify/references/performance.md`), cap still menus at 30 fps, and stop simulating what has settled.
- A large texture costs its full size in memory, however small it is shown. Load a level's assets with the level and let them go after it.
- An app that holds much memory is the first to be killed in the background.

## Haptics
`Input.vibrate_handheld(duration_ms, amplitude)` needs the VIBRATE permission in the export preset. Always offer a switch to turn it off.
