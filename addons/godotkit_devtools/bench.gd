extends RefCounted
## Measures a scenario in real time, on the device it runs on: time between frames, time of the renderer, and every metric of the game whose unit is ms.
## Unlike scripts/bench.gd, frames are paced by the screen as in play. So a frame can't be shorter than one refresh, and what matters is how many are longer.

const WARMUP := 0.5  ## seconds left out at the start: loading and first use of shaders
const ENOUGH := 3.0  ## seconds without which there is no verdict
const OVER := 3.0  ## seconds without a tick, after which the game counts as over
const HITCH := 50.0  ## ms of one frame that anyone sees, whatever the average


## Until the scenario's ticks are through, or `seconds` have passed after the warm-up, whichever is first. seconds 0: only the ticks count, 120 s at most.
## A game that ticks no more is over. Then the run ends too, and the frames of its end screen don't count.
## The rolling recording is off meanwhile: its checkpoint every second would be measured as if it were the game's own work.
static func run(tools: Node, ticks: int, seconds: float, fps: float) -> Dictionary:
	var tree: SceneTree = tools.get_tree()
	var recorded: bool = tools.recording_wanted
	tools.recording_wanted = false
	if tools.recorder.on:
		tools.recorder.stop("a measurement")
	var view := tree.root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(view, true)
	var parts := {}
	for id: String in tools.metrics.ids():
		var about: Dictionary = tools.metrics.about(id)
		if about.unit == "ms" and about.owner != null:
			parts[id] = PackedFloat64Array()
	var cpu := PackedFloat64Array()
	var gpu := PackedFloat64Array()
	var times := PackedFloat64Array()
	var screen := PackedFloat64Array()
	var hz := DisplayServer.screen_get_refresh_rate()
	var hz_at := 0
	var draws := 0
	var limit := (seconds if seconds > 0.0 else 120.0) * 1000000.0
	var stopped := "seconds"
	var last := Time.get_ticks_usec()
	var from := last
	var began := 0
	# A game that starts again or changes its scene counts from 0 again. So the ticks are added up, and never taken from the first and last number.
	var simulated: bool = tools.sim != null
	var rate: float = tools.sim.rate if tools.sim else 60.0
	var tick: int = tools.sim.tick() if tools.sim else 0
	var all := 0
	var done := 0
	var ticked_at := from
	var kept := 0
	var paused := 0
	while true:
		await tree.process_frame
		var now := Time.get_ticks_usec()
		var more := 0
		if tools.sim:
			simulated = true
			rate = tools.sim.rate
			var at: int = tools.sim.tick()
			more = maxi(0, at - tick)
			tick = at
			all += more
		if began == 0:
			last = now
			if now - from >= WARMUP * 1000000.0:
				began = now
				ticked_at = now
			continue
		times.append((now - last) / 1000.0)
		last = now
		if now - hz_at > 200000:
			hz_at = now
			hz = DisplayServer.screen_get_refresh_rate()
		screen.append(hz)
		cpu.append(RenderingServer.get_frame_setup_time_cpu() + RenderingServer.viewport_get_measured_render_time_cpu(view))
		gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(view))
		draws = maxi(draws, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
		for id: String in parts:
			if id in tools.metrics.ids():
				var value: Variant = tools.metrics.about(id).get.call()
				if value is float or value is int:
					parts[id].append(float(value))
		# Many frames without a tick are a pause of the game. Few and long ones are a freeze, and that counts.
		var idle: bool = now - ticked_at > maxf(0.25, 3.0 / rate) * 1000000.0 and times.size() - kept >= 10
		if more:
			if idle:
				paused += now - ticked_at
			done += more
			ticked_at = now
			kept = times.size()
		var over: bool = done > 0 and idle and now - ticked_at > OVER * 1000000.0
		if over:
			stopped = "game"
		elif ticks > 0 and all >= ticks:
			stopped = "ticks"
		elif now - began < limit:
			continue
		if done > 0 and idle and more == 0:
			last = ticked_at
			for list: PackedFloat64Array in [times, screen, cpu, gpu]:
				list.resize(kept)
			for id: String in parts:
				parts[id] = parts[id].slice(0, kept)
		break
	RenderingServer.viewport_set_measure_render_time(view, false)
	tools.recording_wanted = recorded
	var span := (last - began) / 1000000.0
	var result := {"stopped": stopped, "seconds": snappedf(span, 0.01), "simulated": simulated, "render_cpu_ms": stats(cpu), "gpu_ms": stats(gpu) if not gpu.is_empty() and stats(gpu).max > 0.0 else {},
		"max_draw_calls": draws, "parts_ms": {}, "memory_mb": snappedf(Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, 0.1), "vsync": DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED,
		"debug_build": OS.is_debug_build(), "model": OS.get_model_name(), "os": "%s %s" % [OS.get_name(), OS.get_version()], "adapter": RenderingServer.get_video_adapter_name(),
		"renderer": RenderingServer.get_current_rendering_method(), "window": [DisplayServer.window_get_size().x, DisplayServer.window_get_size().y]}
	result.merge(frames(times, screen, fps))
	for id: String in parts:
		result.parts_ms[id] = stats(parts[id])
	if simulated:
		result.ticks = done
		result.asked_ticks = ticks
		result.all_ticks = all
		result.paused_seconds = snappedf(paused / 1000000.0, 0.01)
		# Below 100 the game runs in slow motion: the engine gives up on ticks that it can't catch up with
		var played := span - paused / 1000000.0
		result.speed_percent = snappedf(100.0 * done / (played * rate), 0.1) if played > 0.0 else 0.0
	result.merge(judge(result))
	return result


## What the frames alone say. screen: the refresh rate at each of them, because phones change it as they like.
static func frames(times: PackedFloat64Array, screen: PackedFloat64Array, fps: float) -> Dictionary:
	var total := 0.0
	var late := 0
	var hitches := 0
	for i in times.size():
		total += times[i]
		if times[i] > allowed(fps, screen[i]):
			late += 1
		if times[i] > maxf(HITCH, 3000.0 / fps):
			hitches += 1
	var sorted := screen.duplicate()
	sorted.sort()
	return {"target_fps": fps, "frames": times.size(), "fps": snappedf(times.size() * 1000.0 / total, 0.1) if total else 0.0, "worst_second_fps": worst_second(times), "frame_ms": stats(times),
		"late_percent": snappedf(100.0 * late / times.size(), 0.1) if times else 0.0, "hitches": hitches, "refresh_hz": [sorted[0], sorted[-1]] if sorted else []}


## The longest time between two frames that still fits the target. A picture waits for the screen, so the budget is rounded up to whole refreshes: at 80 Hz
## a steady 60 fps is made of frames of 12.5 and 25 ms. A tenth of tolerance, because the screen's clock isn't exact.
static func allowed(fps: float, hz: float) -> float:
	return 1100.0 / fps if hz <= 0.0 else 1100.0 * ceilf(hz / fps - 0.05) / hz


## HOLDS, CLOSE, MISSES or UNMEASURED, and why. The worst of all rules counts.
static func judge(result: Dictionary) -> Dictionary:
	var fps: float = result.target_fps
	if result.refresh_hz and result.refresh_hz[1] > 0.0 and result.refresh_hz[1] < fps * 0.95:
		return {"verdict": "UNMEASURED", "why": ["the screen runs at %d Hz, so it can't show %d fps" % [roundi(result.refresh_hz[1]), roundi(fps)]]}
	if result.get("simulated") and result.ticks == 0:
		return {"verdict": "UNMEASURED", "why": ["the game didn't tick"]}
	if result.seconds < ENOUGH or result.worst_second_fps == null:
		return {"verdict": "UNMEASURED", "why": ["only %s s of play, and it takes %d" % [String.num(result.seconds, 1), int(ENOUGH)]]}
	var why: Array[String] = []
	var level := 0
	# value, still good, still close, more is worse, text
	var rules := [
		[result.worst_second_fps, fps * 0.95, fps * 0.9, false, "a second at %s fps"],
		[result.late_percent, 1.0, 5.0, true, "%s%% of the frames late"],
		[float(result.hitches), 0.0, 1.0, true, "%s frame(s) over " + str(roundi(maxf(HITCH, 3000.0 / fps))) + " ms"]]
	if result.get("simulated"):
		rules.append([result.speed_percent, 98.0, 95.0, false, "the game at %s%% of its speed"])
	for rule: Array in rules:
		var way := -1.0 if rule[3] else 1.0
		var bad := 0 if rule[0] * way >= rule[1] * way else 1 if rule[0] * way >= rule[2] * way else 2
		if bad:
			why.append(rule[4] % String.num(rule[0], 1).trim_suffix(".0"))
		level = maxi(level, bad)
	return {"verdict": ["HOLDS", "CLOSE", "MISSES"][level], "why": why}


static func stats(samples: PackedFloat64Array) -> Dictionary:
	if samples.is_empty():
		return {}
	var sorted := samples.duplicate()
	sorted.sort()
	var found := {"max": snappedf(sorted[-1], 0.01)}
	for part: int in [50, 95, 99]:
		found["p%d" % part] = snappedf(sorted[ceili(sorted.size() * part / 100.0) - 1], 0.01)
	return found


## Frames per second in the slowest stretch of at least a second, or null if there wasn't one. An average over the whole run hides the moment that people notice.
static func worst_second(times: PackedFloat64Array) -> Variant:
	var worst := INF
	var total := 0.0
	var first := 0
	for i in times.size():
		total += times[i]
		while total - times[first] >= 1000.0:
			total -= times[first]
			first += 1
		if total >= 1000.0:
			worst = minf(worst, (i - first + 1) * 1000.0 / total)
	return snappedf(worst, 0.1) if worst < INF else null
