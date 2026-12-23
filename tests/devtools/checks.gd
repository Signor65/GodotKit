extends SceneTree
## The rules of the development tools, checked inside a running copy of the fixture game: --script checks.gd -- --part=<name>
## Parts: values, presets, metrics, scenarios, recording, replay, captures. tests/devtools.ps1 runs them side by side, each with a user folder of its own.

const FILES := "res://addons/godotkit_devtools/files.gd"

var tools: Node
var files: GDScript
var bad := 0
var count := 0


func _initialize() -> void:
	var part := OS.get_cmdline_user_args()[0].trim_prefix("--part=")
	await process_frame
	files = load(FILES)
	tools = root.get_node("GodotKitDevtools")
	change_scene_to_file("res://main.tscn")
	await scene_changed
	await process_frame
	await call("check_" + part)
	print("CHECKED %d, %d wrong" % [count, bad])
	quit(1 if bad or count == 0 else 0)


func ok(good: bool, what: String, shown: Variant = "") -> void:
	count += 1
	if good:
		print("PASS ", what)
	else:
		bad += 1
		print("FAIL %s    %s" % [what, str(shown).left(600)])


func same(got: Variant, want: Variant, what: String) -> void:
	ok(typeof(got) == typeof(want) and got == want, what, "got %s, want %s" % [got, want])


func has_text(got: String, part: String, what: String) -> void:
	ok(part in got, what, "got '%s'" % got)


func sim() -> RefCounted:
	return current_scene.sim


# --- Settings

