extends Node
## Autoload of the development tools. The game's adapter, res://devtools/adapter.gd, registers what they may see and change. The game itself never refers to
## them, so it runs the same without them. Panel, command line and Claude all go through run().
##
## The adapter is a plain script:
##   func setup(tools: Object) -> void               once at the start: scenarios, and settings that live as long as the game
##   func scene(tools: Object, root: Node) -> void   each time a scene has started. What it registers goes away with that scene.

signal scene_registered
signal updated

const DevFiles := preload("files.gd")
const DevValues := preload("values.gd")
const DevPresets := preload("presets.gd")
const DevMetrics := preload("metrics.gd")
const DevSimulation := preload("simulation.gd")
const DevRecorder := preload("recorder.gd")
const DevPlayer := preload("player.gd")
const DevClock := preload("clock.gd")
const DevCaptures := preload("captures.gd")
const DevErrorLog := preload("error_log.gd")
const DevCommandLine := preload("command_line.gd")
const DEFAULTS := {"record": false, "history_seconds": 30.0, "history_mb": 8.0, "checkpoint_seconds": 1.0, "metrics_per_second": 4.0, "keep_captures": 20, "ui_scale": 1.0, "touch_button": true, "scenes": [],
	"shortcuts": {"capture": "F2", "panel": "F3", "keyboard": "Shift+F3", "metrics": "F4", "pause": "F9", "step": "F10"}}
const SCENARIO_KEYS: Array[String] = ["about", "tags", "scene", "start", "seed", "ticks", "until", "commands"]

var project_id := ""
var config := DEFAULTS.duplicate(true)
var problems: Array[String] = []
var values := DevValues.new()
var metrics := DevMetrics.new()
var recorder := DevRecorder.new(values)
var presets: DevPresets
var player: DevPlayer
var clock: DevClock
var errors: DevErrorLog
var sim: DevSimulation
var scenarios := {}
var checks := {}
var conditions := {}
var views := {}
## The first check that failed since the scenario or scene started: {check, tick, text}
var failure := {}
## The scenario that runs: {id, seed, preset}
var active := {}
var recording_wanted := false
var overlay: CanvasLayer
var last_result := {}

var _adapter: Object
var _owner: Object
var _owners := {}
var _scene: Node
var _capturing := false
var _expected := {}
var _script_from := 0


func _enter_tree() -> void:
	# A release export has no tools at all. Should the export filter have been off, this keeps them asleep.
	if not OS.is_debug_build():
		set_process(false)
		queue_free()


func _ready() -> void:
	if not OS.is_debug_build():
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	errors = DevErrorLog.new()
	OS.add_logger(errors)
	clock = DevClock.new(get_tree())
	player = DevPlayer.new(self)
	_read_config()
	presets = DevPresets.new(values, project_id)
	values.changed.connect(_on_value_changed)
	set_process(false)
	get_tree().scene_changed.connect(_on_scene_changed)
	if ResourceLoader.exists(DevFiles.ADAPTER):
		var script := load(DevFiles.ADAPTER) as GDScript
		if script and script.can_instantiate():
			_adapter = script.new()
		if _adapter and _adapter.has_method("setup"):
			_adapter.setup(self)
	if DevCommandLine.answer_at_once(self):
		return
	await get_tree().process_frame
	if _scene == null:
		_on_scene_changed()
	if DisplayServer.get_name() != "headless":
		show_overlay()
	DevCommandLine.run(self)


func _exit_tree() -> void:
	if errors:
		OS.remove_logger(errors)
		metrics.drop_all()


