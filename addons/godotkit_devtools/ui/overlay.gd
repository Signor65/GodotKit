extends CanvasLayer
## Puts the tools on the screen and decides who gets which input. The panel lives in a viewport of its own: what is pressed on it goes there and nowhere else,
## and everything else stays with the game, also while the panel is open. For that this layer is the last child of the root, where input arrives first.
## While nothing of it is on the screen it does nothing between two events.

const DevLook := preload("look.gd")
const DevHud := preload("hud.gd")

const TAB := Vector2(26, 58)

var tools: Node
var hud: DevHud
var panel: Control

var _frame: TextureRect
var _view: SubViewport
var _tab: Control
var _tab_at := 0.42
var _held := {}
## The keyboard works in the panel, until Esc or a press outside it
var _keys := false
var _moved := 0.0
var _wait := 0.0
## Canvas units in one dp
var _unit := 1.0
var _panel_area := Rect2()
var _tab_area := Rect2()
## How many pixels of the window the keyboard on the screen takes, while a field of the panel is typed into
var _typing_height := 0
var _measured := []
var expanded := false


func setup(owner_tools: Node) -> void:
	tools = owner_tools


func _ready() -> void:
	name = "GodotKitDevtoolsOverlay"
	layer = 120
	process_mode = Node.PROCESS_MODE_ALWAYS
	hud = DevHud.new()
	hud.tools = tools
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hud)
	tools.updated.connect(func() -> void: _wait = INF)
	if DisplayServer.is_touchscreen_available() and tools.config.touch_button:
		_tab = Control.new()
		_tab.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_tab.draw.connect(_draw_tab)
		add_child(_tab)
	get_tree().root.size_changed.connect(_measure)
	get_tree().root.child_order_changed.connect(_stay_last, CONNECT_DEFERRED)
	set_process(false)
	_measure()


func _exit_tree() -> void:
	get_tree().root.child_order_changed.disconnect(_stay_last)
	DevLook.forget_icons()


## Whoever is last gets input first. Scenes and pop-ups of the game come after this one otherwise.
func _stay_last() -> void:
	if is_inside_tree() and get_index() < get_parent().get_child_count() - 1:
		get_parent().move_child(self, -1)


func is_looking() -> bool:
	return hud.metrics_on or panel_open()


func panel_open() -> bool:
	return _frame != null and _frame.visible


func say(text: String, bad := false) -> void:
	hud.say(text, bad)
	set_process(true)


# --- Where everything goes

func _measure() -> void:
	var root := get_tree().root
	var scale_now := root.get_final_transform().get_scale().x
	var area := root.get_visible_rect()
	var field := _text_field()
	if OS.has_feature("mobile"):
		_typing_height = DisplayServer.virtual_keyboard_get_height() if field else 0
	var key := [scale_now, area, root.size, expanded, tools.config.ui_scale, _typing_height]
	if key == _measured:
		return
	_measured = key
	var phone := OS.has_feature("mobile")
	var density := maxf(0.75, DisplayServer.screen_get_dpi(root.current_screen) / (160.0 if phone else 96.0)) * clampf(tools.config.ui_scale, 0.5, 3.0)
	# A small window still gets a panel that can be used
	density = minf(density, maxf(0.6, area.size.x * scale_now / 300.0))
	_unit = density / scale_now
	var inset := area
	if phone:
		var safe := Rect2(DisplayServer.get_display_safe_area())
		var part := Rect2(safe.position / scale_now, safe.size / scale_now)
		if part.has_area():
			inset = area.intersection(part)
	if _typing_height:
		# Above the keyboard on the screen
		inset.end.y = maxf(inset.position.y + 200 * _unit, minf(inset.end.y, area.end.y - _typing_height / scale_now))
	hud.unit = _unit
	hud.inset = inset
	hud.queue_redraw()

	var room := inset.size / _unit
	var size := Vector2(minf(room.x, 560), clampf(room.y * (0.85 if expanded else 0.48), minf(room.y, 250), 900 if expanded else 460))
	var at := Vector2((room.x - size.x) / 2.0, room.y - size.y)
	if room.x > room.y * 1.05 and room.x > 560:
		size = Vector2(clampf(room.x * 0.36, 300, 380), room.y)
		at = Vector2(room.x - size.x, 0)
	_panel_area = Rect2(inset.position + at * _unit, size * _unit)
	_tab_area = Rect2(inset.position + Vector2(0, (room.y - TAB.y) * _tab_at) * _unit, TAB * _unit)
	if _tab:
		_tab.position = _tab_area.position
		_tab.size = _tab_area.size
		_tab.queue_redraw()
	if _frame:
		_frame.position = _panel_area.position
		_frame.size = _panel_area.size
		_view.size = Vector2i((size * density).round()).max(Vector2i(16, 16))
		_view.size_2d_override = Vector2i(size.round())
		panel.size = size.round()
		if _typing_height and field:
			_keep_in_view(field)