func check_values() -> void:
	var values: RefCounted = tools.values
	var holder := {"n": 5, "f": 1.5, "b": true, "s": "a", "v": Vector2(1, 2), "w": Vector3i(1, 2, 3), "c": Color("336699"), "calls": 0}
	var item := func(key: String, more := {}) -> Dictionary:
		var about := {"get": func() -> Variant: return holder[key], "set": func(to: Variant) -> void:
			holder[key] = to
			holder.calls += 1}
		about.merge(more, true)
		return about
	var add := func(id: String, about: Dictionary) -> String: return values.add(id, about, self)
	has_text(add.call("Bad Id", item.call("n")), "usable id", "an id with capitals and spaces is refused")
	has_text(add.call("t.n", item.call("n", {"mim": 1})), "unknown key 'mim'", "a misspelt key is named")
	has_text(add.call("t.n", {}), "needs a 'get'", "a setting without get is refused")
	has_text(add.call("t.n", item.call("n", {"max": 4})), "default is not allowed", "a default outside the limits is refused")
	has_text(add.call("t.o", {"get": func() -> Variant: return self}), "is a Object", "an object can't be a setting")
	same(add.call("t.n", item.call("n", {"min": 1, "max": 9})), "", "a whole number is accepted")
	has_text(add.call("t.n", item.call("n")), "already", "the same id twice is refused")
	for key: String in ["f", "b", "v", "w", "c"]:
		same(add.call("t." + key, item.call(key)), "", "a %s is accepted" % type_string(typeof(holder[key])))
	same(add.call("t.s", item.call("s", {"options": ["a", "b"]})), "", "a list of options is accepted")
	same(add.call("t.read", {"get": func() -> int: return 3}), "", "without set it is read only")
	for id: String in ["t.n", "t.f", "t.b", "t.v", "t.w", "t.c", "t.s"]:
		var text := JSON.stringify(values.to_json(id, values.read(id)))
		var back: Array = values.from_json(id, JSON.parse_string(text))
		same(back[0], values.read(id), "%s survives JSON as %s" % [id, text])
	for wrong: Array in [["t.n", "5"], ["t.n", 1.5], ["t.b", 1], ["t.v", [1]], ["t.v", [1, "2"]], ["t.c", "red-ish"], ["t.s", "z"], ["t.f", null], ["t.f", {}]]:
		ok(values.from_json(wrong[0], wrong[1])[1] != "", "%s refuses %s" % [wrong[0], JSON.stringify(wrong[1])])
	holder.calls = 0
	has_text(values.apply("t.n", 10), "above the maximum", "above the maximum is refused")
	has_text(values.apply("t.n", 0), "below the minimum", "below the minimum is refused")
	has_text(values.apply("t.f", NAN), "finite", "not a number is refused")
	has_text(values.apply("t.f", INF), "finite", "infinity is refused")
	has_text(values.apply("t.n", "7"), "must be a int", "a text for a number is refused")
	has_text(values.apply("t.read", 4), "read only", "a read only one can't be set")
	same(holder.calls, 0, "none of these reached the game")
	same(values.apply("t.n", 7.0), "", "7.0 is a whole number")
	same(holder.n, 7, "and arrives as one")
	same(values.changed_ids(), ["t.n"], "only that one counts as changed")
	same(values.reset(["t.n"]), {}, "reset")
	same(holder.n, 5, "brings the default back")

	var stubborn := {"v": 1}
	values.add("t.stubborn", {"get": func() -> int: return stubborn.v, "set": func(to: int) -> String:
		if to == 3: return "not today"
		stubborn.v = to
		return ""}, self)
	same(values.apply("t.stubborn", 3), "not today", "the game's own refusal is passed on")
	same(values.apply_all({"t.n": 8, "t.b": false, "t.stubborn": 3}), {"t.stubborn": "not today"}, "of several together, a late refusal")
	same([holder.n, holder.b], [5, true], "puts the others back")

	# The fixture's own settings, through the scene
	same((await tools.run("set", {"id": "sim.fall_every", "value": 12})).get("value"), 12, "run('set') changes the game")
	same(sim().fall_every, 12, "in its own variable")
	ok((await tools.run("set", {"id": "sim.clear_at", "value": 9})).has("error"), "the game's own check refuses 9")
	same((await tools.run("set", {"id": "sim.clear_at", "value": 4})).after_restart, true, "one that needs a restart says so")
	ok("sim.clear_at" in tools.status().after_restart, "and stays listed")
	var before := current_scene
	await tools.run("restart")
	ok(current_scene != before, "restart opens the scene again")
	same([sim().fall_every, sim().clear_at], [12, 4], "and the changed settings are there again")
	same(tools.status().after_restart, [], "none waits for a restart any more")
	await tools.run("reset")
	same([sim().fall_every, sim().clear_at], [6, 6], "reset all")
	await tools.run("restart")
	same(sim().fall_every, 6, "and a restart keeps the default")
	ok((await tools.run("set", {"id": "nope", "value": 1})).has("error"), "an unknown setting is an error, no crash")
	ok((await tools.run("set", {})).has("error"), "so is none at all")
	ok((await tools.run("delete_everything")).error.contains("status, values"), "an unknown operation names the known ones")


# --- Presets