func _read_config() -> void:
	recording_wanted = false
	var read := DevFiles.read_json(DevFiles.CONFIG)
	if read.has("error"):
		problems.append("%s. Run devtools.ps1 -Status" % read.error)
		return
	project_id = str(read.data.get("project_id", ""))
	for key: String in DEFAULTS:
		if read.data.has(key) and (typeof(read.data[key]) == typeof(DEFAULTS[key]) or DEFAULTS[key] is int and read.data[key] is float):
			if key == "shortcuts":
				config.shortcuts.merge(read.data.shortcuts, true)
			else:
				config[key] = read.data[key]
	recorder.seconds = clampf(config.history_seconds, 1.0, 600.0)
	recorder.limit = int(clampf(config.history_mb, 0.1, 512.0) * 1048576.0)
	recorder.every = clampf(config.checkpoint_seconds, 0.0, 60.0)
	metrics.interval = 1.0 / clampf(config.metrics_per_second, 0.2, 30.0)
	recording_wanted = config.record
	var taken := {}
	for name: String in config.shortcuts:
		var key := OS.find_keycode_from_string(str(config.shortcuts[name]))
		if key == KEY_NONE or taken.has(key):
			problems.append("shortcut %s: '%s' is %s" % [name, config.shortcuts[name], "used twice" if key else "not a key"])
		taken[key] = name
	for action in InputMap.get_actions():
		if not action.begins_with("ui_"):
			for event in InputMap.action_get_events(action):
				if event is InputEventKey and taken.has(event.get_keycode_with_modifiers() if event.keycode else event.physical_keycode):
					problems.append("the game uses %s for '%s', and so do the tools. Change it in devtools.json" % [event.as_text(), action])


# --- For the adapter

## One adjustable value: get, set, label, group, unit, min, max, step, options, default, help, check, restart, aliases, source. Without set it is read only.
func value(id: String, about: Dictionary) -> void:
	_told("value", id, values.add(id, about, _own(about)))


## One number or label: get, label, unit, kind (what it is a measure of), warn, bad, below (a low value is the bad one), pin (always in the small view)
func metric(id: String, about: Dictionary) -> void:
	_told("metric", id, metrics.add(id, about, _own(about)))


## A start position: about, tags, scene, start func(root, run) with run.seed, seed, ticks, until, commands [[tick, name, data]]
func scenario(id: String, about: Dictionary) -> void:
	var wrong := _known(about, SCENARIO_KEYS) if DevFiles.is_id(id) else "this isn't a usable id"
	if not wrong and about.has("scene") and not ResourceLoader.exists(str(about.scene), "PackedScene"):
		wrong = "there is no scene %s" % about.scene
	if not wrong:
		scenarios[id] = about
	_told("scenario", id, wrong)


## A rule that must always hold: get func() -> String, "" while it does. Looked at after every tick, or every `every` ticks.
func check(id: String, about: Dictionary) -> void:
	var every: Variant = about.get("every", 1)
	if not DevFiles.is_whole(every) or every < 1:
		_told("check", id, "'every' is a number of ticks, so a whole number from 1 on, not %s" % every)
		return
	about = about.duplicate()
	about.every = int(every)
	_offer("check", checks, id, about, "get", ["get", "every", "owner"])


## Something to run until: met func() -> bool
func condition(id: String, about: Dictionary) -> void:
	_offer("condition", conditions, id, about, "met", ["met", "about", "owner"])


## A drawing that helps with development, made by the game: get, set (bool), label
func view(id: String, about: Dictionary) -> void:
	_offer("view", views, id, about, "set", ["get", "set", "label", "owner"])


## Ticks, state and commands of the game: see simulation.gd. Call ticked() after each tick, and command() when a tick uses a command.
func simulation(about: Dictionary) -> void:
	var made := DevSimulation.new()
	var wrong := made.setup(about)
	_told("simulation", "", wrong)
	if wrong:
		return
	made.owner = _own(about)
	sim = made
	metrics.add("tick", {"get": func() -> int: return sim.tick() if sim else 0, "label": "Tick", "pin": true, "kind": "last finished tick"}, made.owner, false)
	if made.can("seed"):
		metrics.add("seed", {"get": func() -> String: return str(sim.current_seed()) if sim else "", "label": "Seed", "pin": true, "kind": "of this game"}, made.owner, false)
	if recording_wanted:
		recorder.begin(sim)
		_wake()


## The game finished a tick
func ticked() -> void:
	player.saw_tick()
	if player.replaying or sim == null:
		return
	var tick := sim.tick()
	errors.tick = tick
	if recorder.on:
		recorder.ticked(tick)
	if recorder.on or player.running or _looking():
		run_checks(tick)
	if active.has("commands") or _expected:
		_feed(tick)


