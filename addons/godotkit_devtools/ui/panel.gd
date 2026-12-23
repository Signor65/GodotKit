extends PanelContainer
## The panel: time and capture at the top, and pages for settings, scenarios, metrics and captures. Everything it does goes through the tools' run(), as on the
## command line. Pages are built when they are first opened, and again when the game registers something else.

const DevLook := preload("look.gd")
const DevCaptures := preload("../captures.gd")
const DevPresets := preload("../presets.gd")
const PAGES: Array[String] = ["Tune", "Scenarios", "Metrics", "Captures"]

var tools: Node
var overlay: CanvasLayer

var _page := "Tune"
var _tabs := {}
var _body: VBoxContainer
var _status: Label
var _scroll: ScrollContainer
var _pause: Button
var _step: Button
var _restart: Button
var _speed: Button
var _tall: Button
## What refresh() brings up to date on the open page
var _live: Array[Callable] = []
var _stale := true
var _search := ""
var _only_changed := false
var _closed_groups := {}
var _message := ""
var _message_bad := false
var _seed := ""
var _filter := ""
var _shown_capture := ""
var _compare := ""


func setup(owner_tools: Node, owner_overlay: CanvasLayer) -> void:
	tools = owner_tools
	overlay = owner_overlay


func _ready() -> void:
	theme = DevLook.theme()
	var back := DevLook.box(DevLook.BACK, 10, 0, 0)
	back.border_color = DevLook.LINE
	back.set_border_width_all(1)
	add_theme_stylebox_override("panel", back)
	var all := VBoxContainer.new()
	add_child(all)
	all.add_child(DevLook.padded(_toolbar(), 8, 4))
	all.add_child(DevLook.padded(_tab_row(), 8, 0))
	_status = DevLook.filler("", DevLook.MUTED, 12)
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	all.add_child(DevLook.padded(_status, 12, 5))
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.scroll_deadzone = 8
	all.add_child(_scroll)
	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.add_child(DevLook.padded(_body, 12, 0))
	_scroll.get_child(0).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tools.scene_registered.connect(func() -> void: _stale = true)
	tools.updated.connect(func() -> void: _update_toolbar())


func take_keys() -> void:
	_tabs[_page].grab_focus()


func _toolbar() -> Control:
	var keys: Dictionary = tools.config.shortcuts
	_pause = DevLook.button("", func() -> void: overlay.shortcut("pause"), "", "pause")
	_step = DevLook.button("", func() -> void: overlay.shortcut("step"), "", "step")
	_speed = DevLook.button("1x", _next_speed, "Speed of the game, on top of its own time scale")
	_speed.custom_minimum_size.x = 48
	_restart = DevLook.button("", func() -> void: _do("restart"), "", "restart")
	_tall = DevLook.quiet(DevLook.button("", _toggle_tall, "Taller or shorter", "taller"))
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return DevLook.row([_pause, _step, _speed, _restart, DevLook.button("", overlay.capture, "Capture (%s): picture, state and the last seconds" % keys.capture, "capture"), gap, _tall,
		DevLook.quiet(DevLook.button("", func() -> void: overlay.show_panel(false), "Close (%s)" % keys.panel, "close"))])


func _tab_row() -> Control:
	var tabs: Array = []
	for name in PAGES:
		var tab := DevLook.button(name, _open.bind(name))
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.custom_minimum_size.x = 0
		tab.clip_text = true
		tab.add_theme_font_size_override("font_size", 13)
		_tabs[name] = tab
		tabs.append(tab)
	var made := DevLook.row(tabs, 34)
	made.add_theme_constant_override("separation", 2)
	return made


func _open(name: String) -> void:
	_page = name
	_message = ""
	_stale = true
	refresh()


func _toggle_tall() -> void:
	overlay.expanded = not overlay.expanded
	_tall.icon = DevLook.icon("shorter" if overlay.expanded else "taller")