func check_presets() -> void:
	var presets: RefCounted = tools.presets
	var folder := "user://devtools/presets/"
	for wrong: String in ["", "../x", "a/b", "con", "a.b", " x", "x".repeat(65)]:
		ok((await tools.run("save_preset", {"name": wrong})).has("error"), "the name '%s' is refused" % wrong.left(10))
	await tools.run("set", {"id": "sim.fall_every", "value": 12})
	await tools.run("set", {"id": "look.color", "value": "#ff0000ff"})
	await tools.run("set", {"id": "look.offset", "value": [10, 20.5]})
	same((await tools.run("save_preset", {"name": "one", "note": "slow and red"})).changed.size(), 3, "a preset keeps what is changed")
	var saved: Dictionary = files.read_json(folder + "one.json").data
	same(saved["values"].keys(), ["sim.fall_every", "look.color", "look.offset"], "and nothing else")
	same([saved.project_id, saved.schema, saved.note], ["fixture-0001", 1.0, "slow and red"], "with the project, the schema and the note")
	same(saved.defaults["sim.fall_every"], 6.0, "and the defaults of that time")
	await tools.run("reset")
	await tools.run("set", {"id": "sim.spawn_chance", "value": 0.5})
	await tools.run("save_preset", {"name": "two"})
	same((await tools.run("compare_presets", {"a": "one", "b": "two"})).differences.size(), 4, "two presets differ in four settings")
	same((await tools.run("compare_presets", {"a": "two", "b": ""})).differences, [], "the second is what is set now")
	same((await tools.run("load_preset", {"name": "one"})).get("error", ""), "", "loading the first")
	same([sim().fall_every, sim().spawn_chance, current_scene.offset, current_scene.grain_color], [12, 0.03, Vector2(10, 20.5), Color.RED], "sets what it holds, and the rest to defaults")
	same(tools.presets.names(), ["one", "two"] as Array[String], "both are listed")

	var write := func(name: String, change: Callable) -> void:
		var data: Dictionary = saved.duplicate(true)
		change.call(data)
		files.write_json(folder + name + ".json", data)
	write.call("foreign", func(data: Dictionary) -> void: data.project_id = "someone-else")
	write.call("newer", func(data: Dictionary) -> void: data.schema = 2)
	write.call("outside", func(data: Dictionary) -> void: data["values"] = {"sim.spawn_chance": 0.7, "sim.fall_every": 99})
	write.call("wrongtype", func(data: Dictionary) -> void: data["values"] = {"sim.spawn_chance": 0.7, "look.shape": 3})
	write.call("refused", func(data: Dictionary) -> void: data["values"] = {"sim.spawn_chance": 0.7, "sim.clear_at": 9})
	write.call("list", func(data: Dictionary) -> void: data["values"] = [1])
	write.call("readonly", func(data: Dictionary) -> void: data["values"] = {"look.presses": 4})
	FileAccess.open(folder + "broken.json", FileAccess.WRITE).store_string("{\"kind\": ")
	FileAccess.open(folder + "text.json", FileAccess.WRITE).store_string("[]")
	var now: Dictionary = tools.values.snapshot()
	for name: String in ["foreign", "newer", "outside", "wrongtype", "refused", "list", "readonly", "broken", "text", "missing"]:
		var answer: Dictionary = await tools.run("load_preset", {"name": name})
		ok(answer.has("error") and tools.values.snapshot() == now, "'%s' changes nothing: %s" % [name, answer.get("error", "")], tools.values.snapshot())
	write.call("old", func(data: Dictionary) -> void: data["values"] = {"sim.fall_ticks": 20, "sim.gone": 1})
	var loaded: Dictionary = await tools.run("load_preset", {"name": "old"})
	same(sim().fall_every, 20, "a renamed setting is found by its old id")
	same([loaded.missing, loaded.renamed], [["sim.gone"] as Array[String], {"sim.fall_ticks": "sim.fall_every"}], "and one that is gone is reported")
	same((await tools.run("start", {"id": "almost_full", "preset": "one", "seed": 5})).preset, "one", "a scenario starts with a preset")
	same([sim().fall_every, sim().game_seed], [12, 5], "and with a seed")
	ok((await tools.run("start", {"id": "almost_full", "preset": "broken"})).has("error"), "but not with a damaged one")
	ok(presets.judge({}) != "", "an empty object is no preset")
	same(Array(DirAccess.get_files_at(folder)).filter(func(file: String) -> bool: return file.ends_with(".part")), [], "no half-written files are left")


# --- Metrics