## The tick that runs now used this command. Its data must be plain: numbers, text, vectors, arrays, dictionaries. It is copied, so the game may use it again.
func command(name: String, data: Variant = null) -> void:
	if not player.replaying:
		_expected.erase(name)
		var wrong := recorder.add("command", name, data)
		if wrong:
			push_error("GodotKit devtools: %s. Recording ends here" % wrong)
			updated.emit()


## Something worth finding later in a recording
func event(name: String, data: Variant = null) -> void:
	if not player.replaying:
		var wrong := recorder.note_event(name, data)
		if wrong:
			push_error("GodotKit devtools: " + wrong)


func _own(about: Dictionary) -> Object:
	var owner: Object = about.get("owner", _owner)
	if owner is Node and not _owners.has(owner):
		_owners[owner] = true
		owner.tree_exiting.connect(_drop.bind(owner), CONNECT_ONE_SHOT)
	return owner


func _drop(owner: Object) -> void:
	_owners.erase(owner)
	values.drop_owner(owner)
	metrics.drop_owner(owner)
	for list: Dictionary in [checks, conditions, views]:
		for id: String in list.keys():
			if list[id].owner == owner:
				list.erase(id)
	if sim and sim.owner == owner:
		sim = null
		recorder.stop("the scene with the simulation is gone")
	updated.emit()


func _known(about: Dictionary, keys: Array) -> String:
	for key: Variant in about:
		if key not in keys:
			return "unknown key '%s'. There are: %s" % [key, ", ".join(keys)]
	return ""


func _offer(what: String, list: Dictionary, id: String, about: Dictionary, needed: String, keys: Array) -> void:
	var wrong := _known(about, keys) if DevFiles.is_id(id) else "this isn't a usable id"
	if not wrong and list.has(id):
		wrong = "it is already registered"
	if not wrong and not Callable(about.get(needed, Callable())).is_valid():
		wrong = "it needs a '%s'" % needed
	if not wrong:
		list[id] = about.duplicate()
		list[id].owner = _own(about)
	_told(what, id, wrong)


func _told(what: String, id: String, wrong: String) -> void:
	if wrong:
		push_error("GodotKit devtools: %s %s: %s" % [what, id, wrong])


# --- Scenes and scenarios

func _on_scene_changed() -> void:
	_scene = get_tree().current_scene
	failure = {}
	_expected.clear()
	if _scene == null or _adapter == null or not _adapter.has_method("scene"):
		return
	_owner = _scene
	_adapter.scene(self, _scene)
	_owner = null
	problems.append_array(values.notes)
	values.notes.clear()
	scene_registered.emit()
	updated.emit()


func known_scenes() -> Array:
	var all := [str(ProjectSettings.get_setting("application/run/main_scene", ""))]
	all.append_array(config.scenes)
	for id: String in scenarios:
		all.append(str(scenarios[id].get("scene", all[0])))
	return all.map(func(path: String) -> String: return ResourceUID.ensure_path(path) if path else "")


func open_scene(path: String) -> String:
	if path not in known_scenes():
		return "%s is neither the main scene nor one of a scenario or of 'scenes' in devtools.json" % path
	clock.release()
	var error := get_tree().change_scene_to_file(path)
	if error != OK:
		return "can't open %s: %s" % [path, error_string(error)]
	await get_tree().scene_changed
	if _scene != get_tree().current_scene:
		_on_scene_changed()
	return ""


