extends SceneTree
## What needs a window: who gets which input, focus, sizes, pictures. --script window.gd -- --out=<folder for pictures>
## The events are made here and go through Godot's own input. It says nothing about how a finger feels.

var tools: Node
var overlay: CanvasLayer
var out := ""
var bad := 0
var count := 0


func _initialize() -> void:
	out = OS.get_cmdline_user_args()[0].trim_prefix("--out=")
	# Real keys and clicks of whoever works at this computer must not get in
	root.unfocusable = true
	await process_frame
	tools = root.get_node("GodotKitDevtools")
	change_scene_to_file("res://main.tscn")
	await scene_changed
	await frames(3)
	await check()
	print("CHECKED %d, %d wrong" % [count, bad])
	quit(1 if bad else 0)


func ok(good: bool, what: String, shown: Variant = "") -> void:
	count += 1
	if not good:
		bad += 1
	print("%s %s%s" % ["PASS" if good else "FAIL", what, "" if good else "    " + str(shown).left(400)])


func same(got: Variant, want: Variant, what: String) -> void:
	ok(typeof(got) == typeof(want) and got == want, what, "got %s, want %s" % [got, want])


func frames(n: int) -> void:
	for i in n:
		await process_frame


func key(code: Key, pressed: bool, unicode := 0, mods := 0) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	event.unicode = unicode
	event.shift_pressed = mods & 1
	Input.parse_input_event(event)
	await frames(2)


func tap_key(code: Key, unicode := 0, mods := 0) -> void:
	await key(code, true, unicode, mods)
	await key(code, false, unicode, mods)


## In the units of the root's canvas, as controls have them
func to_window(at: Vector2) -> Vector2:
	return root.get_final_transform() * at


func mouse(at: Vector2, pressed: bool, button := MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.position = to_window(at)
	event.global_position = event.position
	event.button_index = button
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed and button == MOUSE_BUTTON_LEFT else 0
	event.pressed = pressed
	Input.parse_input_event(event)
	await frames(2)


func move(at: Vector2, held := true) -> void:
	var event := InputEventMouseMotion.new()
	event.position = to_window(at)
	event.global_position = event.position
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if held else 0
	Input.parse_input_event(event)
	await frames(2)


func click(at: Vector2) -> void:
	await mouse(at, true)
	await mouse(at, false)


func touch(at: Vector2, pressed: bool, index := 0) -> void:
	var event := InputEventScreenTouch.new()
	event.position = to_window(at)
	event.index = index
	event.pressed = pressed
	Input.parse_input_event(event)
	await frames(2)


func drag(from: Vector2, to: Vector2, index := 0) -> void:
	var event := InputEventScreenDrag.new()
	event.position = to_window(to)
	event.relative = to_window(to) - to_window(from)
	event.index = index
	Input.parse_input_event(event)
	await frames(2)


## Where a control of the panel is on the canvas
func where(control: Control) -> Vector2:
	return overlay._panel_area.position + control.get_global_rect().get_center() * overlay._unit


func find(type: String, text := "", hint := "") -> Control:
	for node in overlay.panel.find_children("*", type, true, false):
		if node.is_visible_in_tree() and (text == "" or node.get("text") == text) and (hint == "" or hint in node.tooltip_text or hint == str(node.get("placeholder_text"))):
			if overlay.panel._scroll.is_ancestor_of(node):
				overlay.panel._scroll.ensure_control_visible(node)
				await frames(2)
			return node
	print("FAIL there is no %s '%s%s'" % [type, text, hint])
	bad += 1
	return overlay.panel


func presses() -> Dictionary:
	return current_scene.presses.duplicate()


func picture(name: String) -> void:
	await frames(20)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join(name + ".png"))