func check_metrics() -> void:
	var metrics: RefCounted = tools.metrics
	var mine := func() -> Array: return Array(Performance.get_custom_monitor_names()).map(str).filter(func(name: String) -> bool: return name.begins_with("sim/"))
	same(mine.call(), ["sim/grains", "sim/step_ms"], "the game's numbers are monitors of Godot")
	for i in 3:
		await tools.run("restart")
	same(mine.call(), ["sim/grains", "sim/step_ms"], "and there is one of each after three restarts")
	await tools.run("start", {"id": "almost_full"})
	metrics.sample()
	same([Performance.get_custom_monitor("sim/grains"), metrics.about("sim.grains").value], [float(sim().grains()), sim().grains()], "both show the same number")
	same(metrics.level("sim.grains"), 1, "above 90 it is worth a look")
	sim().start(1, 5)
	metrics.sample()
	same(metrics.level("sim.grains"), 0, "with 5 it is fine")
	for i in 300:
		metrics.sample()
	same(metrics.history().values["sim.grains"].size(), 120, "its history has an end")
	has_text(metrics.add("sim.grains", {"get": sim().grains}, self), "already", "the same metric twice is refused")
	same([metrics.summary()["sim.step_ms"].unit, metrics.summary()["sim.step_ms"].kind], ["ms", "the last tick"], "a number says what it measures")
	await tools.run("record", {"on": false})
	for i in 5:
		await process_frame
	same(tools.is_processing(), false, "nothing runs each frame when nobody looks or records")
	await tools.run("record", {"on": true})
	same(tools.is_processing(), true, "recording does")
	tools.metrics.drop_all()
	same(mine.call(), [], "at the end the monitors are gone")


# --- Scenarios, time

func check_scenarios() -> void:
	var play := func(options: Dictionary, ticks: int) -> String:
		await tools.run("start", options)
		return (await tools.run("run", {"ticks": ticks})).fingerprint
	var first: String = await play.call({"id": "almost_full", "seed": 3}, 500)
	same(await play.call({"id": "almost_full", "seed": 3}, 500), first, "the same seed gives the same game")
	ok(await play.call({"id": "almost_full", "seed": 4}, 500) != first, "another seed another one")
	await tools.run("start", {"id": "almost_full", "seed": 3})
	await tools.run("run", {"ticks": 100})
	await tools.run("restart")
	same([sim().game_seed, tools.active.seed], [3, 3], "restart keeps the seed")
	same((await tools.run("run", {"ticks": 500})).fingerprint, first, "and the game with it")
	ok((await tools.run("start", {"id": "nothing"})).error.contains("almost_full"), "an unknown scenario names the known ones")
	var until: Dictionary = await tools.run("run", {"ticks": 5000, "until": "cleared"})
	same([until.stopped, sim().cleared > 0], ["until", true], "it runs until a condition holds")
	ok((await tools.run("run", {"until": "never"})).has("error"), "an unknown condition is an error")
	ok((await tools.run("run", {"ticks": 0})).has("error") and (await tools.run("run", {"ticks": 100000000})).has("error"), "no run without a limit")
	same((await tools.run("run", {"ticks": 9000000, "timeout": 0.3})).stopped, "timeout", "a long one stops when its time is up")
	(func() -> void:
		await create_timer(0.2).timeout
		tools.run("stop")).call()
	same((await tools.run("run", {"ticks": 9000000, "timeout": 20.0})).stopped, "cancelled", "and when asked to")

	await tools.run("start", {"id": "two_drops"})
	await tools.run("run", {"ticks": 400})
	var used := []
	for part: Dictionary in tools.recorder.parts:
		used.append_array(part.entries)
	same(used.filter(func(one: Array) -> bool: return one[0] == 200).map(func(one: Array) -> Array: return [one[2], one[3]]), [["move", 1], ["move", 1], ["drop", null]], "three commands on one tick keep their order")

	await tools.run("pause")
	var tick: int = sim().tick
	for i in 10:
		await physics_frame
	same(sim().tick, tick, "held, the game stands still")
	same((await tools.run("step")).tick, tick + 1, "one step is one tick")
	same([paused, tools.clock.held], [true, true], "and it stays held")
	await tools.run("resume")
	same(paused, false, "it goes on")
	paused = true
	tools.clock.hold()
	await tools.run("resume")
	same(paused, true, "a pause of the game itself isn't undone")
	paused = false
	Engine.time_scale = 0.8
	await tools.run("speed", {"factor": 0.5})
	ok(is_equal_approx(Engine.time_scale, 0.4), "half speed is half of the game's own", Engine.time_scale)
	Engine.time_scale = 0.6
	tools.clock.watch()
	ok(is_equal_approx(Engine.time_scale, 0.3), "also when the game changes it meanwhile", Engine.time_scale)
	await tools.run("speed", {"factor": 1.0})
	ok(is_equal_approx(Engine.time_scale, 0.6), "normal speed gives the game its own back", Engine.time_scale)
	Engine.time_scale = 1.0

	# A game that doesn't report the command it was given
	sim().command_used.disconnect(tools.command)
	tools.active = {"id": "x", "seed": 1, "preset": "", "commands": [[1, "drop"]]}
	tools._script_from = sim().tick
	await tools.run("run", {"ticks": 5})
	has_text(tools.recorder.reason, "didn't report it", "a command that isn't reported stops the recording")
	same(tools.recorder.on, false, "because a replay would miss it")