## Options: seed, preset, set ({id: value}, as in a preset, on top of it)
func start(id: String, options := {}) -> Dictionary:
	if not scenarios.has(id):
		return {"error": "there is no scenario '%s'. There are: %s" % [id, ", ".join(scenarios.keys())]}
	var about: Dictionary = scenarios[id]
	var run := {"seed": int(options.get("seed", about.get("seed", 1))), "preset": str(options.get("preset", ""))}
	if options.has("seed") and not about.has("start"):
		return {"error": "scenario %s has no start function, so it can't use a seed" % id}
	if run.preset:
		var found := presets.read(run.preset)
		if found.has("error"):
			return found
	active = {}
	var wrong: String = await open_scene(ResourceUID.ensure_path(str(about.get("scene", ProjectSettings.get_setting("application/run/main_scene", "")))))
	if wrong:
		return {"error": wrong}
	var loaded := {}
	if run.preset:
		loaded = presets.load_preset(run.preset)
		if loaded.has("error"):
			return loaded
	if options.get("set"):
		var wanted := {}
		for key: String in options.set:
			if not values.has(key):
				return {"error": "there is no setting " + key}
			var read := values.from_json(key, options.set[key])
			if read[1]:
				return {"error": "%s: %s" % [key, read[1]]}
			wanted[key] = read[0]
		var refused := values.apply_all(wanted)
		if refused:
			return {"error": "%s: %s" % [refused.keys()[0], refused.values()[0]]}
	if about.has("start"):
		var answer: Variant = about.start.call(_scene, run)
		if answer is String and answer:
			return {"error": answer}
	values.pending.clear()
	failure = {}
	active = {"id": id, "seed": run.seed, "preset": run.preset}
	if sim and recording_wanted:
		recorder.begin(sim)
	if sim and about.has("commands"):
		if not sim.can("apply"):
			return {"error": "scenario %s has commands, but the game's adapter gives no apply" % id}
		active.commands = about.commands.duplicate()
		_script_from = sim.tick()
		_feed(sim.tick())
	updated.emit()
	var result := {"scenario": id, "seed": run.seed, "preset": run.preset, "missing_settings": loaded.get("missing", [])}
	if sim:
		result.tick = sim.tick()
	return result


## Hands over the commands of the scenario for the tick after this one
func _feed(tick: int) -> void:
	if _expected:
		recorder.stop("apply() was given '%s', and the game didn't report it through command()" % _expected.keys()[0])
		push_error("GodotKit devtools: " + recorder.reason)
		_expected.clear()
	while active.get("commands") and _script_from + int(active.commands[0][0]) <= tick + 1:
		var next: Array = active.commands.pop_front()
		_expected[next[1]] = true
		sim.apply(next[1], next[2] if next.size() > 2 else null)
	if not active.get("commands"):
		active.erase("commands")


func restart() -> Dictionary:
	if active:
		return await start(active.id, {"seed": active.seed, "preset": active.preset} if scenarios[active.id].has("start") else {"preset": active.preset})
	if _scene == null or _scene.scene_file_path not in known_scenes():
		return {"error": "start a scenario first; this scene isn't one that the tools may open"}
	var wrong: String = await open_scene(_scene.scene_file_path)
	values.pending.clear()
	return {"error": wrong} if wrong else {"scene": _scene.scene_file_path}


func run_checks(tick: int) -> void:
	if failure:
		return
	for id: String in checks:
		var about: Dictionary = checks[id]
		if tick % about.every or about.has("broken"):
			continue
		var before := errors.mine
		var answer: Variant = about.get.call()
		var text: String = answer if answer is String or answer is StringName else ""
		# A function that breaks off returns "" or null, and that must not count as "the rule holds"
		if text == "" and (errors.mine != before or not (answer is String or answer is StringName)):
			about.broken = "it reported an error at tick %d" % tick if errors.mine != before else "it must return a text, \"\" while the rule holds, and returned a %s" % type_string(typeof(answer))
			player.saw_check(id, tick, "error")
			push_error("GodotKit devtools: check %s isn't used any more: %s" % [id, about.broken])
			updated.emit()
			continue
		player.saw_check(id, tick, "failed" if text else "held")
		if text:
			failure = {"check": id, "tick": tick, "text": text}
			recorder.keep_failure(tick)
			updated.emit()
			if overlay and not player.replaying:
				overlay.say("Check failed at tick %d: %s. %s saves it." % [tick, text, config.shortcuts.capture], true)
			return


func set_recording(wanted: bool) -> String:
	recording_wanted = wanted
	var wrong := ""
	if wanted:
		wrong = recorder.begin(sim)
	else:
		recorder.stop("turned off")
	_wake()
	return wrong


func _on_value_changed(id: String) -> void:
	if not player.replaying:
		recorder.add("value", id, values.to_json(id, values.read(id)))
	updated.emit()


# --- Every frame, only while somebody looks, records or holds something

func _looking() -> bool:
	return overlay != null and overlay.is_looking()


func _wake() -> void:
	set_process(_looking() or recorder.on or clock.held or clock.speed != 1.0)