func _next_speed() -> void:
	var speeds: Array[float] = tools.clock.SPEEDS
	tools.run("speed", {"factor": speeds[(speeds.find(tools.clock.speed) + 1) % speeds.size()]})


# --- Up to date

## A few times a second while the panel is open
func refresh() -> void:
	if _stale:
		_stale = false
		_build()
	_update_toolbar()
	for update in _live:
		update.call()


func _update_toolbar() -> void:
	if _pause == null:
		return
	var keys: Dictionary = tools.config.shortcuts
	var paused: bool = tools.clock.is_paused()
	var own: bool = tools.clock.held or not paused
	_pause.icon = DevLook.icon("play" if paused else "pause")
	_pause.disabled = not own
	_pause.tooltip_text = "The game paused itself" if not own else "%s (%s)" % ["Go on" if paused else "Hold the game", keys.pause]
	var can_step: bool = tools.sim != null and tools.sim.can("step")
	_step.disabled = not can_step
	_step.tooltip_text = "One tick (%s)" % keys.step if can_step else "One tick at a time needs a 'step' from the game's adapter"
	_speed.text = "%sx" % String.num(tools.clock.speed, 2).trim_suffix(".0")
	_speed.add_theme_color_override("font_color", DevLook.TEXT if tools.clock.speed == 1.0 else DevLook.CHANGED)
	_restart.tooltip_text = "Start '%s' again with seed %s" % [tools.active.id, tools.active.seed] if tools.active else "Start this scene again"
	for name: String in _tabs:
		var open := name == _page
		_tabs[name].add_theme_stylebox_override("normal", DevLook.box(DevLook.RAISED if open else Color.TRANSPARENT))
		_tabs[name].add_theme_color_override("font_color", DevLook.TEXT if open else DevLook.MUTED)
	var text := ""
	var color := DevLook.MUTED
	if _message:
		text = _message
		color = DevLook.BAD if _message_bad else DevLook.GOOD
	elif tools.player.running:
		text = "%s: %d%%" % ["Replaying" if tools.player.replaying else "Running", roundi(tools.player.progress * 100.0)]
		color = DevLook.ACCENT
	elif tools.failure:
		text = "%s failed at tick %d: %s" % [tools.failure.check, tools.failure.tick, tools.failure.text]
		color = DevLook.BAD
	else:
		var bits: Array[String] = []
		if tools.active:
			bits.append("%s, seed %s" % [tools.active.id, tools.active.seed])
		if tools.sim:
			bits.append("tick %d" % tools.sim.tick())
		if tools.clock.held:
			bits.append("held")
		bits.append(_recording_text())
		text = "  ·  ".join(bits.filter(func(bit: String) -> bool: return bit != ""))
	_status.text = text
	_status.add_theme_color_override("font_color", color)


func _recording_text() -> String:
	var window: Dictionary = tools.recorder.window()
	if window.recording:
		return "recording, last %s s, %d KB" % [String.num(window.seconds, 0), window.bytes / 1024]
	return "not recording" if tools.sim else ""


func _tell(text: String, bad := false) -> void:
	_message = text
	_message_bad = bad
	_update_toolbar()


## Runs something and shows what went wrong
func _do(what: String, with := {}) -> Dictionary:
	_message = ""
	var done: Dictionary = await tools.run(what, with)
	if done.has("error"):
		_tell(done.error, true)
	return done


func _build() -> void:
	_live.clear()
	for child in _body.get_children():
		_body.remove_child(child)
		child.queue_free()
	match _page:
		"Tune": _build_tune()
		"Scenarios": _build_scenarios()
		"Metrics": _build_metrics()
		"Captures": _build_captures()
	var end := Control.new()
	end.custom_minimum_size.y = 12
	_body.add_child(end)


func _again() -> void:
	_stale = true
	refresh()


