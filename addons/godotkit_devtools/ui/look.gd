extends RefCounted
## Colours, theme and small parts of the panel. Sizes are in dp: the panel's viewport scales them to the screen.

const BACK := Color("15181d")
const RAISED := Color("20252d")
const HOVER := Color("2a303a")
const FIELD := Color("0d0f12")
const LINE := Color("2c323c")
const TEXT := Color("e8ebef")
const MUTED := Color("96a0ae")
const ACCENT := Color("63b3ff")
const CHANGED := Color("ffb84d")
const GOOD := Color("5fd195")
const BAD := Color("ff7373")
const TOUCH := 40.0

const ICONS := {
	"pause": "<path d='M8 5v14M16 5v14'/>", "play": "<path d='M7 4.5 19 12 7 19.5Z'/>", "step": "<path d='M6 5.5 15 12 6 18.5ZM18.5 5.5v13'/>", "restart": "<path d='M5 5v5h5M5.6 10A7.5 7.5 0 1 1 4.7 14'/>",
	"capture": "<path d='M4 8h3.5L9 5.5h6L16.5 8H20v11H4Z'/><circle cx='12' cy='13' r='3.3'/>", "close": "<path d='M6 6 18 18M18 6 6 18'/>", "metrics": "<path d='M4 19V5M4 19h16M8 15l3.5-5 3 3L19 7'/>", "reset": "<path d='M9 7 5 11l4 4M5 11h9a4.5 4.5 0 0 1 0 9h-3'/>",
	"taller": "<path d='M7 14l5-5 5 5'/>", "shorter": "<path d='M7 10l5 5 5-5'/>", "left": "<path d='M14.5 6 8.5 12l6 6'/>", "right": "<path d='M9.5 6l6 6-6 6'/>", "lock": "<path d='M6 11h12v9H6ZM8.5 11V8a3.5 3.5 0 0 1 7 0v3'/>",
	"unlock": "<path d='M6 11h12v9H6ZM8.5 11V8a3.5 3.5 0 0 1 6.8-1.2'/>", "record": "<circle cx='12' cy='12' r='6'/>"}

static var _icons := {}


static func icon(name: String) -> Texture2D:
	if not _icons.has(name):
		_icons[name] = DPITexture.create_from_string("<svg xmlns='http://www.w3.org/2000/svg' width='20' height='20' viewBox='0 0 24 24' fill='none' stroke='#fff' stroke-width='2' stroke-linecap='round' stroke-linejoin='round'>%s</svg>" % ICONS[name])
	return _icons[name]


## Pictures in a static variable would outlive the renderer
static func forget_icons() -> void:
	_icons.clear()


static func dot(size: int, color: Color) -> Texture2D:
	return DPITexture.create_from_string("<svg xmlns='http://www.w3.org/2000/svg' width='%d' height='%d' viewBox='0 0 20 20'><circle cx='10' cy='10' r='9' fill='#%s'/></svg>" % [size, size, color.to_html(false)])


