extends RefCounted
## What play.ps1 and capture.ps1 ask for, as arguments behind "--". Only names that the game registered and numbers are accepted: no paths, code or method names.
## The answer is one line on the output: DEVTOOLS {json}
## A phone hands no arguments to a game. There perf-phone.ps1 leaves them in user://devtools/request.json, which counts for one start, and reads answer.json.

const DevFiles := preload("files.gd")
const DevBench := preload("bench.gd")
const REQUEST := DevFiles.ROOT + "/request.json"
const ANSWER := DevFiles.ROOT + "/answer.json"
const PREFIX := "--devtools-"
const KNOWN: Array[String] = ["list", "scenario", "seed", "preset", "ticks", "until", "timeout", "run", "replay", "stop-at", "pace", "capture", "bench", "set", "fps"]
## The verdicts of a replay that a caller may take for "all is well"
const GOOD: Array[String] = ["same", "fixed", "same_so_far"]


static var _given: Variant = null
static var _by_file := false


## The arguments, and on a phone those of a request that waits. It is removed as soon as it is read, so the next start is an ordinary one.
static func _arguments() -> PackedStringArray:
	if _given == null:
		_given = OS.get_cmdline_user_args()
		if OS.has_feature("android") and FileAccess.file_exists(REQUEST):
			var asked := DevFiles.read_json(REQUEST)
			DirAccess.remove_absolute(REQUEST)
			# One that was left behind, by a cable that came loose, mustn't change a start of days later
			if asked.has("data") and asked.data.get("arguments") is Array and absf(Time.get_unix_time_from_system() - float(asked.data.get("at", 0))) < 60.0:
				_given = PackedStringArray(asked.data.arguments.map(str))
				_by_file = true
	return _given


## "sand.columns:144+glass.finish:Clear tint" as {id: value}. A value is JSON, or else text.
static func read_settings(text: String) -> Dictionary:
	var found := {}
	for part in text.split("+", false):
		var json := JSON.new()
		var value := part.get_slice(":", 1) if ":" in part else ""
		found[part.get_slice(":", 0).strip_edges()] = json.data if json.parse(value) == OK else value
	return found


static func read() -> Dictionary:
	var found := {}
	for argument in _arguments():
		if argument.begins_with(PREFIX):
			var name := argument.trim_prefix(PREFIX).get_slice("=", 0)
			found[name] = argument.get_slice("=", 1) if "=" in argument else "true"
	return found


## Lists need only setup(), so they end before the game's main scene does anything
static func answer_at_once(tools: Node) -> bool:
	var asked := read()
	for name: String in asked:
		if name not in KNOWN:
			_finish(tools, {"error": "unknown option %s%s" % [PREFIX, name]}, 2)
			return true
	for name: String in ["seed", "ticks", "stop-at"]:
		if asked.has(name) and not asked[name].is_valid_int():
			_finish(tools, {"error": "%s%s takes a whole number, not '%s'" % [PREFIX, name, asked[name]]}, 2)
			return true
	if asked.get("list") == "scenarios":
		_finish(tools, {"scenarios": tools.describe_scenarios(), "problems": tools.problems}, 0)
		return true
	return false