func _empty(text: String) -> void:
	var made := DevLook.label(text, DevLook.MUTED, 13)
	made.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	made.custom_minimum_size = Vector2(0, 64)
	_body.add_child(made)


func _heading(text: String, extra: Array = []) -> void:
	var parts: Array = [DevLook.filler(text, DevLook.MUTED, 12)]
	parts.append_array(extra)
	_body.add_child(DevLook.row(parts, 34))


func _line() -> void:
	var made := ColorRect.new()
	made.color = DevLook.LINE
	made.custom_minimum_size.y = 1
	made.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_body.add_child(made)


func _field(text: String, hint: String, changed: Callable) -> LineEdit:
	var made := LineEdit.new()
	made.text = text
	made.placeholder_text = hint
	made.custom_minimum_size.y = DevLook.TOUCH - 6
	made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	made.select_all_on_focus = true
	made.text_changed.connect(changed)
	made.text_submitted.connect(func(_text: String) -> void: made.release_focus())
	return made


# --- Tune

func _build_tune() -> void:
	if tools.values.ids().is_empty():
		_empty("This scene offers no settings. The game's devtools/adapter.gd registers them with tools.value().")
		return
	_body.add_child(DevLook.row([_field(_search, "Search", func(text: String) -> void:
		_search = text
		_show_rows()), _filter_button()]))
	_build_presets()
	var groups := {}
	for id: String in tools.values.ids():
		var group: String = tools.values.about(id).group
		if not groups.has(group):
			groups[group] = []
		groups[group].append(id)
	for group: String in groups:
		_build_group(group, groups[group])
	_show_rows()


func _filter_button() -> Button:
	var made := DevLook.button("", Callable(), "Show only what differs from its default")
	made.custom_minimum_size.x = 92
	made.pressed.connect(func() -> void:
		_only_changed = not _only_changed
		_show_rows())
	_live.append(func() -> void:
		var count: int = tools.values.changed_ids().size()
		made.text = "%d changed" % count
		made.add_theme_color_override("font_color", DevLook.CHANGED if count else DevLook.MUTED)
		made.add_theme_stylebox_override("normal", DevLook.box(DevLook.LINE if _only_changed else DevLook.RAISED)))
	return made


func _build_presets() -> void:
	var names := DevPresets.names()
	var current := {"at": names.find(str(tools.active.get("preset", "")))}
	var name := _field("" if current.at < 0 else names[current.at], "Preset name", func(_text: String) -> void: pass)
	var turn := func(by: int) -> void:
		if names:
			current.at = posmod(current.at + by, names.size()) if current.at >= 0 or by > 0 else names.size() - 1
			name.text = names[current.at]
	var arrows: Array = [DevLook.quiet(DevLook.button("", turn.bind(-1), "Previous preset", "left")), DevLook.quiet(DevLook.button("", turn.bind(1), "Next preset", "right"))]
	for arrow: Button in arrows:
		arrow.custom_minimum_size.x = 28
		arrow.disabled = names.is_empty()
	_body.add_child(DevLook.row([arrows[0], name, arrows[1],
		DevLook.button("Load", func() -> void:
			var done := await _do("load_preset", {"name": name.text})
			if not done.has("error"):
				_tell("Loaded %s%s" % [name.text, ". This game has no " + ", ".join(done.missing) if done.missing else ""], not done.missing.is_empty())
				_again()),
		DevLook.button("Save", func() -> void:
			var done := await _do("save_preset", {"name": name.text})
			if not done.has("error"):
				_tell("Saved %s: %d changed setting%s" % [name.text, done.changed.size(), "" if done.changed.size() == 1 else "s"])
				_again())]))
	var more: Array = [
		DevLook.quiet(DevLook.button("Compare", func() -> void:
			_compare = "" if _compare else name.text if name.text else "default"
			_again(), "What differs between this preset and the settings now"), DevLook.ACCENT),
		DevLook.quiet(DevLook.button("Copy", _copy, "The changed settings as JSON"), DevLook.ACCENT),
		DevLook.quiet(DevLook.button("Reset all", func() -> void:
			_do("reset")
			_again()), DevLook.ACCENT)]
	var actions := DevLook.row(more, 34)
	actions.alignment = BoxContainer.ALIGNMENT_BEGIN
	_body.add_child(actions)
	if _compare:
		var done: Dictionary = tools.presets.compare(_compare, "")
		if done.has("error"):
			_empty(done.error)
		else:
			_heading("%s compared with now: %s" % [_compare, "%d differ" % done.differences.size() if done.differences else "no difference"])
			for one: Dictionary in done.differences:
				_body.add_child(DevLook.row([DevLook.filler(one.id, DevLook.TEXT, 13), DevLook.label("%s  →  %s" % [_plain(one.a), _plain(one.b)], DevLook.CHANGED, 13)], 26))
	_line()