# --- The rolling history

func check_recording() -> void:
	var recorder: RefCounted = tools.recorder
	await tools.run("start", {"id": "empty"})
	await tools.run("run", {"ticks": 200})
	same([recorder.window().from_tick, recorder.window().checkpoints], [0, 4], "below its length it keeps everything")
	await tools.run("run", {"ticks": 1000})
	var window: Dictionary = recorder.window()
	ok(window.seconds >= 5.0 and window.seconds < 6.1, "after 1200 ticks it reaches back 5 s", window)
	same([window.to_tick, int(window.from_tick) % 60, window.reason], [1200, 0, ""], "and starts with a checkpoint")
	same(recorder.parts[0].tick, window.from_tick, "the first part is that checkpoint")
	ok(recorder.parts.all(func(part: Dictionary) -> bool: return part.entries.all(func(one: Array) -> bool: return one[0] > part.tick and one[0] <= part.tick + 60)), "every command is in the part of its tick")
	same(recorder.bytes, recorder.parts.reduce(func(sum: int, part: Dictionary) -> int: return sum + part.bytes, 0), "its size is right after parts were dropped")

	recorder.limit = 3000
	await tools.run("run", {"ticks": 300})
	window = recorder.window()
	ok(window.recording and window.bytes <= 3000 and window.seconds < 5.0, "with too little memory the window gets shorter", window)
	has_text(window.reason, "is the limit", "and says so")
	same(recorder.parts[0].tick, window.from_tick, "still from a checkpoint on")
	recorder.limit = 500
	await tools.run("run", {"ticks": 100})
	same(recorder.on, false, "if one checkpoint doesn't fit, it stops")
	has_text(recorder.window().reason, "one checkpoint", "and says why")
	recorder.limit = 8 << 20

	await tools.run("start", {"id": "empty"})
	await tools.run("run", {"ticks": 100})
	sim().tick = 5000
	await tools.run("run", {"ticks": 10})
	window = recorder.window()
	same(window.from_tick, 5001, "after a jump of the game it starts again")
	has_text(window.reason, "by itself", "and says that")

	await tools.run("start", {"id": "empty"})
	await tools.run("run", {"ticks": 500})
	sim().spawned += 1  # breaks the rule about grains
	same((await tools.run("run", {"ticks": 50})).stopped, "check", "a failed check stops the run")
	var failed: int = tools.failure.tick
	for i in 900:
		sim().step()
	window = recorder.window()
	ok(window.from_tick < failed and window.to_tick == failed + 100, "after a failure it goes on for a third, and then keeps what it has", [window, failed])
	same(tools.failure.tick, failed, "the first failure is the one that is kept")
	has_text(window.reason, "to keep", "and says that")

	# State that can't be saved
	var keep: Callable = tools.sim._calls.save
	tools.sim._calls.save = func() -> Dictionary: return {"node": self}
	has_text(recorder.begin(tools.sim), "state.node is a Object", "a state with an object in it is refused")
	tools.sim._calls.save = keep
	tools.sim._calls.erase("save")
	has_text(recorder.begin(tools.sim), "gives no save", "no save, no recording")
	tools.sim._calls.save = keep


# --- Replay