static func box(color: Color, radius := 6, side := 10.0, top := 6.0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	style.content_margin_left = side
	style.content_margin_right = side
	style.content_margin_top = top
	style.content_margin_bottom = top
	return style


static func theme() -> Theme:
	var made := Theme.new()
	made.default_font_size = 14
	made.set_color("font_color", "Label", TEXT)
	for type: String in ["Button", "LineEdit"]:
		made.set_color("font_color", type, TEXT)
		made.set_color("font_disabled_color", type, Color(MUTED, 0.55))
	for state: String in ["font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		made.set_color(state, "Button", TEXT)
	for state: String in ["icon_normal_color", "icon_hover_color", "icon_pressed_color", "icon_focus_color"]:
		made.set_color(state, "Button", TEXT)
	made.set_color("icon_disabled_color", "Button", Color(MUTED, 0.45))
	made.set_stylebox("normal", "Button", box(RAISED))
	made.set_stylebox("hover", "Button", box(HOVER))
	made.set_stylebox("pressed", "Button", box(LINE))
	made.set_stylebox("disabled", "Button", box(Color(RAISED, 0.5)))
	var ring := box(Color.TRANSPARENT)
	ring.draw_center = false
	ring.set_border_width_all(2)
	ring.border_color = ACCENT
	for type: String in ["Button", "LineEdit"]:
		made.set_stylebox("focus", type, ring)
	made.set_stylebox("normal", "LineEdit", box(FIELD))
	made.set_stylebox("read_only", "LineEdit", box(Color(FIELD, 0.5)))
	made.set_color("font_placeholder_color", "LineEdit", Color(MUTED, 0.8))
	made.set_color("caret_color", "LineEdit", ACCENT)
	made.set_color("selection_color", "LineEdit", Color(ACCENT, 0.35))
	made.set_constant("minimum_character_width", "LineEdit", 3)
	made.set_icon("grabber", "HSlider", dot(18, TEXT))
	made.set_icon("grabber_highlight", "HSlider", dot(18, Color.WHITE))
	made.set_icon("grabber_disabled", "HSlider", dot(14, MUTED))
	made.set_stylebox("slider", "HSlider", box(LINE, 2, 0, 2))
	made.set_stylebox("grabber_area", "HSlider", box(ACCENT, 2, 0, 2))
	made.set_stylebox("grabber_area_highlight", "HSlider", box(ACCENT, 2, 0, 2))
	made.set_stylebox("scroll", "VScrollBar", box(Color.TRANSPARENT, 2, 3, 0))
	for state: String in ["grabber", "grabber_highlight", "grabber_pressed"]:
		made.set_stylebox(state, "VScrollBar", box(LINE if state == "grabber" else MUTED, 2, 2, 0))
	made.set_constant("separation", "VBoxContainer", 0)
	made.set_constant("separation", "HBoxContainer", 6)
	return made


static func label(text: String, color := TEXT, size := 14) -> Label:
	var made := Label.new()
	made.text = text
	made.add_theme_color_override("font_color", color)
	made.add_theme_font_size_override("font_size", size)
	made.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	return made


## A label that takes the room that is left and ends in dots when that is too little
static func filler(text: String, color := TEXT, size := 14) -> Label:
	var made := label(text, color, size)
	made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	made.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	made.custom_minimum_size.x = 40
	return made


static func button(text: String, action: Callable, hint := "", icon_name := "") -> Button:
	var made := Button.new()
	made.text = text
	made.tooltip_text = hint
	made.custom_minimum_size = Vector2(TOUCH, TOUCH - 4)
	made.focus_mode = Control.FOCUS_ALL
	if icon_name:
		made.icon = icon(icon_name)
		made.icon_alignment = HORIZONTAL_ALIGNMENT_LEFT if text else HORIZONTAL_ALIGNMENT_CENTER
	if action.is_valid():
		made.pressed.connect(action)
	return made


## Without a background until it is touched
static func quiet(made: Button, color := MUTED) -> Button:
	made.add_theme_stylebox_override("normal", box(Color.TRANSPARENT))
	made.add_theme_stylebox_override("disabled", box(Color.TRANSPARENT))
	made.add_theme_color_override("font_color", color)
	made.add_theme_color_override("icon_normal_color", color)
	return made


static func row(children: Array, height := TOUCH) -> HBoxContainer:
	var made := HBoxContainer.new()
	made.custom_minimum_size.y = height
	made.alignment = BoxContainer.ALIGNMENT_CENTER
	for child: Control in children:
		if child.size_flags_vertical == Control.SIZE_FILL:
			child.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		made.add_child(child)
	return made


static func padded(child: Control, side := 12, top := 0) -> MarginContainer:
	var made := MarginContainer.new()
	for edge: String in ["left", "right"]:
		made.add_theme_constant_override("margin_" + edge, side)
	for edge: String in ["top", "bottom"]:
		made.add_theme_constant_override("margin_" + edge, top)
	made.add_child(child)
	return made


## On or off
class DevSwitch extends Button:
	func _init(action: Callable) -> void:
		toggle_mode = true
		custom_minimum_size = Vector2(46, TOUCH - 4)
		for state: String in ["normal", "hover", "pressed", "disabled", "hover_pressed"]:
			add_theme_stylebox_override(state, StyleBoxEmpty.new())
		toggled.connect(action)

	func _draw() -> void:
		var middle := size.y / 2.0
		var track := StyleBoxFlat.new()
		track.bg_color = LINE if not button_pressed else Color(ACCENT, 0.45 if disabled else 1.0)
		track.set_corner_radius_all(11)
		draw_style_box(track, Rect2(3, middle - 11, 40, 22))
		draw_circle(Vector2(32 if button_pressed else 14, middle), 8, BACK if button_pressed else MUTED, true, -1.0, true)


## A small curve of the last values, with an optional line at a limit
class DevGraph extends Control:
	var values := PackedFloat32Array()
	var limit := 0.0
	var color := ACCENT

	func _init(height := 24.0) -> void:
		custom_minimum_size = Vector2(80, height)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if values.size() < 2:
			return
		var low := values[0]
		var high := values[0]
		for value in values:
			low = minf(low, value)
			high = maxf(high, value)
		if limit > 0.0:
			low = 0.0
			high = maxf(high, limit * 1.25)
			var y := size.y * (1.0 - limit / high)
			draw_dashed_line(Vector2(0, y), Vector2(size.x, y), MUTED, 1.0, 4.0)
		var points := PackedVector2Array()
		for i in values.size():
			points.append(Vector2(size.x * i / (values.size() - 1), size.y * (1.0 - (values[i] - low) / (high - low)) if high > low else size.y / 2.0))
		draw_polyline(points, color, 1.5, true)