func _plain(value: Variant) -> String:
	return String.num(value, 4).trim_suffix(".0") if value is float else str(value)


func _copy() -> void:
	DisplayServer.clipboard_set(JSON.stringify(tools.presets.describe("copied")["values"], "", false))
	_tell("Copied the changed settings")


func _build_group(group: String, ids: Array) -> void:
	var open := not _closed_groups.has(group)
	var title := DevLook.quiet(DevLook.button(group, func() -> void:
		if open: _closed_groups[group] = true
		else: _closed_groups.erase(group)
		_again()), DevLook.TEXT)
	title.alignment = HORIZONTAL_ALIGNMENT_LEFT
	title.icon = DevLook.icon("shorter" if open else "right")
	title.add_theme_font_size_override("font_size", 13)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var back := DevLook.quiet(DevLook.button("Reset", func() -> void:
		_do("reset", {"ids": ids})
		_again()), DevLook.CHANGED)
	back.add_theme_font_size_override("font_size", 12)
	var header := DevLook.row([title, back], 38)
	header.set_meta("ids", ids)
	_body.add_child(header)
	_live.append(func() -> void: back.visible = ids.any(func(id: String) -> bool: return tools.values.has(id) and tools.values.is_changed(id) and not tools.values.about(id).read_only))
	if open:
		for id: String in ids:
			_body.add_child(_setting(id))


## Search and "changed" only hide rows, so typing keeps its field
func _show_rows() -> void:
	var fits := func(id: String) -> bool:
		if not tools.values.has(id) or _only_changed and not tools.values.is_changed(id):
			return false
		var about: Dictionary = tools.values.about(id)
		return _search == "" or _search.to_lower() in ("%s %s %s" % [id, about.label, about.group]).to_lower()
	for child in _body.get_children():
		if child.has_meta("ids"):
			child.visible = child.get_meta("ids").any(fits)


func _setting(id: String) -> Control:
	var about: Dictionary = tools.values.about(id)
	var name := DevLook.filler(about.label)
	name.tooltip_text = "%s%s" % [id, "\n" + str(about.help) if about.has("help") else ""]
	name.mouse_filter = Control.MOUSE_FILTER_PASS
	var editor := _editor(id, about)
	var parts: Array = [name]
	parts.append_array(editor.inline)
	var back: Button
	if not about.read_only:
		# The same width everywhere, so that the fields line up
		var unit := DevLook.label(about.unit, DevLook.MUTED, 12)
		unit.custom_minimum_size.x = 38
		unit.clip_text = true
		unit.tooltip_text = about.unit
		parts.append(unit)
		back = DevLook.quiet(DevLook.button("", func() -> void: _do("reset", {"ids": [id]}), "Back to %s" % tools.values.text(id, about.default), "reset"), DevLook.CHANGED)
		back.custom_minimum_size.x = 30
		parts.append(back)
	var made := VBoxContainer.new()
	made.set_meta("ids", [id])
	made.add_child(DevLook.row(parts, 38))
	if editor.has("below"):
		editor.below.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		made.add_child(editor.below)
	_live.append(func() -> void:
		if not tools.values.has(id):
			return
		var changed: bool = tools.values.is_changed(id)
		if back:
			back.modulate.a = 1.0 if changed else 0.0
			back.disabled = not changed
		name.text = about.label + ("  (after a restart)" if tools.values.pending.has(id) else "")
		name.add_theme_color_override("font_color", DevLook.CHANGED if changed else DevLook.TEXT))
	return made