func check() -> void:
	overlay = tools.overlay
	same([overlay.panel, overlay.is_processing(), tools.is_processing()], [null, false, tools.recorder.on], "before a key there is no panel, and nothing runs each frame but the recording")
	same(root.get_child(-1), overlay, "it is the last node, where input comes first")
	var here := Vector2(360, 300)
	await click(here)
	same([presses().input, presses().unhandled], [1, 1], "a click reaches the game")
	await tap_key(KEY_F3)
	ok(overlay.panel_open(), "F3 opens the panel")
	same(presses().keys, 0, "and the game doesn't see that key")
	await tap_key(KEY_A)
	same(presses().keys, 1, "but any other")

	# The mouse
	var before := presses()
	await click(where(overlay.panel._status))
	same(presses(), before, "a click on the panel stays there, also on an empty place")
	await mouse(where(overlay.panel._scroll), true, MOUSE_BUTTON_WHEEL_DOWN)
	await mouse(where(overlay.panel._scroll), false, MOUSE_BUTTON_WHEEL_DOWN)
	same(presses(), before, "so does the wheel")
	await click(here)
	same([presses().input, presses().unhandled], [before.input + 1, before.unhandled + 1], "a click beside it reaches the game")
	var slider := await find("HSlider") as HSlider
	var value: float = slider.value
	var at := where(slider)
	await mouse(at, true)
	await move(at + Vector2(60, 0))
	await move(here)
	var moved: float = slider.value
	ok(moved != value, "a slider can be dragged", [value, moved])
	before = presses()
	await mouse(here, false)
	same(presses(), before, "and let go over the game, which doesn't notice")
	same(current_scene.sim.fall_every, int(slider.value), "the game has the value of the slider")
	ok(tools.recorder.parts[-1].entries.any(func(one: Array) -> bool: return one[1] == "value" and one[2] == "sim.fall_every"), "and the recording has the change")
	await mouse(here, true)
	await move(where(overlay.panel._status))
	await mouse(where(overlay.panel._status), false)
	same(overlay._held, {}, "a press that began in the game ends there")

	# Text and keys
	before = presses()
	await click(where(await find("LineEdit", "", "Search")))
	for letter in "spawn":
		await tap_key(OS.find_keycode_from_string(letter.to_upper()), letter.unicode_at(0))
	same(presses(), before, "typing in the panel isn't input for the game")
	same((await find("LineEdit", "", "Search")).text, "spawn", "the search has the text")
	same(overlay.panel._body.get_children().filter(func(row: Node) -> bool: return row.has_meta("ids") and row.visible).size(), 2, "and shows one setting and its group")
	await picture("search")
	await tap_key(KEY_ESCAPE)
	await tap_key(KEY_A)
	same(presses().keys, before.keys + 1, "after Esc the keys are the game's again")
	await click(where(await find("LineEdit", "spawn", "Search")))
	await click(here)
	await tap_key(KEY_A)
	same(presses().keys, before.keys + 2, "also after a click on the game")
	overlay.panel._search = ""
	overlay.panel._again()
	await click(where(await find("LineEdit", "", "Search")))
	await tap_key(KEY_F3)
	same(overlay.panel_open(), false, "F3 closes it, also while typing")
	await tap_key(KEY_F3)
	await tap_key(KEY_F3, 0, 1)
	before = presses()
	await tap_key(KEY_TAB)
	await tap_key(KEY_TAB)
	ok(overlay._view.gui_get_focus_owner() != null and presses() == before, "Shift+F3 gives the panel the keyboard, and Tab moves in it")
	await picture("keyboard")
	await tap_key(KEY_ESCAPE)

	# A number typed into a field; a wrong one
	var field := await find("LineEdit", "0.03") as LineEdit
	await click(where(field))
	for letter in "0.5":
		await tap_key(KEY_0, letter.unicode_at(0))
	await tap_key(KEY_ENTER)
	ok(is_equal_approx(current_scene.sim.spawn_chance, 0.5), "a typed number reaches the game", current_scene.sim.spawn_chance)
	await click(where(field))
	await tap_key(KEY_7, "7".unicode_at(0))
	await tap_key(KEY_ENTER)
	ok("above the maximum" in overlay.panel._status.text and is_equal_approx(current_scene.sim.spawn_chance, 0.5), "one that is too large is refused, with the reason", overlay.panel._status.text)
	await frames(30)
	same(field.text, "0.5", "and the field shows the real value again")
	await picture("refused")

	# Held
	await tap_key(KEY_F9)
	same([paused, tools.clock.held], [true, true], "F9 holds the game")
	var tick: int = current_scene.sim.tick
	await tap_key(KEY_F10)
	await frames(3)
	same(current_scene.sim.tick, tick + 1, "F10 is one tick")
	await click(where(await find("Button", "Scenarios")))
	same(overlay.panel._page, "Scenarios", "the panel works while the game is held")
	await click(where(await find("Button", "Start")))
	await frames(5)
	same([paused, tools.active.id], [false, "empty"], "a scenario starts, and time runs")
	await tap_key(KEY_F9)
	await tap_key(KEY_F9)
	same(paused, false, "F9 goes on again")

	# A new scene and the game's own window on top
	var popup := CanvasLayer.new()
	popup.layer = 200
	var block := Button.new()
	block.text = "a window of the game"
	block.set_anchors_preset(Control.PRESET_FULL_RECT)
	popup.add_child(block)
	root.add_child(popup)
	await frames(3)
	var pressed := [0]
	block.pressed.connect(func() -> void: pressed[0] += 1)
	await click(where(await find("Button", "Metrics")))
	same([overlay.panel._page, pressed[0]], ["Metrics", 0], "the panel stays usable over a full window of the game")
	await click(here)
	same(pressed[0], 1, "which still gets its own clicks")
	popup.queue_free()
	await frames(3)
	same(root.get_child(-1), overlay, "the overlay is last again")

	# Two fingers: one on the panel, one on the game
	await frames(3)
	before = presses()
	await touch(where(overlay.panel._status), true, 0)
	await touch(here, true, 1)
	same(presses().input, before.input + 1, "of two fingers, only the one beside the panel reaches the game")
	await drag(here, where(overlay.panel._status), 1)
	await touch(where(overlay.panel._status), false, 1)
	await touch(where(overlay.panel._status), false, 0)
	same(overlay._held, {}, "and both are let go")

	# A button by finger, as on a phone: the press and the release once apart, once in the same frame
	for page: String in ["Scenarios", "Tune"]:
		var spot_of: Vector2 = where(await find("Button", page))
		if page == "Scenarios":
			await touch(spot_of, true)
		else:
			touch(spot_of, true)
		await touch(spot_of, false)
		same(overlay.panel._page, page, "a touch presses a button: " + page)

	# The keyboard of a phone takes the lower part of the screen. Here it is only a number.
	overlay.panel._open("Tune")
	await frames(3)
	var low: LineEdit = overlay.panel._scroll.find_children("*", "LineEdit", true, false).filter(func(one: LineEdit) -> bool: return one.is_visible_in_tree()).back()
	overlay.panel._scroll.ensure_control_visible(low)
	await frames(2)
	low.grab_focus()
	overlay._typing_height = root.size.y * 2 / 5
	await frames(4)
	ok(to_window(overlay._panel_area.end).y <= root.size.y * 0.6 + 1.0, "the panel moves above the keyboard of a phone", overlay._panel_area)
	ok(overlay._panel_area.has_point(where(low)), "and the field that is typed into stays visible", where(low))
	await picture("keyboard")
	overlay._typing_height = 0
	overlay._release_keys()
	await frames(3)
	ok(to_window(overlay._panel_area.end).y > root.size.y * 0.9, "afterwards it is where it was", overlay._panel_area)

	# Pictures
	tools.config.touch_button = true
	overlay.shortcut("metrics")
	for page: String in ["Tune", "Scenarios", "Metrics"]:
		overlay.panel._open(page)
		overlay.panel._scroll.scroll_vertical = 0
		await picture(page.to_lower())
	await tools.run("record", {"on": true})
	await frames(30)
	var shown_before: int = tools.metrics._frame_at
	await tap_key(KEY_F2)
	for i in 200:
		await process_frame
		if overlay.panel._page == "Captures":
			break
	same(overlay.panel._page, "Captures", "F2 captures and shows it")
	var id: String = overlay.panel._shown_capture
	var folder := "user://devtools/captures/%s/" % id
	var shot := Image.load_from_file(folder + "screenshot.png")
	var clean := root.get_texture().get_image()
	ok(shot != null and shot.get_size() == clean.get_size(), "with a picture of the window")
	# Where the panel was there is only the game: its background, in the middle of the bottom
	var spot := Vector2i(to_window(overlay._panel_area.position + Vector2(overlay._panel_area.size.x / 2.0, overlay._panel_area.size.y - 6)))
	ok(shot.get_pixelv(spot).is_equal_approx(RenderingServer.get_default_clear_color()) or shot.get_pixelv(spot).get_luminance() > 0.25, "and without the panel in it", shot.get_pixelv(spot))
	shot.save_png(out.path_join("captured.png"))
	same([paused, overlay.visible], [false, true], "afterwards everything is as before")
	ok(tools.metrics._frame_at > shown_before, "and the frames are counted on")
	await picture("captures")
	overlay.shortcut("panel")
	await frames(3)
	await click(where(overlay.panel))
	same(presses().input > before.input, true, "closed, its place belongs to the game again")
	overlay.shortcut("metrics")
	await tools.run("record", {"on": false})
	await frames(3)
	same(tools.is_processing(), false, "and with nothing on, the tools don't run each frame")

	# Errors of the tools themselves would be here
	same(tools.errors.recent().map(func(one: Dictionary) -> String: return one.text), [], "no engine or script error on the way")