func _process(_delta: float) -> void:
	clock.watch()
	if _looking() or recorder.on:
		metrics.frame()
	else:
		metrics.stop()
		_wake()


## "" if this isn't one
func shortcut_of(event: InputEventKey) -> String:
	var name: Variant = config.shortcuts.find_key(OS.get_keycode_string(event.get_keycode_with_modifiers()))
	return "" if name == null else name


## It is there from the start, because only the last node under the root gets a key before the game does. The panel in it is made when it is first opened.
func show_overlay() -> CanvasLayer:
	if overlay == null:
		overlay = load("res://addons/godotkit_devtools/ui/overlay.gd").new()
		overlay.setup(self)
		get_tree().root.add_child(overlay)
	return overlay


# --- Capture

func capture(note := "") -> Dictionary:
	if _capturing:
		return {"error": "a capture is being made"}
	_capturing = true
	var from := Time.get_ticks_usec()
	var paused_before := get_tree().paused
	var held_before := clock.held
	clock.hold()
	metrics.sample()
	var evidence := _collect(note, paused_before)
	var gathered := Time.get_ticks_usec() - from
	var image := await _picture(evidence.report)
	if not held_before:
		clock.release()
	evidence.report.took = {"state_ms": snappedf(gathered / 1000.0, 0.01), "with_picture_ms": snappedf((Time.get_ticks_usec() - from) / 1000.0, 0.01)}
	var done := {}
	var task := WorkerThreadPool.add_task(func() -> void: done.merge(DevCaptures.write(evidence, image, int(config.keep_captures))))
	while not WorkerThreadPool.is_task_completed(task):
		await get_tree().process_frame
	WorkerThreadPool.wait_for_task_completion(task)
	_capturing = false
	done.took_ms = snappedf((Time.get_ticks_usec() - from) / 1000.0, 0.01)
	done.took = evidence.report.took
	last_result = done
	updated.emit()
	return done


func _collect(note: String, paused: bool) -> Dictionary:
	var history := recorder.freeze()
	var support := sim.support() if sim else {"step": false, "checkpoints": false, "replay": "none", "reason": "the game has registered no simulation"}
	if not history:
		support = support.duplicate()
		support.reason = support.reason if support.replay == "none" else recorder.reason if recorder.reason else "recording was off"
		support.replay = "none"
	var window := recorder.window()
	var screen := DisplayServer.window_get_current_screen()
	var frame := metrics.frame_stats()
	var report := {
		"schema": DevCaptures.SCHEMA, "kind": "godotkit.capture", "id": DevFiles.new_id(), "time": DevFiles.now_text(), "note": note, "protected": false,
		"project": {"id": project_id, "name": str(ProjectSettings.get_setting("application/config/name", "")), "version": str(ProjectSettings.get_setting("application/config/version", ""))},
		"tools": DevFiles.VERSION, "engine": Engine.get_version_info().string, "debug_build": OS.is_debug_build(), "scene": _scene.scene_file_path if _scene else "",
		"scenario": active.get("id"), "seed": active.get("seed") if active else sim.current_seed() if sim else null, "preset": active.get("preset") if active else null, "changed_settings": {},
		"tick": sim.tick() if sim else null, "paused": paused, "speed": Engine.time_scale,
		"failure": failure if failure else null,
		"support": {"commands_recorded": window.get("commands", 0) > 0, "scenario_restart": active.size() > 0, "replay": support.replay, "reason": support.reason},
		"window": window,
		"performance": {"fps": Engine.get_frames_per_second(), "frame_ms": frame, "measured": "wall time between frames, this machine, debug build"} if frame.frames else {"measured": "nothing: no frames were counted before this capture"},
		"metrics": metrics.summary(),
		"device": {"os": OS.get_name(), "os_version": OS.get_version(), "model": OS.get_model_name(), "cpu": OS.get_processor_name(), "gpu": RenderingServer.get_video_adapter_name(), "renderer": RenderingServer.get_current_rendering_method(), "driver": RenderingServer.get_current_rendering_driver_name(),
			"window": [DisplayServer.window_get_size().x, DisplayServer.window_get_size().y], "screen": [DisplayServer.screen_get_size(screen).x, DisplayServer.screen_get_size(screen).y], "dpi": DisplayServer.screen_get_dpi(screen), "refresh_hz": DisplayServer.screen_get_refresh_rate(screen)},
		"artifacts": {}, "missing": [],
	}
	for id: String in values.changed_ids():
		report.changed_settings[id] = {"now": values.to_json(id, values.read(id)), "default": values.to_json(id, values.about(id).default)}
	if not history:
		report.missing.append({"what": "replay", "why": support.reason})
	var recent := errors.recent()
	return {"report": report, "history": history, "settings": _describe_values(), "metrics": metrics.history(),
		"errors": {"since": "the start of this run", "total": errors.total, "kept": recent.size(), "now_msec": Time.get_ticks_msec(), "errors": recent}}