func _set_value(id: String, value: Variant) -> void:
	var done := await _do("set", {"id": id, "value": value})
	if done.has("error") and tools.values.has(id):
		_tell("%s: %s" % [tools.values.about(id).label, done.error], true)


## Controls for one kind of value: some beside the name, perhaps one below it
func _editor(id: String, about: Dictionary) -> Dictionary:
	var now := func() -> Variant: return tools.values.to_json(id, tools.values.read(id)) if tools.values.has(id) else null
	if about.read_only:
		var shown := DevLook.label("", DevLook.MUTED)
		_live.append(func() -> void: if tools.values.has(id): shown.text = tools.values.text(id, tools.values.read(id)))
		return {"inline": [shown]}
	match about.type:
		"bool":
			var switch := DevLook.DevSwitch.new(func(on: bool) -> void: _set_value(id, on))
			_live.append(func() -> void: switch.set_pressed_no_signal(now.call() == true))
			return {"inline": [switch]}
		"option":
			var shown := DevLook.label("", DevLook.TEXT)
			shown.custom_minimum_size.x = 84
			shown.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			var turn := func(by: int) -> void:
				var at: int = about.names.find(now.call())
				_set_value(id, about.names[posmod(at + by, about.names.size())])
			_live.append(func() -> void: shown.text = str(now.call()))
			var arrows: Array = [DevLook.button("", turn.bind(-1), "Previous", "left"), DevLook.button("", turn.bind(1), "Next", "right")]
			for arrow: Button in arrows:
				arrow.custom_minimum_size.x = 32
			return {"inline": [arrows[0], shown, arrows[1]]}
		"color":
			var patch := ColorRect.new()
			patch.custom_minimum_size = Vector2(28, 24)
			patch.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var field := _value_field(id, now, 92)
			_live.append(func() -> void: patch.color = Color.from_string(str(now.call()), Color.BLACK))
			var bars := HBoxContainer.new()
			for part in 3:
				bars.add_child(_slider(0.0, 1.0, 1.0 / 255.0, func() -> float: return Color.from_string(str(now.call()), Color.BLACK)[part], func(to: float) -> void:
					var color := Color.from_string(str(now.call()), Color.BLACK)
					color[part] = to
					_set_value(id, "#" + color.to_html())))
			return {"inline": [patch, field], "below": bars}
		"int", "float":
			var field := _value_field(id, now, 72)
			if about.has("min") and about.has("max"):
				var step := float(about.get("step", 1.0 if about.type == "int" else (about.max - about.min) / 200.0))
				return {"inline": [field], "below": _slider(about.min, about.max, step, func() -> float: return float(now.call()) if now.call() != null else 0.0, func(to: float) -> void: _set_value(id, to))}
			return {"inline": [field]}
	# Vectors: one field for each number
	var fields: Array = []
	for part in (2 if about.type.begins_with("vector2") else 3):
		var field := _field("", "", func(_text: String) -> void: pass)
		field.custom_minimum_size.x = 58
		field.size_flags_horizontal = Control.SIZE_SHRINK_END
		var send := func(_ignored: Variant = null) -> void:
			var all: Variant = now.call()
			if all != null and field.text.is_valid_float() and _plain(float(all[part])) != field.text:
				all[part] = field.text.to_float()
				_set_value(id, all)
		field.focus_exited.connect(send)
		field.text_submitted.connect(send)
		_live.append(func() -> void: if not field.has_focus() and now.call() != null: field.text = _plain(float(now.call()[part])))
		fields.append(field)
	return {"inline": fields}


