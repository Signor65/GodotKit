extends RefCounted
## Runs ticks by hand, as fast as asked and never without a limit: a number of ticks, until a condition holds, or a recording once more.

const DevFiles := preload("files.gd")
const DevSimulation := preload("simulation.gd")
const DevCaptures := preload("captures.gd")

var running := false
var replaying := false
var cancelled := false
var progress := 0.0
## The check that failed in the recording that is played: {check, tick, outcome: "" (didn't run), "held", "failed" or "error"}
var watched := {}

var _tools: Node
var _reported := false


func _init(tools: Node) -> void:
	_tools = tools


## The game reported a tick
func saw_tick() -> void:
	_reported = true


## One tick. Returns "" or what is wrong with step().
func advance(sim: DevSimulation) -> String:
	var before := sim.tick()
	_reported = false
	sim.step()
	if sim.tick() != before + 1:
		return "step() went from tick %d to %d instead of one further" % [before, sim.tick()]
	if not _reported and not replaying:
		_tools.ticked()
	return ""


## Runs up to `ticks` ticks, and less if `until` holds, a check fails or `timeout` seconds pass. pace: ticks per second, 0 for as fast as possible.
func run(ticks: int, until := "", timeout := 60.0, pace := 0.0) -> Dictionary:
	var sim: DevSimulation = _tools.sim
	if running:
		return {"error": "something is running already"}
	if sim == null:
		return {"error": "the game has registered no simulation here, so ticks can't be counted"}
	if ticks < 1 or ticks > 10000000:
		return {"error": "ticks must be 1 to 10,000,000"}
	if until and not _tools.conditions.has(until):
		return {"error": "there is no condition '%s'. There are: %s" % [until, ", ".join(_tools.conditions.keys())]}
	running = true
	cancelled = false
	var by_hand := sim.can("step")
	if by_hand:
		_tools.clock.hold()
	else:
		_tools.clock.release()
	var from := sim.tick()
	var clock := Time.get_ticks_msec()
	var why := ""
	var pacer := DevPacer.new(sim.rate if pace == 0.0 else pace, pace == 0.0)
	while not why:
		if by_hand:
			pacer.start_frame()
			while not why and pacer.more():
				why = advance(sim)
				if why:
					break
				why = _end_of_run(sim.tick() - from >= ticks, until)
		else:
			why = _end_of_run(sim.tick() - from >= ticks, until)
		progress = float(sim.tick() - from) / ticks
		if not why and Time.get_ticks_msec() - clock > timeout * 1000.0:
			why = "timeout"
		if not why and cancelled:
			why = "cancelled"
		if not why:
			await _tools.get_tree().process_frame
			if _tools.sim != sim:
				why = "scene"
	running = false
	if _tools.sim == sim:
		sim.refresh()
	var stops := {"ticks": "all ticks ran", "until": "'%s' holds" % until, "check": "a check failed", "timeout": "it took longer than %s s" % timeout, "cancelled": "it was stopped", "scene": "the game changed its scene"}
	var result := {"stopped": why if stops.has(why) else "error", "why": stops.get(why, why), "from_tick": from, "ticks": 0, "failure": _tools.failure}
	if _tools.sim == sim:
		result.ticks = sim.tick() - from
		result.tick = sim.tick()
		if sim.can("save"):
			result.fingerprint = DevFiles.fingerprint(var_to_bytes(sim.save()))
	return result


func _end_of_run(all: bool, until: String) -> String:
	if _tools.failure:
		return "check"
	if until and _tools.conditions[until].met.call():
		return "until"
	return "ticks" if all else ""


