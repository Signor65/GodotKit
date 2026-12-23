# Mobile behaviour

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

## Saves
Write to a temporary file, then rename, so a kill halfway leaves the old save intact:

```gdscript
const SAVE_PATH := "user://save.json"

func save_game(data: Dictionary) -> bool:
	var tmp := SAVE_PATH + ".tmp"
	var file := FileAccess.open(tmp, FileAccess.WRITE)
	if file == null:
		return false
	var ok := file.store_string(JSON.stringify(data))
	file.close()
	return ok and DirAccess.rename_absolute(tmp, SAVE_PATH) == OK
```

- Put a `version` number in from the first release, migrate one version at a time, and keep a copy of the old file before migrating.
- On load, treat missing, corrupt and out-of-range data as normal: check types, clamp, fall back to defaults, and never crash. Keep an unreadable file
  under another name; don't overwrite it.
- JSON turns integers into floats and can't hold `Vector2`. Convert explicitly. Integers above 2^53 lose precision.

## Haptics
`Input.vibrate_handheld(duration_ms, amplitude)` needs the VIBRATE permission in the export preset. Always offer a switch to turn it off.