func _value_field(id: String, now: Callable, width: int) -> LineEdit:
	var field := _field("", "", func(_text: String) -> void: pass)
	field.custom_minimum_size.x = width
	field.size_flags_horizontal = Control.SIZE_SHRINK_END
	field.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if tools.values.about(id).type != "color":
		field.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER_DECIMAL
	var send := func(_ignored: Variant = null) -> void:
		if now.call() == null or field.text == _plain(now.call()):
			return
		if field.text.is_valid_float() and tools.values.about(id).type != "color":
			_set_value(id, field.text.to_float())
		elif tools.values.about(id).type == "color":
			_set_value(id, field.text)
		else:
			_tell("'%s' isn't a number" % field.text, true)
	field.focus_exited.connect(send)
	_live.append(func() -> void: if not field.has_focus(): field.text = _plain(now.call()))
	return field


func _slider(from: float, to: float, step: float, now: Callable, changed: Callable) -> HSlider:
	var made := HSlider.new()
	made.min_value = from
	made.max_value = to
	made.step = step
	made.custom_minimum_size.y = 26
	made.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	made.scrollable = false
	made.value_changed.connect(changed)
	_live.append(func() -> void: made.set_value_no_signal(now.call()))
	return made


# --- Scenarios

func _build_scenarios() -> void:
	if tools.scenarios.is_empty():
		_empty("The game offers no scenarios. Its devtools/adapter.gd registers them with tools.scenario().")
		return
	var seed_field := _field(_seed, "Seed", func(text: String) -> void: _seed = text)
	seed_field.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	seed_field.custom_minimum_size.x = 84
	seed_field.size_flags_stretch_ratio = 0.5
	_body.add_child(DevLook.row([_field(_filter, "Filter by name or tag", func(text: String) -> void:
		_filter = text
		_show_scenarios()), seed_field]))
	for about: Dictionary in tools.describe_scenarios():
		var start := DevLook.button("Start", func() -> void:
			var with := {"id": about.id}
			if _seed.is_valid_int() and about.takes_seed:
				with.seed = _seed.to_int()
			var done := await _do("start", with)
			if not done.has("error"):
				_tell("Started %s, seed %s" % [done.scenario, done.seed]))
		var text := VBoxContainer.new()
		text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		text.add_child(DevLook.filler(about.id))
		var tags := ", ".join(Array(about.tags).map(str))
		var what := DevLook.filler(" · ".join([about.about, tags, "seed %s" % about.seed if about.seed != null else ""].filter(func(bit: String) -> bool: return bit != "")), DevLook.MUTED, 12)
		what.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		what.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		text.add_child(what)
		var made := DevLook.row([text, start], 52)
		made.set_meta("scenario", ("%s %s" % [about.id, tags]).to_lower())
		_body.add_child(made)
	_show_scenarios()
	if tools.sim and tools.sim.can("step"):
		_line()
		_heading("Run ahead")
		var ticks := _field("600", "Ticks", func(_text: String) -> void: pass)
		ticks.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
		var go: Array = [ticks, DevLook.button("Ticks", func() -> void: _run_ahead(int(ticks.text), ""), "Run this many ticks at once, then hold")]
		for id: String in tools.conditions:
			go.append(DevLook.button("Until " + id, func() -> void: _run_ahead(maxi(int(ticks.text), 1), id), "Stop as soon as '%s' holds, at the latest after these ticks" % id))
		var flow := HFlowContainer.new()
		ticks.custom_minimum_size.x = 84
		ticks.size_flags_horizontal = Control.SIZE_FILL
		for one: Control in go:
			flow.add_child(one)
		_body.add_child(flow)


func _show_scenarios() -> void:
	for child in _body.get_children():
		if child.has_meta("scenario"):
			child.visible = _filter == "" or _filter.to_lower() in child.get_meta("scenario")