## Runs a recording from its checkpoint. `states` are the later checkpoints of the capture, for a comparison that can name what differs.
##
## What was compared is kept apart from what that shows. "until" is the last tick up to which the course is proven to be the recorded one: a checkpoint is the
## whole state, so everything before it is settled when it agrees. A number for one tick only counts if the tick before it is settled already.
func replay(data: Dictionary, states: Dictionary, stop_at := -1, timeout := 60.0, pace := 0.0) -> Dictionary:
	var sim: DevSimulation = _tools.sim
	var wrong := _prepare(data, sim)
	if wrong:
		return {"verdict": "incompatible", "error": wrong}
	running = true
	replaying = true
	cancelled = false
	_tools.clock.hold()
	_tools.recorder.stop("a recording is played back")
	_tools.failure = {}
	var recorded: Variant = data.get("failure")
	watched = {"check": recorded.check, "tick": int(recorded.tick), "outcome": ""} if recorded else {}
	var loaded: Dictionary = _tools.presets.load_values(data.start["values"])
	wrong = loaded.get("error", "")
	if not wrong:
		wrong = sim.restore(DevFiles.unpack(data.start.state))
	if not wrong and sim.tick() != int(data.start.tick):
		wrong = "after load() the game is at tick %d, not %d" % [sim.tick(), data.start.tick]
	if not wrong and not _agrees(sim, data.start.fingerprint, DevFiles.unpack(data.start.state)):
		wrong = "save() after load() gives another state than the checkpoint: " + DevSimulation.first_difference(DevFiles.unpack(data.start.state), sim.save(), sim.tolerance)
	if wrong:
		running = false
		replaying = false
		return {"verdict": "incompatible", "error": wrong, "missing_settings": loaded.get("missing", [])}

	var last := int(data.end.tick)
	if stop_at >= 0:
		last = clampi(stop_at, sim.tick(), last)
	var checkpoints := {}
	for one: Dictionary in data.checkpoints:
		checkpoints[int(one.tick)] = one.fingerprint
	var kept := {}
	for one: Dictionary in states.get("states", []):
		kept[int(one.tick)] = one.state
	var hashes: Array = data.tick_hashes.get("values", [])
	var hashes_from := int(data.tick_hashes.get("from_tick", 0))
	var entries: Array = data.entries
	var at := 0
	var failed_entry := {}
	var compared := 0
	var by_number := 0
	var agreed := int(data.start.tick)
	var difference := {}
	var from := sim.tick()
	var clock := Time.get_ticks_msec()
	var pacer := DevPacer.new(sim.rate if pace == 0.0 else pace, pace == 0.0)
	while sim.tick() < last and not wrong and not cancelled:
		pacer.start_frame()
		while sim.tick() < last and not wrong and pacer.more():
			var tick := sim.tick() + 1
			while at < entries.size() and int(entries[at][0]) <= tick:
				wrong = _enter(sim, entries[at])
				if wrong:
					failed_entry = {"tick": tick, "index": at}
					wrong = "entry %d of the recording, for tick %d, failed: %s" % [at, tick, wrong]
					break
				at += 1
			if not wrong:
				wrong = advance(sim)
			if wrong:
				break
			_tools.run_checks(tick)
			if difference:
				# A number for the whole state doesn't say what differs, but the next kept state does
				if difference.what == "" and kept.has(tick):
					var what := DevSimulation.first_difference(DevFiles.unpack(kept[tick]), sim.save(), sim.tolerance)
					difference.what = "at tick %d %s" % [tick, what if what else "they agree, so `hash` may be another function now"]
				continue
			var i := tick - hashes_from
			if sim.exact and sim.can("hash") and i >= 0 and i < hashes.size():
				by_number += 1
				if str(sim.state_hash()) != str(hashes[i]):
					difference = {"tick": tick, "agreed_until": agreed, "precise": tick == agreed + 1, "what": ""}
				elif tick == agreed + 1:
					agreed = tick
			# Within a tolerance only the state itself says something, not its fingerprint
			if checkpoints.has(tick) and (sim.exact or kept.has(tick)):
				compared += 1
				if _agrees(sim, checkpoints[tick], DevFiles.unpack(kept[tick]) if kept.has(tick) else null):
					if not difference:
						agreed = tick
				else:
					if not difference:
						# If the number for this tick agreed, it leaves something out, and then those before it prove nothing either
						if agreed == tick:
							agreed = _checkpoint_before(checkpoints, tick, int(data.start.tick))
						difference = {"tick": tick, "agreed_until": agreed, "precise": tick == agreed + 1, "what": ""}
					if kept.has(tick):
						difference.what = DevSimulation.first_difference(DevFiles.unpack(kept[tick]), sim.save(), sim.tolerance)
		progress = float(sim.tick() - from) / maxi(1, last - from)
		if wrong:
			break
		if Time.get_ticks_msec() - clock > timeout * 1000.0:
			wrong = "it took longer than %s s" % timeout
		elif sim.tick() < last:
			await _tools.get_tree().process_frame
			if _tools.sim != sim:
				wrong = "the game changed its scene"
				break
	running = false
	replaying = false
	if _tools.sim == sim:
		sim.refresh()
	var played := sim.tick() if _tools.sim == sim else -1
	if watched and watched.outcome == "" and played >= watched.tick:
		watched.why = _why_not_checked()
	var result := {"from_tick": from, "end_tick": int(data.end.tick), "stopped_at": played,
		"compared": {"checkpoints": compared, "tick_numbers": by_number, "every_tick": by_number > 0 and by_number >= (difference.tick if difference else played) - from, "until": agreed, "exact": sim.exact},
		"difference": difference, "failure": _tools.failure, "recorded_check": watched, "missing_settings": loaded.missing}
	if cancelled:
		wrong = "it was stopped"
	if failed_entry:
		result.failed_entry = failed_entry
	if wrong:
		result.merge({"verdict": "broke_off", "error": wrong})
	return result