static func run(tools: Node) -> void:
	var asked := read()
	if not asked:
		return
	var timeout := float(asked.get("timeout", "60"))
	var pace := float(asked.get("pace", "0"))
	if asked.has("replay"):
		var played: Dictionary = await tools.replay(asked.replay, int(asked.get("stop-at", "-1")), timeout, pace)
		if asked.has("run"):
			_finish(tools, played, 2 if played.verdict in ["incompatible", "broke_off"] else 0 if played.verdict in GOOD else 1)
		else:
			tools.show_overlay().say("%s: %s" % [str(played.verdict).capitalize(), played.get("text", played.get("error", ""))], played.verdict not in GOOD)
		return
	var result := {}
	if asked.has("scenario"):
		var options := {}
		for name: String in ["seed", "preset"]:
			if asked.has(name):
				options[name] = asked[name]
		if asked.has("set"):
			options.set = read_settings(asked.set)
		result = await tools.start(asked.scenario, options)
	elif asked.has("preset"):
		result = tools.presets.load_preset(asked.preset)
	if result.has("error"):
		push_error("GodotKit devtools: " + result.error)
	if not asked.has("run") and not asked.has("bench"):
		return
	if result.has("error"):
		_finish(tools, result, 2)
		return
	if asked.has("bench"):
		var known: Dictionary = tools.scenarios.get(asked.get("scenario", ""), {})
		result.merge(await DevBench.run(tools, int(asked.get("ticks", known.get("ticks", 0))), float(asked.bench), float(asked.get("fps", "60"))), true)
		result.settings = tools.values.snapshot()
		result.errors = tools.errors.recent().filter(func(item: Dictionary) -> bool: return item.kind != "warning")
		_finish(tools, result, {"HOLDS": 0, "UNMEASURED": 2}.get(result.verdict, 1))
		return
	var about: Dictionary = tools.scenarios.get(asked.get("scenario", ""), {})
	var ran: Dictionary = await tools.player.run(int(asked.get("ticks", about.get("ticks", 600))), asked.get("until", str(about.get("until", ""))), timeout, pace)
	result.merge(ran, true)
	tools.metrics.sample()
	result.metrics = tools.metrics.summary()
	result.errors = tools.errors.recent().filter(func(item: Dictionary) -> bool: return item.kind != "warning")
	if asked.has("capture") or ran.get("failure"):
		result.capture = await tools.capture("made by a run without a window" if DisplayServer.get_name() == "headless" else "made by a run")
	_finish(tools, result, 2 if ran.has("error") or ran.get("stopped") in ["error", "timeout", "scene"] else 1 if ran.failure or result.errors else 0)


static func _finish(tools: Node, result: Dictionary, code: int) -> void:
	result.exit = code
	print("DEVTOOLS " + JSON.stringify(result, "", false, true))
	if _by_file:
		DevFiles.write_json(ANSWER, result)
	tools.get_tree().quit(code)