func _run_ahead(ticks: int, until: String) -> void:
	var done := await _do("run", {"ticks": ticks, "until": until})
	if not done.has("error"):
		_tell("%d ticks, now at %d: %s" % [done.ticks, done.get("tick", 0), done.why], done.stopped == "check")


# --- Metrics

func _build_metrics() -> void:
	var small := DevLook.DevSwitch.new(func(on: bool) -> void:
		if on != overlay.hud.metrics_on:
			overlay.shortcut("metrics"))
	_live.append(func() -> void: small.set_pressed_no_signal(overlay.hud.metrics_on))
	_body.add_child(DevLook.row([DevLook.filler("Small view over the game (%s)" % tools.config.shortcuts.metrics), small]))
	var record := DevLook.DevSwitch.new(func(on: bool) -> void: _do("record", {"on": on}))
	record.disabled = tools.sim == null
	_live.append(func() -> void: record.set_pressed_no_signal(tools.recorder.on))
	_body.add_child(DevLook.row([DevLook.filler("Record the last %s seconds" % String.num(tools.recorder.seconds, 0)), record]))
	var why := DevLook.filler("", DevLook.MUTED, 12)
	why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	why.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	_live.append(func() -> void:
		var window: Dictionary = tools.recorder.window()
		why.text = "%s s, %d checkpoint%s of %s KB, %d commands%s" % [String.num(window.seconds, 1), window.checkpoints, "" if window.checkpoints == 1 else "s", String.num(window.checkpoint_bytes / 1024.0, 1), window.commands, ". " + window.reason if window.reason else ""] if window.recording else "The game has registered no simulation" if tools.sim == null else window.reason)
	_body.add_child(why)
	_line()
	var frames := DevLook.DevGraph.new(48.0)
	frames.limit = 1000.0 / 60.0
	frames.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_heading("Frame time, line at 16.7 ms")
	_body.add_child(frames)
	_live.append(func() -> void:
		frames.values = tools.metrics.frame_times()
		frames.queue_redraw())
	for id: String in tools.metrics.ids():
		var about: Dictionary = tools.metrics.about(id)
		var name := DevLook.filler(about.label, DevLook.TEXT, 13)
		name.tooltip_text = "%s: %s" % [id, about.kind]
		name.mouse_filter = Control.MOUSE_FILTER_PASS
		var graph := DevLook.DevGraph.new()
		graph.color = Color(DevLook.ACCENT, 0.8)
		graph.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var shown := DevLook.label("", DevLook.TEXT, 13)
		shown.custom_minimum_size.x = 84
		shown.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_live.append(func() -> void:
			if id in tools.metrics.ids():
				shown.text = tools.metrics.text(id)
				shown.add_theme_color_override("font_color", [DevLook.TEXT, DevLook.CHANGED, DevLook.BAD][tools.metrics.level(id)])
				graph.values = tools.metrics.about(id).history
				graph.queue_redraw())
		_body.add_child(DevLook.row([name, graph, shown], 30))
	_line()
	_heading("Drawings")
	for id: String in tools.views:
		var about: Dictionary = tools.views[id]
		var switch := DevLook.DevSwitch.new(func(on: bool) -> void: about.set.call(on))
		if about.has("get"):
			_live.append(func() -> void: if tools.views.has(id): switch.set_pressed_no_signal(bool(about.get.call())))
		_body.add_child(DevLook.row([DevLook.filler(str(about.get("label", id)), DevLook.TEXT, 13), switch], 36))
	for hint: Array in [["Collision shapes", "debug_collisions_hint"], ["Navigation", "debug_navigation_hint"]]:
		var switch := DevLook.DevSwitch.new(func(on: bool) -> void: get_tree().set(hint[1], on))
		switch.set_pressed_no_signal(get_tree().get(hint[1]))
		_body.add_child(DevLook.row([DevLook.filler(hint[0], DevLook.TEXT, 13), DevLook.label("after a restart", DevLook.MUTED, 12), switch], 36))