func check_replay() -> void:
	await tools.run("start", {"id": "empty", "seed": 11})
	await tools.run("run", {"ticks": 700})
	sim().queue.append(["drop", null])
	await tools.run("run", {"ticks": 130})
	await tools.run("set", {"id": "sim.fall_every", "value": 3})
	await tools.run("run", {"ticks": 170})
	var capture: Dictionary = await tools.run("capture", {"note": "start in the middle"})
	var folder: String = "user://devtools/captures/" + capture.id
	var data: Dictionary = files.read_json(folder + "/replay.json").data
	var states: Dictionary = files.read_json(folder + "/states.json").data
	ok(data.start.tick > 600 and data.end.tick == 1000.0, "the recording starts in the middle of the game", data.start.tick)
	same(data.start["values"]["sim.fall_every"], 6.0, "with the settings of that moment")
	same(data.entries.map(func(one: Array) -> Array: return [one[1], one[2]]), [["command", "drop"], ["value", "sim.fall_every"]], "and both the command and the change of a setting", )
	await tools.run("reset")
	var played: Dictionary = await tools.run("replay", {"id": capture.id})
	same([played.verdict, played.difference, played.stopped_at], ["same", {}, 1000], "it runs the same way again")
	ok(played.compared.checkpoints >= 5, "all checkpoints were compared", played.compared)
	same(sim().fall_every, 3, "with the change on the way")
	played = await tools.run("replay", {"id": capture.id, "stop_at": 800})
	same([played.stopped_at, sim().tick, paused], [800, 800, true], "it can stop at a tick and stays held there")
	same(files.read_json(folder + "/replay.json").data, data, "a replay leaves the evidence as it is")

	var try := func(change: Callable) -> Dictionary:
		var other: Dictionary = data.duplicate(true)
		change.call(other)
		return await tools.player.replay(other, states)
	for wrong: Array in [["another project", func(d: Dictionary) -> void: d.project_id = "x"], ["another schema", func(d: Dictionary) -> void: d.schema = 9], ["no end", func(d: Dictionary) -> void: d.erase("end")],
			["entries out of order", func(d: Dictionary) -> void: d.entries.reverse()], ["a broken entry", func(d: Dictionary) -> void: d.entries[0] = [1, 2]], ["an entry before the start", func(d: Dictionary) -> void: d.entries[0][0] = 1],
			["a state that isn't the checkpoint's", func(d: Dictionary) -> void: d.start.state = files.pack({"tick": int(d.start.tick), "cells": sim().cells, "cursor": 0, "spawned": 0, "cleared": 0, "seed": 1, "rng": 5}); d.start.fingerprint = "0"],
			["a value out of range", func(d: Dictionary) -> void: d.start["values"]["sim.fall_every"] = 500]]:
		var answer: Dictionary = await try.call(wrong[1])
		ok(answer.get("verdict") == "incompatible" and answer.error != "" or wrong[0].begins_with("a state") and answer.get("verdict") == null and answer.difference != {}, "%s: %s" % [wrong[0], answer.get("error", "found by the comparison")], answer)
	var gone: Dictionary = await try.call(func(d: Dictionary) -> void: d.entries[1][2] = "sim.gone")
	same(gone.verdict, "broke_off", "a setting that is gone breaks it off: " + gone.error)
	var other: Dictionary = await try.call(func(d: Dictionary) -> void: d.entries[0][0] += 40)
	ok(other.difference != {} and not other.difference.precise, "one command 40 ticks later: the first checkpoint that differs is named", other.difference)
	ok(other.difference.agreed_until < other.difference.tick and "state." in other.difference.what, "and what differs: " + str(other.difference.get("what")), other.difference)
	same((await tools.player.replay(data, states, -1, 0.0)).verdict, "broke_off", "no time left breaks it off, and isn't taken for a success")

	# With a number for every tick the exact one is known
	tools.sim._calls.hash = func() -> int: return hash(sim().save())
	await tools.run("start", {"id": "empty", "seed": 12})
	tools.sim._calls.hash = func() -> int: return hash(sim().save())
	tools.recorder.begin(tools.sim)
	await tools.run("run", {"ticks": 100})
	sim().queue.append(["drop", null])
	await tools.run("run", {"ticks": 100})
	capture = await tools.run("capture")
	data = files.read_json("user://devtools/captures/%s/replay.json" % capture.id).data
	same(data.tick_hashes["values"].size(), 200, "a number for each tick")
	same(typeof(data.tick_hashes["values"][0]), TYPE_STRING, "as text, so that 64 bits survive")
	await tools.open_scene("res://main.tscn")
	tools.clock.hold()
	tools.sim._calls.hash = func() -> int: return hash(sim().save())
	data.entries[0][0] = 105
	var exact: Dictionary = await tools.player.replay(data, files.read_json("user://devtools/captures/%s/states.json" % capture.id).data)
	same([exact.difference.precise, exact.difference.tick], [true, 101], "then the first tick that differs is exact")
	has_text(exact.difference.what, "at tick 120", "and the next checkpoint says what")

	# Float physics: the same way within a tolerance, although no number is the same
	await tools.open_scene("res://main.tscn")
	var drift := [0.0]
	var float_rules := func(within: float) -> void:
		var game: RefCounted = sim()
		tools.simulation({"tick": func() -> int: return game.tick, "step": current_scene.advance, "apply": func(name: String, what: Variant) -> void: game.queue.append([name, what]), "tolerance": within,
			"save": func() -> Dictionary: return {"rules": game.save(), "at": Vector2(game.tick * 0.5 + drift[0], 3.0), "speed": 1.0 + drift[0]}, "load": func(state: Dictionary) -> void: game.restore(state.rules), "hash": func() -> int: return hash(drift[0])})
	float_rules.call(0.01)
	same([tools.sim.exact, tools.sim.support().replay], [false, "within a tolerance"], "a tolerance says that the game isn't exact")
	tools.recorder.begin(tools.sim)
	await tools.run("run", {"ticks": 150})
	capture = await tools.run("capture")
	var floats: Dictionary = files.read_json("user://devtools/captures/%s/replay.json" % capture.id).data
	var kept: Dictionary = files.read_json("user://devtools/captures/%s/states.json" % capture.id).data
	var again := func(by: float, with: Dictionary) -> Dictionary:
		await tools.open_scene("res://main.tscn")
		tools.clock.hold()
		float_rules.call(0.01)
		drift[0] = by
		var result: Dictionary = await tools.player.replay(floats, with)
		drift[0] = 0.0
		result.merge(load("res://addons/godotkit_devtools/command_line.gd").judge(result, floats, {}))
		return result
	var near: Dictionary = await again.call(0.004, kept)
	same([near.verdict, near.difference, near.compared.checkpoints > 1], ["same", {}, true], "a little off everywhere: the same course")
	var bare: Dictionary = await again.call(0.004, {})
	same([bare.verdict, bare.compared.checkpoints, bare.difference], ["inconclusive", 0, {}], "without the states nothing can be compared, and it says so: " + bare.text)
	var off: Dictionary = await again.call(0.5, kept)
	ok(off.get("verdict") == "incompatible" and "state.at" in off.error, "far off: refused at the start, with the field that differs", off)

	# A game without everything that a replay needs
	await tools.open_scene("res://main.tscn")
	tools.sim._calls.erase("apply")
	same([tools.sim.support().replay, tools.sim.support().checkpoints], ["none", true], "without apply there is no replay, but there are checkpoints")
	has_text((await tools.player.replay(data, {})).error, "gives no apply", "and it says what is lacking")
	ok((await tools.run("replay", {"id": "20200101-000000-000-0000"})).has("error"), "an unknown capture is an error")
	ok((await tools.run("replay", {"id": "../../x"})).has("error"), "a path is no id")