## A check ran in a tick. What came of the one that failed in the recording is the only outcome that is kept.
func saw_check(id: String, tick: int, outcome: String) -> void:
	if replaying and watched and id == watched.check and tick == watched.tick:
		watched.outcome = outcome


func _why_not_checked() -> String:
	var about: Dictionary = _tools.checks.get(watched.check, {})
	if not about:
		return "the adapter has no check '%s' now" % watched.check
	if about.has("broken"):
		return "'%s' can't run: %s" % [watched.check, about.broken]
	if watched.tick % about.every:
		return "'%s' only runs every %d ticks now, and tick %d is none of them" % [watched.check, about.every, watched.tick]
	return "'%s' didn't run at tick %d, because another check had failed" % [watched.check, watched.tick] if _tools.failure else "'%s' didn't run at tick %d" % [watched.check, watched.tick]


static func _checkpoint_before(checkpoints: Dictionary, tick: int, start: int) -> int:
	return checkpoints.keys().reduce(func(best: int, one: int) -> int: return one if one > best and one < tick else best, start)


## Everything that can be known before the game is touched
func _prepare(data: Dictionary, sim: DevSimulation) -> String:
	if running:
		return "something is running already"
	var wrong := DevCaptures.judge_replay(data, _tools.project_id)
	if wrong:
		return wrong
	if sim == null:
		return "the game has registered no simulation in this scene"
	var support := sim.support()
	if support.replay == "none":
		return support.reason
	# With other limits, "the same" would mean something else than when it was recorded
	var now := {"ticks_per_second": sim.rate, "exact": sim.exact, "tolerance": sim.tolerance}
	for key: String in now:
		if data.timing.get(key) != now[key]:
			return "it was recorded with %s %s, and the adapter says %s now. Set it back for this replay, or capture again" % [key, data.timing.get(key), now[key]]
	return ""


func _enter(sim: DevSimulation, entry: Array) -> String:
	var before: int = _tools.errors.mine
	var wrong := ""
	if entry[1] == "command":
		sim.apply(entry[2], DevFiles.unpack(entry[3]))
	else:
		var id: String = _tools.values.resolve(entry[2])
		if not id:
			return "the setting %s doesn't exist any more" % entry[2]
		var value: Array = _tools.values.from_json(id, entry[3])
		wrong = value[1] if value[1] else _tools.values.apply(id, value[0])
	if not wrong and _tools.errors.mine != before:
		wrong = "the game reported an error while it took %s '%s'" % [entry[1], entry[2]]
	return wrong


func _agrees(sim: DevSimulation, fingerprint: String, state: Variant) -> bool:
	var now: Variant = sim.save()
	if DevFiles.fingerprint(var_to_bytes(now)) == fingerprint:
		return true
	# The same content in another order, or within the tolerance
	return state != null and DevSimulation.first_difference(state, now, 0.0 if sim.exact else sim.tolerance) == ""


## Says how many ticks fit into this frame
class DevPacer:
	var _rate: float
	var _fast: bool
	var _left := 0.0
	var _until := 0
	var _last := 0

	func _init(rate: float, fast: bool) -> void:
		_rate = rate
		_fast = fast

	func start_frame() -> void:
		var now := Time.get_ticks_usec()
		_until = now + (100000 if DisplayServer.get_name() == "headless" else 10000)
		if _last:
			_left = minf(_left + (now - _last) / 1000000.0 * _rate, _rate / 4.0)
		_last = now

	func more() -> bool:
		if _fast:
			return Time.get_ticks_usec() < _until
		_left -= 1.0
		if _left < 0.0:
			_left += 1.0
			return false
		return true
