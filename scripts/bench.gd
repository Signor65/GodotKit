extends SceneTree
## Runs a scene for a fixed number of frames and prints frame-time percentiles as JSON.
##
##   godot --path <project> --fixed-fps 60 --disable-vsync --script <abs path>/bench.gd -- \
##       --scene=res://main.tscn --warmup=60 --frames=600 [--seed=7] [--budget=16.67] [--out=C:/tmp/base.json]
##
## --fixed-fps 60 gives one physics tick per frame at 60 ticks/s, so every run does the same work.
## Add --headless to measure script and simulation cost without rendering.
## --seed sets the global random seed only; a game with its own generators must seed those itself.
## Custom monitors are sampled every frame too, so a game can report one system's cost:
##   Performance.add_custom_monitor("sim/step_ms", func() -> float: return last_step_ms)

var _scene := ""
var _warmup := 60
var _frames := 600
var _budget := 1000.0 / 60.0
var _out := ""

var _times := PackedFloat64Array()
var _gpu := PackedFloat64Array()
var _custom := {}
var _seed := ""
var _draw_calls := 0
var _seen := 0
var _first_delta := 0.0
var _paced := false
var _last := 0
var _memory_start := 0


func _initialize() -> void:
	_scene = ProjectSettings.get_setting("application/run/main_scene", "")
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		var value := parts[1] if parts.size() > 1 else ""
		match parts[0]:
			"scene": _scene = value
			"warmup": _warmup = maxi(value.to_int(), 1)
			"frames": _frames = maxi(value.to_int(), 1)
			"budget": _budget = value.to_float()
			"out": _out = value
			"seed":
				_seed = value
				seed(value.to_int())
			_:
				_fail("Unknown argument: " + arg)
				return
	await process_frame
	if change_scene_to_file(_scene) != OK:
		_fail("Could not load scene: " + _scene)
		return
	await scene_changed
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	var now := Time.get_ticks_usec()
	_seen += 1
	if _seen <= _warmup:
		_last = now
		_memory_start = OS.get_static_memory_usage()
		return
	# --fixed-fps gives every frame the same delta; real-time frames never match exactly.
	var delta := root.get_process_delta_time()
	if _times.is_empty():
		_first_delta = delta
	elif delta != _first_delta:
		_paced = true
	_times.append((now - _last) / 1000.0)
	_last = now
	_gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid()))
	_draw_calls = maxi(_draw_calls, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
	for monitor in Performance.get_custom_monitor_names():
		if not _custom.has(monitor):
			_custom[monitor] = PackedFloat64Array()
		_custom[monitor].append(float(Performance.get_custom_monitor(monitor)))
	if _times.size() >= _frames:
		_report()


func _report() -> void:
	process_frame.disconnect(_on_frame)
	var headless := DisplayServer.get_name() == "headless"
	var vsync := not headless and DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED
	if _paced or vsync:
		printerr("WARNING: frames were paced, so times include waiting. Use --fixed-fps 60 --disable-vsync to measure work.")
	var over := 0
	for t in _times:
		if t > _budget:
			over += 1
	var result := {
		"scene": _scene,
		"seed": _seed,
		"godot": Engine.get_version_info().string,
		"renderer": RenderingServer.get_current_rendering_method(),
		"platform": OS.get_name(),
		"device": OS.get_model_name(),
		"cpu": OS.get_processor_name(),
		"gpu": "none (headless)" if headless else RenderingServer.get_video_adapter_name(),
		"debug_build": OS.is_debug_build(),
		"paced": _paced or vsync,
		"frames": _times.size(),
		"frame_ms": _stats(_times),
		"budget_ms": snappedf(_budget, 0.01),
		"frames_over_budget": over,
		"static_memory_growth_kb": (OS.get_static_memory_usage() - _memory_start) / 1024,
	}
	for monitor: StringName in _custom:
		result[String(monitor)] = _stats(_custom[monitor])
	if not headless:
		result["gpu_ms"] = _stats(_gpu)
		result["max_draw_calls"] = _draw_calls
	var text := JSON.stringify(result, "  ", false)
	print(text)
	if _out != "":
		var file := FileAccess.open(_out, FileAccess.WRITE)
		if file == null:
			_fail("Could not write " + _out)
			return
		file.store_string(text)
	quit()


func _stats(samples: PackedFloat64Array) -> Dictionary:
	var sorted := samples.duplicate()
	sorted.sort()
	var stats := {}
	for p: int in [50, 95, 99]:
		stats["p%d" % p] = snappedf(sorted[ceili(sorted.size() * p / 100.0) - 1], 0.001)
	stats["max"] = snappedf(sorted[-1], 0.001)
	return stats


func _fail(message: String) -> void:
	printerr("ERROR: ", message)
	quit(1)
