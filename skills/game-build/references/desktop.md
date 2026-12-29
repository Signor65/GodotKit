# Windows behaviour

How a desktop game takes input, uses the window, loses focus and closes. Take what this game needs: a small puzzle for the mouse needs no remapping screen, an action game does. How it should look and read: `<kit>/skills/game-polish/references/ui-desktop.md`.
**Only the devices in this target's `input` count** (`.gamekit.json`). Without `keyboard-mouse`: no hover, shortcuts, mouse look or remapping of keys, and nothing that needs a mouse. Without `gamepad`: no controller prompts or bindings. With `touch`: the part "Touch" of `mobile.md` as well.

## Mouse, keyboard and controller
- Actions in the Input Map, never key codes in game code. Give each action its keyboard or mouse event and its controller event together. For keys that matter by their place (WASD) use physical keycodes, so other keyboard layouts work.
- Movement: `Input.get_vector()`, which has a round dead zone. Single actions in `_unhandled_input()`, so that a menu on top takes its events first.
- **Prompts** follow the device used last: a key, mouse button or clear mouse movement, against a controller button or a stick beyond its dead zone. Show one kind at a time.
- **Remapping**, for games with more than a few actions: `InputMap.action_erase_events()`, then `action_add_event()`. Save plain numbers (physical keycode, mouse button, controller button or axis), not event objects. Show a key by `DisplayServer.keyboard_get_label_from_physical()`. Say what a key was used for before, keep the menu's own actions out of reach of a bad choice, and offer the defaults.
- **Mouse look**: `Input.mouse_mode = Input.MOUSE_MODE_CAPTURED` in play only. Use `event.screen_relative`, which the window's scale doesn't change, times a sensitivity setting and never times `delta`. Free the mouse in menus, on pause and when the focus goes.
- A cursor that is hidden or has a shape of its own: put it back over menus. `MOUSE_MODE_CONFINED` for scrolling at the screen's edge.
- `Input.joy_connection_changed`: pause when the controller in use goes away. `input_devices/joypads/ignore_joypad_on_unfocused_application` is on in new games.

## Menus without a mouse
- Every menu works by keyboard and controller alone: `grab_focus()` on the first control when it opens (deferred if it was just added), the focus goes back to where it was when a sub-menu closes, and nothing disabled or hidden can take it.
- Set `focus_neighbor_*` only where the automatic choice is wrong. Try every direction from every control, also at the ends of lists.
- Godot's own `ui_accept` and `ui_cancel` have **no controller button** (4.8; the directions do). Add the lower and the right face button to them in the Input Map, or a controller can move through a menu and choose nothing.
- `ui_cancel` goes back one level everywhere. In play, Escape and the controller's Menu button open the pause screen.
- A held button must not fire twice across a change of screen: wait for its release, or ignore echoes (`event.is_echo()`).

## Window
- Base 1920x1080, stretch `canvas_items`, aspect `expand`: another shape shows more. Decide what appears at 16:10, 21:9 and 32:9, and whether seeing more is an advantage. HUD on anchors; on very wide screens keep it within the middle 16:9 or so.
- `get_window().min_size` at the smallest size that still reads. The window may be resized at any time, so nothing computes its layout only once.
- Modes: windowed, `Window.MODE_FULLSCREEN` (borderless, quick to leave) and `Window.MODE_EXCLUSIVE_FULLSCREEN` (less overhead). Alt+Enter or F11 switches. Remember mode, size and screen, and check that the screen is still there.
- `display/window/dpi/allow_hidpi` stays on. An interface size setting is `get_window().content_scale_factor`.
- Slow in 3D at 4K: lower `get_viewport().scaling_3d_scale`, not the size of the window, so that text stays sharp.

## Focus, Alt+Tab and closing
- `NOTIFICATION_APPLICATION_FOCUS_OUT`: a single-player action game pauses, frees the mouse and drops what was held down. Come back to the pause screen, not to live action. A slow or idle game may go on: decide it. Muting in the background is a setting.
- In the background or on a still menu, a lower `Engine.max_fps` saves power and noise.
- Closing with the X or Alt+F4 sends `NOTIFICATION_WM_CLOSE_REQUEST`. To save first: `get_tree().auto_accept_quit = false`, save, `get_tree().quit()`. Never refuse, and ask only if something is really lost. A crash or power cut sends nothing, so also save at meaningful moments.

## Settings
As many as the game has reasons for, and apply them at once without a restart:
| Group | Usual | How |
| :- | :- | :- |
| Sound | Master, music, effects | Bus volume by `linear_to_db()`, mute at 0 |
| Screen | Mode, V-Sync, frame limit, interface size | `DisplayServer.window_set_vsync_mode()` (in Compatibility only on and off), `Engine.max_fps` |
| Graphics, 3D | A preset, then render scale, shadows, anti-aliasing, effects | On the viewport and `Environment`. Start at a preset that a modest PC holds |
| Controls | Sensitivity, invert, remapping, vibration | |
| Comfort | Shake, flashes, field of view in first person | |

Keep them in `user://settings.cfg` (`ConfigFile`), apart from the save: they belong to this PC, a save to the player.

## Files
- `user://` is `%APPDATA%\Godot\app_userdata\<project name>`. For a game that will be given away, set `application/config/use_custom_user_dir` and `custom_user_dir_name` **before the first release**: afterwards, changing them or the project's name leaves the old saves behind.
- Never write beside the `.exe`: under `Program Files` or a store's folder that fails. How to write a save: `saves.md`.