func _describe_values() -> Dictionary:
	var all := {}
	for id: String in values.ids():
		var about: Dictionary = values.about(id)
		all[id] = {"value": values.to_json(id, values.read(id)), "default": values.to_json(id, about.default), "unit": about.unit, "read_only": about.read_only, "source": about.get("source", ""), "restart": about.get("restart", false)}
		for key: String in ["min", "max"]:
			if about.has(key):
				all[id][key] = about[key]
		if about.type == "option":
			all[id].options = about.names
	return {"settings": all}


## A picture of the game without the tools. The game is held meanwhile, so it still shows the tick of the state.
func _picture(report: Dictionary) -> Image:
	if DisplayServer.get_name() == "headless":
		report.missing.append({"what": "screenshot", "why": "this run has no window"})
		return null
	var layers: Array[bool] = overlay.hide_all() if overlay else []
	var drawn := [0]
	var count := func() -> void: drawn[0] += 1
	RenderingServer.frame_post_draw.connect(count)
	var frame := Engine.get_process_frames()
	# The frame that is under way may still have the tools in it
	while drawn[0] < 2 and Engine.get_process_frames() - frame < 30:
		await get_tree().process_frame
	RenderingServer.frame_post_draw.disconnect(count)
	var image: Image = get_viewport().get_texture().get_image() if drawn[0] >= 2 else null
	if overlay:
		overlay.show_all(layers)
	if image == null or image.is_empty():
		report.missing.append({"what": "screenshot", "why": "the window wasn't drawn, for example because it is minimised"})
		return null
	report.screenshot = {"size": [image.get_width(), image.get_height()], "tick": sim.tick() if sim else null, "frames_after_state": Engine.get_process_frames() - frame, "game_held": true}
	return image


# --- One entry for the panel, the command line and Claude. Long ones need await.

func run(what: String, with := {}) -> Dictionary:
	var result := {}
	match what:
		"status": result = status()
		"values": result = _describe_values()
		"set":
			var value: Array = values.from_json(with.id, with.value) if values.has(str(with.get("id"))) else [null, "there is no setting %s" % with.get("id")]
			var wrong: String = value[1] if value[1] else values.apply(with.id, value[0])
			result = {"error": wrong} if wrong else {"id": with.id, "value": values.to_json(with.id, values.read(with.id)), "after_restart": values.pending.has(with.id)}
		"reset": result = {"failed": values.reset(with.get("ids", values.changed_ids()))}
		"presets": result = {"presets": DevPresets.names()}
		"save_preset":
			var wrong := presets.save(str(with.get("name")), {"note": str(with.get("note", ""))})
			result = {"error": wrong} if wrong else {"name": with.name, "changed": values.changed_ids()}
		"load_preset": result = presets.load_preset(str(with.get("name")))
		"compare_presets": result = presets.compare(str(with.get("a", "default")), str(with.get("b", "")))
		"scenarios": result = {"scenarios": describe_scenarios()}
		"start": result = await start(str(with.get("id")), with)
		"restart": result = await restart()
		"pause": clock.hold()
		"resume": clock.release()
		"speed": clock.set_speed(float(with.get("factor", 1.0)))
		"step", "run": result = await _run_ticks(with, 1 if what == "step" else 600)
		"stop": player.cancelled = true
		"record":
			var wrong := set_recording(bool(with.get("on", true)))
			result = {"error": wrong} if wrong else recorder.window()
		"metrics":
			metrics.sample()
			result = {"metrics": metrics.summary()}
		"capture": result = await capture(str(with.get("note", "")))
		"captures": result = {"captures": DevCaptures.list(project_id).map(func(one: Dictionary) -> Dictionary: return {"id": one.id, "note": one.report.get("note", ""), "tick": one.report.get("tick"), "failure": one.report.get("failure"), "error": one.error})}
		"replay": result = await replay(str(with.get("id")), int(with.get("stop_at", -1)), float(with.get("timeout", 60.0)), float(with.get("pace", 0.0)))
		"result": return last_result
		_: result = {"error": "there is no '%s'. There are: status, values, set, reset, presets, save_preset, load_preset, compare_presets, scenarios, start, restart, pause, resume, speed, step, run, stop, record, metrics, capture, captures, replay, result" % what}
	last_result = result
	_wake()
	updated.emit()
	return result