func _keep_in_view(field: LineEdit) -> void:
	await get_tree().process_frame
	if is_instance_valid(field) and panel_open() and panel._scroll.is_ancestor_of(field):
		panel._scroll.ensure_control_visible(field)


func _draw_tab() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(DevLook.BACK, 0.55)
	style.corner_radius_top_right = roundi(10 * _unit)
	style.corner_radius_bottom_right = style.corner_radius_top_right
	_tab.draw_style_box(style, Rect2(Vector2.ZERO, _tab.size))
	for i in 3:
		var y := (17 + i * 12) * _unit
		var knob := (17 if i == 1 else 10) * _unit
		_tab.draw_line(Vector2(6 * _unit, y), Vector2(20 * _unit, y), Color(DevLook.TEXT, 0.55), 1.6 * _unit, true)
		_tab.draw_circle(Vector2(knob, y), 3 * _unit, DevLook.TEXT, true, -1.0, true)


func _process(delta: float) -> void:
	_measure()
	if not hud.tick() and not is_looking():
		set_process(false)
	if is_looking():
		_wait += delta / maxf(Engine.time_scale, 0.001)
		if _wait >= tools.metrics.interval:
			_wait = 0.0
			if hud.metrics_on:
				hud.queue_redraw()
			if panel_open():
				panel.refresh()


# --- Open and close

func show_panel(open: bool) -> void:
	if open and _frame == null:
		_make_panel()
	if _frame == null:
		return
	_frame.visible = open
	if _tab:
		_tab.visible = not open
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS if open else SubViewport.UPDATE_DISABLED
	panel.process_mode = Node.PROCESS_MODE_INHERIT if open else Node.PROCESS_MODE_DISABLED
	if open:
		tools.metrics.sample()
		panel.refresh()
		set_process(true)
	else:
		_release_keys()
		_held.clear()
	tools._wake()


func _make_panel() -> void:
	_view = SubViewport.new()
	_view.transparent_bg = true
	_view.size_2d_override_stretch = true
	_view.disable_3d = true
	_view.gui_embed_subwindows = true
	add_child(_view)
	panel = load("res://addons/godotkit_devtools/ui/panel.gd").new()
	panel.setup(tools, self)
	_view.add_child(panel)
	_frame = TextureRect.new()
	_frame.texture = _view.get_texture()
	_frame.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_frame.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var blend := CanvasItemMaterial.new()
	blend.blend_mode = CanvasItemMaterial.BLEND_MODE_PREMULT_ALPHA
	_frame.material = blend
	add_child(_frame)
	_measured = []
	_measure()


func shortcut(what: String) -> void:
	match what:
		"panel": show_panel(not panel_open())
		"keyboard":
			show_panel(true)
			_keys = true
			panel.take_keys()
		"metrics":
			hud.metrics_on = not hud.metrics_on
			tools.metrics.sample()
			hud.queue_redraw()
			set_process(true)
			tools._wake()
		"pause":
			if tools.clock.held:
				tools.clock.release()
				say("Running")
			elif get_tree().paused:
				say("The game paused itself")
			else:
				tools.clock.hold()
				say("Held. %s goes on" % tools.config.shortcuts.pause)
			tools._wake()
			tools.updated.emit()
		"step":
			var done: Dictionary = await tools.run("step")
			say(done.error if done.has("error") else "Tick %d" % done.tick, done.has("error"))
		"capture": capture()


