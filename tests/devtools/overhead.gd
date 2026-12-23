extends SceneTree
## What the tools cost in one state, in the fixture game with a full board. Prints one line of JSON.
## --script overhead.gd -- --state=absent|idle|metrics|panel|recording --cells=<extra numbers in the saved state> --hash (a number of the whole state every tick)
## --touch (every tick a command and an event with a stroke of 32 points)
## A frame is measured from the start of all _process() calls to the start of drawing, and drawing until it has been handed over. So the pause up to the
## next frame doesn't count. Godot's own monitors only have the maximum of the last second.

var state := ""
var cells := 0
var with_hash := false
var with_touch := false


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--state="):
			state = argument.trim_prefix("--state=")
		if argument.begins_with("--cells="):
			cells = int(argument.trim_prefix("--cells="))
		with_hash = with_hash or argument == "--hash"
		with_touch = with_touch or argument == "--touch"
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 120
	root.unfocusable = true
	await process_frame
	change_scene_to_file("res://main.tscn")
	await scene_changed
	var sim: RefCounted = current_scene.sim
	sim.start(7, 110)
	sim.clear_at = 99  # the board stays as full as it is
	sim.spawn_chance = 0.0
	var tools: Node = root.get_node_or_null("GodotKitDevtools")
	if tools:
		tools.recorder.seconds = 30.0
		if not with_hash:
			tools.sim._calls.erase("hash")
		if with_touch:
			var stroke := PackedVector2Array()
			stroke.resize(32)
			sim.ticked.connect(func() -> void:
				stroke[0].x += 1.0
				tools.command("stroke", {"points": stroke, "pressed": true})
				tools.event("stroke", {"points": stroke, "pressed": true}))
		if cells:
			# A larger game: the same rules, with more in its state
			var extra := PackedInt32Array()
			extra.resize(cells)
			tools.sim._calls.save = func() -> Dictionary:
				var all: Dictionary = sim.save()
				all.extra = extra.duplicate()
				return all
		await tools.run("record", {"on": state == "recording"})
		if state == "metrics":
			tools.show_overlay().shortcut("metrics")
	for i in 60:
		await process_frame
	var opening := 0.0
	if state == "panel":
		var before := Time.get_ticks_usec()
		tools.show_overlay().shortcut("panel")
		await process_frame
		await process_frame
		opening = (Time.get_ticks_usec() - before) / 1000.0
	for i in 60:
		await process_frame
	var process := PackedFloat64Array()
	var drawing := PackedFloat64Array()
	var began := [0, 0]
	process_frame.connect(func() -> void: began[0] = Time.get_ticks_usec())
	RenderingServer.frame_pre_draw.connect(func() -> void:
		began[1] = Time.get_ticks_usec()
		if began[0]: process.append((began[1] - began[0]) / 1000.0))
	RenderingServer.frame_post_draw.connect(func() -> void:
		if began[1]: drawing.append((Time.get_ticks_usec() - began[1]) / 1000.0))
	var from := Time.get_ticks_usec()
	while Time.get_ticks_usec() - from < 3000000:
		await process_frame
	process = process.slice(1)
	var result := {"state": state, "frames": process.size(), "process_ms": middle(process), "process_p99_ms": high(process), "drawing_ms": middle(drawing), "drawing_p99_ms": high(drawing), "opening_ms": snappedf(opening, 0.1), "memory_mb": snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.01), "nodes": int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))}
	if state == "recording":
		# A full window: run on to 40 s of the game, then capture
		for i in 2400:
			sim.step()
		var window: Dictionary = tools.recorder.window()
		result.window = {"seconds": window.seconds, "checkpoints": window.checkpoints, "bytes": window.bytes, "checkpoint_bytes": window.checkpoint_bytes, "checkpoint_usec": window.checkpoint_usec, "commands": window.commands, "event_bytes": window.get("event_bytes", 0)}
		var before := Time.get_ticks_usec()
		for i in 1200:
			sim.step()
		result.tick_usec = (Time.get_ticks_usec() - before) / 1200.0
		var capture: Dictionary = await tools.capture()
		var size := 0
		for file in DirAccess.get_files_at(capture.folder):
			size += FileAccess.open(capture.folder.path_join(file), FileAccess.READ).get_length()
		result.capture = {"held_ms": capture.took.with_picture_ms, "state_ms": capture.took.state_ms, "done_ms": capture.took_ms, "bytes": size}
	else:
		var before := Time.get_ticks_usec()
		for i in 1200:
			sim.step()
		result.tick_usec = (Time.get_ticks_usec() - before) / 1200.0
	print("OVERHEAD " + JSON.stringify(result))
	quit()


func middle(list: PackedFloat64Array) -> float:
	list.sort()
	return snappedf(list[list.size() / 2], 0.001)


func high(list: PackedFloat64Array) -> float:
	list.sort()
	return snappedf(list[int(list.size() * 0.99)], 0.001)