func _run_ticks(with: Dictionary, usual: int) -> Dictionary:
	if usual == 1 and (sim == null or not sim.can("step")):
		return {"error": "one tick at a time needs a 'step' from the game's adapter"}
	return await player.run(int(with.get("ticks", usual)), str(with.get("until", "")), float(with.get("timeout", 60.0)), float(with.get("pace", 0.0)))


func status() -> Dictionary:
	return {"game": str(ProjectSettings.get_setting("application/config/name", "")), "project_id": project_id, "tools": DevFiles.VERSION, "scene": _scene.scene_file_path if _scene else "", "scenario": active, "tick": sim.tick() if sim else null,
		"paused": get_tree().paused, "held_by_tools": clock.held, "speed": clock.speed, "changed": values.changed_ids(), "after_restart": values.pending.keys(), "failure": failure, "support": sim.support() if sim else {}, "recording": recorder.window(),
		"counts": {"settings": values.ids().size(), "metrics": metrics.ids().size(), "scenarios": scenarios.size(), "checks": checks.size()}, "conditions": conditions.keys(), "errors": errors.count(), "problems": problems}


func describe_scenarios() -> Array:
	return scenarios.keys().map(func(id: String) -> Dictionary:
		var about: Dictionary = scenarios[id]
		return {"id": id, "about": str(about.get("about", "")), "tags": about.get("tags", []), "scene": str(about.get("scene", "")), "seed": about.get("seed"), "takes_seed": about.has("start"), "ticks": about.get("ticks"), "until": about.get("until", ""), "commands": about.get("commands", []).size()})


## Plays a capture once more and says what that means
func replay(id: String, stop_at := -1, timeout := 60.0, pace := 0.0) -> Dictionary:
	if player.running or _capturing:
		return {"verdict": "incompatible", "error": "something is running already"}
	# Whatever is wrong with the capture is found before the running game is touched
	var found := DevCaptures.find(id, project_id)
	if found.error:
		return {"verdict": "incompatible", "error": found.error if not found.folder else "%s: %s" % [id, found.error]}
	var data := DevFiles.read_json(found.folder + "/replay.json")
	if data.has("error"):
		return {"verdict": "incompatible", "error": "it has no recording: %s" % (found.report.support.get("reason") if found.report.support.get("reason") else data.error)}
	var unusable := DevCaptures.judge_replay(data.data, project_id)
	var scene := str(data.data.get("scene", ""))
	if not unusable and str(data.data.get("capture")) != id:
		unusable = "its recording is that of another capture (%s)" % data.data.get("capture")
	if not unusable and scene not in known_scenes():
		unusable = "its scene %s isn't one that the tools may open" % scene
	if unusable:
		return {"verdict": "incompatible", "error": unusable}
	errors.watch()
	active = {}
	values.forget_changes()
	var wrong: String = await open_scene(scene)
	if wrong:
		errors.watched()
		return {"verdict": "incompatible", "error": wrong}
	clock.hold()
	var recorded := recording_wanted
	var result := await player.replay(data.data, DevFiles.read_json(found.folder + "/states.json").get("data", {}), stop_at, timeout, pace)
	recording_wanted = recorded
	result.errors = errors.watched()
	result.merge(DevCommandLine.judge(result, data.data, DevFiles.identify_code()))
	result.id = id
	last_result = result
	updated.emit()
	return result
