extends RefCounted
## What play.ps1 and capture.ps1 ask for, as arguments behind "--". Only names that the game registered and numbers are accepted: no paths, code or method names.
## The answer is one line on the output: DEVTOOLS {json}

const Files := preload("files.gd")
const PREFIX := "--devtools-"
const KNOWN: Array[String] = ["list", "scenario", "seed", "preset", "ticks", "until", "timeout", "run", "replay", "stop-at", "pace", "capture"]


static func read() -> Dictionary:
	var found := {}
	for argument in OS.get_cmdline_user_args():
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
			_finish(tools, played, 2 if played.verdict in ["incompatible", "broke_off"] else 0 if played.verdict in ["same", "fixed", "same_so_far"] else 1)
		else:
			tools.show_overlay().say("%s: %s" % [str(played.verdict).capitalize(), played.get("text", played.get("error", ""))], played.verdict not in ["same", "fixed", "same_so_far"])
		return
	var result := {}
	if asked.has("scenario"):
		var options := {}
		for name: String in ["seed", "preset"]:
			if asked.has(name):
				options[name] = asked[name]
		result = await tools.start(asked.scenario, options)
	elif asked.has("preset"):
		result = tools.presets.load_preset(asked.preset)
	if result.has("error"):
		push_error("GodotKit devtools: " + result.error)
	if not asked.has("run"):
		return
	if result.has("error"):
		_finish(tools, result, 2)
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
	tools.get_tree().quit(code)


## What a replay shows, given what was recorded and whether the code is still the same
static func judge(result: Dictionary, data: Dictionary, code: Dictionary) -> Dictionary:
	var then: Dictionary = data.code if data.get("code") is Dictionary else {}
	var same_code: bool = then.get("code", "") != "" and then.get("code") == code.get("code")
	var out := {"recorded": {"code": then.get("code", ""), "commit": then.get("commit", ""), "failure": data.get("failure")}, "now": {"code": code.get("code", ""), "commit": code.get("commit", "")}, "same_code": same_code}
	if result.has("verdict"):
		return out
	var before: Variant = data.get("failure")
	var now: Dictionary = result.failure
	var gap: Dictionary = result.difference
	var where := ""
	if gap:
		where = "The states agree up to tick %d and differ %s%s." % [gap.agreed_until, "at tick %d" % gap.tick if gap.precise else "at tick %d, so the difference began in between" % gap.tick, " (%s)" % gap.what if gap.what else ""]
	elif result.compared.checkpoints == 0 and not result.compared.every_tick:
		where = "There was no checkpoint on the way to compare."
	else:
		where = "All %d checkpoints agree%s." % [result.compared.checkpoints, ", and every tick" if result.compared.every_tick else ""]
	var before_tick := int(before.tick) if before is Dictionary and before else -1
	if before_tick >= 0 and before_tick <= int(result.from_tick):
		out.verdict = "too_late"
		out.text = "%s failed at tick %d, before this recording starts at tick %d, so it can't show the cause. %s" % [before.check, before_tick, result.from_tick, where]
	elif now and before_tick >= 0 and now.check == before.check and int(now.tick) == before_tick:
		out.verdict = "reproduced"
		out.text = "%s fails again at tick %d. %s" % [now.check, now.tick, where]
	elif now and before_tick >= 0:
		out.verdict = "other_failure"
		out.text = "%s fails at tick %d; recorded was %s at tick %d. %s" % [now.check, now.tick, before.check, before_tick, where]
	elif now:
		out.verdict = "new_failure"
		out.text = "%s fails at tick %d, which the recording didn't have. %s" % [now.check, now.tick, where]
	elif result.stopped_at < before_tick:
		out.verdict = "differs_so_far" if gap else "same_so_far"
		out.text = "Stopped at tick %d, before the failure at tick %d. %s" % [result.stopped_at, before_tick, where]
	elif before_tick >= 0 and gap and gap.tick < before_tick:
		out.verdict = "inconclusive"
		out.text = "%s holds now, but the game went another way before tick %d, where it failed. So this doesn't show that it is fixed. %s" % [before.check, before_tick, where]
	elif result.stopped_at >= int(result.end_tick) and not gap and result.compared.checkpoints == 0 and not result.compared.every_tick:
		out.verdict = "inconclusive"
		out.text = "No check fails, but nothing shows that the game went the way it was recorded. " + where
	elif before_tick >= 0 and same_code:
		out.verdict = "not_reproduced"
		out.text = "%s doesn't fail again although the code is the same: something that decides it isn't in the recording. %s" % [before.check, where]
	elif before_tick >= 0:
		out.verdict = "fixed"
		out.text = "%s failed at tick %d when this was recorded, and holds now. %s" % [before.check, before_tick, where]
	elif gap:
		out.verdict = "differs"
		out.text = where
	else:
		out.verdict = "same"
		out.text = where
	return out