# --- Captures

func check_captures() -> void:
	var folder := "user://devtools/captures"
	await tools.run("start", {"id": "empty"})
	await tools.run("run", {"ticks": 100})
	push_error("a known error of the test")
	push_warning("a known warning of the test")
	await tools.run("set", {"id": "sim.fall_every", "value": 9})
	var first: Dictionary = await tools.run("capture", {"note": "one"})
	var report: Dictionary = files.read_json("%s/%s/report.json" % [folder, first.id]).data
	same([report.tick, report.scenario, report.seed, report.note, report.project.id], [100.0, "empty", 1.0, "one", "fixture-0001"], "a capture says where it was made")
	same(report.changed_settings, {"sim.fall_every": {"now": 9.0, "default": 6.0}}, "and what was changed")
	same(report.project.code.code.length(), 16, "and from which code")
	ok(report.missing.any(func(one: Dictionary) -> bool: return one.what == "screenshot"), "and what is missing", report.missing)
	var errors: Dictionary = files.read_json("%s/%s/errors.json" % [folder, first.id]).data
	same(errors.errors.map(func(one: Dictionary) -> Array: return [one.kind, one.text]), [["error", "a known error of the test"], ["warning", "a known warning of the test"]], "with the errors of the run")
	same(errors.errors[0].tick, 100.0, "and their tick")
	ok(not paused or tools.clock.held, "the game isn't left paused by a capture")
	same(Array(DirAccess.get_directories_at(folder)), [first.id], "no temporary folder is left")
	var before := FileAccess.get_file_as_bytes("%s/%s/replay.json" % [folder, first.id])
	var second: Dictionary = await tools.run("capture")
	ok(second.id != first.id and FileAccess.get_file_as_bytes("%s/%s/replay.json" % [folder, first.id]) == before, "a second one doesn't touch the first")

	var captures: GDScript = load("res://addons/godotkit_devtools/captures.gd")
	same(captures.annotate(first.id, "kept", true), "", "one can be protected")
	tools.config.keep_captures = 3
	DirAccess.make_dir_recursive_absolute(folder + "/20200101-000000-000-dead")
	FileAccess.open(folder + "/20200101-000000-000-dead/report.json", FileAccess.WRITE).store_string("{broken")
	DirAccess.make_dir_recursive_absolute(folder + "/my own notes")
	DirAccess.make_dir_recursive_absolute("user://devtools/pulled/20200101-000000-000-0001")
	files.write_json("user://devtools/pulled/20200101-000000-000-0001/report.json", report)
	var made := []
	var removed := []
	for i in 5:
		var one: Dictionary = await tools.run("capture")
		made.append(one.id)
		removed.append_array(one.removed)
	same(removed, [second.id, made[0], made[1]], "beyond three, the oldest go")
	for kept: String in ["captures/" + first.id, "captures/20200101-000000-000-dead", "captures/my own notes", "pulled/20200101-000000-000-0001"]:
		ok(DirAccess.dir_exists_absolute("user://devtools/" + kept), "%s stays" % kept.get_slice("/", 1).left(24))
	same(captures.find("20200101-000000-000-dead"), {}, "a damaged one can't be used")
	same(captures.list().filter(func(one: Dictionary) -> bool: return one.error != "").size(), 1, "and is listed as damaged")

	# Not written completely: a file where its folder should be
	var evidence: Dictionary = tools._collect("x", false)
	evidence.report.id = "20300101-000000-000-0000"
	DirAccess.make_dir_recursive_absolute(folder + "/20300101-000000-000-0000/there")
	var failed: Dictionary = captures.write(evidence, null, 20)
	ok("isn't complete" in failed.get("error", ""), "one that can't be finished is an error, not half a capture", failed)
	ok(DirAccess.dir_exists_absolute(folder + "/20300101-000000-000-0000/there"), "and leaves what was there")
	same(captures.list().filter(func(one: Dictionary) -> bool: return ".part" in one.id).size(), 0, "what is unfinished isn't listed")
	tools._capturing = true
	ok((await tools.run("capture")).has("error"), "two at the same time aren't possible")
	tools._capturing = false
	await tools.run("record", {"on": false})
	var bare: Dictionary = await tools.run("capture")
	same([bare.support.replay, bare.support.reason], ["none", "turned off"], "without a recording it says that there is none")
	ok((await tools.run("replay", {"id": bare.id})).has("error"), "and can't be replayed")