func capture() -> void:
	var done: Dictionary = await tools.capture()
	if done.has("error"):
		say("Not captured: " + done.error, true)
		return
	var window: Dictionary = done.window
	say("Captured%s" % (", with the last %s s" % String.num(window.seconds, 1) if window.recording else ", without a recording: " + done.support.reason))
	if panel_open():
		panel.show_capture(done.id)


## For a picture of the game alone. Returns what was visible.
func hide_all() -> Array[bool]:
	var was: Array[bool] = [visible]
	visible = false
	return was


func show_all(was: Array[bool]) -> void:
	visible = was[0] if was else true


# --- Input

func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		var wanted: String = tools.shortcut_of(event)
		if wanted:
			get_viewport().set_input_as_handled()
			if event.pressed and not event.echo and visible:
				shortcut(wanted)
			return
		if not visible or not panel_open() or not (_keys or _text_field()):
			return
		if event.pressed and event.keycode == KEY_ESCAPE:
			_release_keys()
		else:
			_view.push_input(event, true)
		get_viewport().set_input_as_handled()
		return
	var pointer: Variant = null
	if event is InputEventMouse:
		pointer = "mouse"
	elif event is InputEventScreenTouch or event is InputEventScreenDrag:
		pointer = event.index
	elif event is not InputEventGesture:
		return
	var at: Vector2 = event.position
	var pressed: bool = (event is InputEventMouseButton or event is InputEventScreenTouch) and event.pressed
	var released: bool = (event is InputEventMouseButton or event is InputEventScreenTouch) and not event.pressed
	var wheel: bool = event is InputEventMouseButton and event.button_index >= MOUSE_BUTTON_WHEEL_UP and event.button_index <= MOUSE_BUTTON_WHEEL_RIGHT
	var over := "panel" if visible and panel_open() and _panel_area.has_point(at) else "tab" if visible and _tab and not panel_open() and _tab_area.has_point(at) else ""
	var target := over
	if pointer != null and not wheel:
		if pressed and not _held.has(pointer):
			_held[pointer] = over
			_moved = 0.0
			if over != "panel":
				_release_keys()
		target = _held.get(pointer, over)
		if released:
			_held.erase(pointer)
	if target == "":
		return
	get_viewport().set_input_as_handled()
	if target == "panel" and _view:
		var to_view := Transform2D(0.0, Vector2.ONE / _unit, 0.0, -_panel_area.position / _unit)
		_view.push_input(event.xformed_by(to_view), true)
		# A button that was pressed shouldn't keep the keyboard from the game. A touch comes twice, first as a mouse, and a button that loses the
		# focus before the second one doesn't count as pressed.
		if released and not _held.values().has("panel") and not _keys and not _text_field():
			_view.gui_release_focus()
	elif target == "tab" and pointer is int:
		_use_tab(event, released)
	elif target == "tab" and released and event.device != InputEvent.DEVICE_ID_EMULATION:
		show_panel(true)


func _use_tab(event: InputEvent, released: bool) -> void:
	if event is InputEventScreenDrag:
		_moved += absf(event.relative.y)
		if _moved > 10 * _unit:
			var room := hud.inset.size.y - _tab_area.size.y
			_tab_at = clampf((event.position.y - hud.inset.position.y - _tab_area.size.y / 2.0) / room, 0.0, 1.0)
			_measured = []
			_measure()
	elif released and _moved <= 10 * _unit:
		show_panel(true)


func _text_field() -> LineEdit:
	return _view.gui_get_focus_owner() as LineEdit if _view and panel_open() else null


func _release_keys() -> void:
	_keys = false
	if _view:
		_view.gui_release_focus()