# --- Captures

func show_capture(id: String) -> void:
	_shown_capture = id
	_open("Captures")
	_scroll.scroll_vertical = 0


func _build_captures() -> void:
	var all := DevCaptures.list(tools.project_id)
	if all.is_empty():
		_empty("Nothing captured yet. %s saves a picture, the state and what led to it." % tools.config.shortcuts.capture)
		return
	if _shown_capture == "":
		_shown_capture = all[0].id
	for one: Dictionary in all.slice(0, 30):
		var report: Dictionary = one.report
		var open: bool = one.id == _shown_capture
		var failed: Variant = report.get("failure")
		var title := DevLook.quiet(DevLook.button(_when(one.id), func() -> void:
			_shown_capture = one.id
			_again()), DevLook.TEXT)
		title.alignment = HORIZONTAL_ALIGNMENT_LEFT
		title.icon = DevLook.icon("shorter" if open else "right")
		title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var parts: Array = [title]
		if one.pulled:
			parts.append(DevLook.label("device", DevLook.MUTED, 12))
		if one.error:
			var why := DevLook.label("can't be used", DevLook.BAD, 12)
			why.tooltip_text = one.error
			why.mouse_filter = Control.MOUSE_FILTER_STOP
			parts.append(why)
		elif failed:
			parts.append(DevLook.label("%s, tick %d" % [failed.check, failed.tick], DevLook.BAD, 12))
		else:
			parts.append(DevLook.label("tick %d" % report.tick if report.get("tick") != null else "", DevLook.MUTED, 12))
		_body.add_child(DevLook.row(parts, 38))
		if open and not one.error:
			_build_capture(one)
			_line()


func _build_capture(one: Dictionary) -> void:
	var report: Dictionary = one.report
	var support: Dictionary = report.support
	var about := DevLook.filler("%s s recorded. Replay: %s%s" % [String.num(report.window.get("seconds", 0.0), 1), support.replay, " (%s)" % support.reason if support.reason else ""] if report.window.recording else "No recording: %s" % support.reason, DevLook.MUTED, 12)
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	about.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	_body.add_child(about)
	var note := _field(str(report.get("note", "")), "What did you see?", func(_text: String) -> void: pass)
	var save := func(_ignored: Variant = null) -> void:
		if note.text != str(report.get("note", "")):
			report.note = note.text
			var wrong := DevCaptures.annotate(one.id, tools.project_id, note.text, null)
			_tell(wrong if wrong else "Note saved", wrong != "")
	note.focus_exited.connect(save)
	note.tree_exiting.connect(save)
	_body.add_child(DevLook.row([note]))
	var play := DevLook.button("Replay", func() -> void:
		var done := await _do("replay", {"id": one.id, "pace": tools.sim.rate if tools.sim else 60.0})
		if not done.has("error"):
			_tell("%s: %s" % [done.verdict.capitalize(), done.text], done.verdict not in tools.DevCommandLine.GOOD), "From its first checkpoint, at normal speed", "play")
	play.disabled = support.replay == "none"
	var locked: bool = report.get("protected", false)
	var protect := DevLook.button("Protected" if locked else "Protect", func() -> void:
		var wrong := DevCaptures.annotate(one.id, tools.project_id, null, not locked)
		_again()
		if wrong:
			_tell(wrong, true), "Protected captures are never removed to make room", "lock" if locked else "unlock")
	var actions := DevLook.row([play, protect])
	actions.alignment = BoxContainer.ALIGNMENT_BEGIN
	_body.add_child(actions)


func _when(id: String) -> String:
	return "%s-%s-%s  %s:%s:%s" % [id.substr(0, 4), id.substr(4, 2), id.substr(6, 2), id.substr(9, 2), id.substr(11, 2), id.substr(13, 2)]