## What a replay shows, given what was recorded and whether the code is still the same. "Fixed" needs proof of each part: the code is another one, the course
## is the recorded one up to the tick before the failure, the state differs in that tick, and the same check ran there and held. Whatever lacks is said.
static func judge(result: Dictionary, data: Dictionary, code: Dictionary) -> Dictionary:
	var then: Dictionary = data.code if data.get("code") is Dictionary else {}
	var known: bool = str(then.get("code", "")) != "" and str(code.get("code", "")) != ""
	var same_code: Variant = str(then.code) == str(code.code) if known else null
	var out := {"recorded": {"code": then.get("code", ""), "commit": then.get("commit", ""), "failure": data.get("failure")}, "now": {"code": code.get("code", ""), "commit": code.get("commit", "")}, "same_code": same_code}
	if result.has("verdict"):
		return out
	var before: Variant = data.get("failure")
	var now: Dictionary = result.failure
	var gap: Dictionary = result.difference
	var compared: Dictionary = result.compared
	var nothing: bool = compared.checkpoints == 0 and compared.tick_numbers == 0
	var where := ""
	if gap:
		where = "The states agree up to tick %d and differ %s%s." % [gap.agreed_until, "at tick %d" % gap.tick if gap.precise else "at tick %d, so the difference began in between" % gap.tick, " (%s)" % gap.what if gap.what else ""]
	elif nothing:
		where = "There was no checkpoint on the way to compare."
	elif compared.every_tick:
		where = "Every tick agrees, and so do %d checkpoint(s)." % compared.checkpoints
	else:
		where = "%d checkpoint(s) agree, the last one at tick %d; the ticks between them weren't compared." % [compared.checkpoints, compared.until]
	var at := int(before.tick) if before is Dictionary and before else -1
	var check: Dictionary = result.get("recorded_check", {})
	if at >= 0 and at <= int(result.from_tick):
		out.verdict = "too_late"
		out.text = "%s failed at tick %d, before this recording starts at tick %d, so it can't show the cause. %s" % [before.check, at, result.from_tick, where]
	elif now and at >= 0 and now.check == before.check and int(now.tick) == at:
		out.verdict = "reproduced"
		out.text = "%s fails again at tick %d. %s" % [now.check, now.tick, where]
	elif now and at >= 0:
		out.verdict = "other_failure"
		out.text = "%s fails at tick %d; recorded was %s at tick %d. %s" % [now.check, now.tick, before.check, at, where]
	elif now:
		out.verdict = "new_failure"
		out.text = "%s fails at tick %d, which the recording didn't have. %s" % [now.check, now.tick, where]
	elif result.stopped_at < (at if at >= 0 else int(result.end_tick)):
		out.verdict = "differs_so_far" if gap else "inconclusive" if nothing else "same_so_far"
		out.text = "Stopped at tick %d, before %s. %s" % [result.stopped_at, "the failure at tick %d" % at if at >= 0 else "the end at tick %d" % result.end_tick, where]
	elif at >= 0:
		var lacks := _what_a_fix_lacks(result, before, at, same_code)
		if check.get("outcome") == "held" and same_code == true:
			out.verdict = "not_reproduced"
			out.text = "%s doesn't fail again although the code is the same: something that decides it isn't in the recording. %s" % [before.check, where]
		elif lacks:
			out.verdict = "inconclusive"
			out.lacks = lacks
			out.text = "%s, but this doesn't show that it is fixed: %s. %s" % ["%s holds at tick %d now" % [before.check, at] if check.get("outcome") == "held" else "No check fails", lacks, where]
		else:
			out.verdict = "fixed"
			out.text = "%s failed at tick %d when this was recorded, and holds there now. The game ran as recorded up to tick %d%s." % [before.check, at, at - 1, ", every tick compared" if compared.every_tick else ""]
	elif gap:
		out.verdict = "differs"
		out.text = where
	elif nothing:
		out.verdict = "inconclusive"
		out.text = "No check fails, but nothing shows that the game went the way it was recorded. " + where
	else:
		out.verdict = "same"
		out.text = where
	var errors: Dictionary = result.get("errors", {})
	if errors.get("count", 0) and out.verdict in GOOD:
		out.without_errors = out.verdict
		out.verdict = "inconclusive"
		out.text = "The run reported %d error(s), the first: %s. Without them it would be: %s. %s" % [errors.count, errors.first[0].text, str(out.without_errors).replace("_", " "), out.text]
	return out


static func _what_a_fix_lacks(result: Dictionary, before: Dictionary, at: int, same_code: Variant) -> String:
	var gap: Dictionary = result.difference
	var until: int = result.compared.until
	var check: Dictionary = result.get("recorded_check", {})
	if check.get("outcome") != "held":
		return check.get("why", "'%s' can't run: it reported an error at tick %d" % [before.check, at] if check.get("outcome") == "error" else "'%s' didn't run at tick %d" % [before.check, at])
	if gap and gap.tick < at:
		return "the game went another way before tick %d, where it failed" % at
	if not result.compared.exact:
		return "the states were only compared within a tolerance, so a small difference could have avoided it. The test decides"
	if until >= at:
		return "tick %d still ends in the recorded state, so the check judges it differently, not the game" % at
	if until < at - 1 or not gap or gap.tick != at:
		return "nothing was compared %s, so the game may have avoided the failure there. For proof, give the simulation a `hash` in the adapter, and capture again with the defect; or let the test decide" % ("between tick %d and %d" % [until, at] if until < at - 1 else "at tick %d itself" % at)
	if same_code == null:
		return "it is unknown whether the code changed, because the recording or this build doesn't name its code"
	return ""
