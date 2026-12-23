extends RefCounted
## The rolling history: checkpoints of the game's state and everything that went into the ticks between them.
##
## A checkpoint at tick T is the state after tick T finished, before anything of tick T + 1. An entry belongs to the tick that used it, and entries of one tick
## keep their order. So a checkpoint and the entries after it are enough to run on from there. Old history goes one whole part at a time, a checkpoint with
## its entries, and what is left always starts with a checkpoint. If memory runs short the window gets shorter, and says so. After a failed check it runs on
## for a third of its length and then keeps what it has, so that the ticks before the failure can't roll out.

const DevFiles := preload("files.gd")
const DevSimulation := preload("simulation.gd")
const DevValues := preload("values.gd")

var seconds := 30.0
var limit := 8 * 1024 * 1024
var every := 1.0

var on := false
## Why it isn't recording, or why the window is shorter than it should be
var reason := ""
var bytes := 0
var last_tick := 0
## Cost of the last checkpoint in microseconds
var cost := 0
var parts: Array[Dictionary] = []
var events: Array[Array] = []
## Events have an allowance of their own, an eighth of the limit
var event_bytes := 0

var _sim: DevSimulation
var _values: DevValues
var _close_at := -1
var _end := {}
## Events that were refused, so that one in every tick doesn't fill the log
var _refused := {}


func _init(values: DevValues) -> void:
	_values = values


## Starts afresh at the current tick. Returns "" or why it can't.
func begin(sim: DevSimulation, why := "") -> String:
	stop("")
	_sim = sim
	if sim == null:
		return _fail("the game has registered no simulation")
	if not sim.can("save"):
		return _fail("the game's adapter gives no save, so there is nothing to replay from")
	var lost := DevFiles.find_unsaveable(sim.save())
	if lost:
		return _fail("save() must return plain data: " + lost)
	reason = why
	on = true
	last_tick = sim.tick()
	_checkpoint()
	return ""


func stop(why: String) -> void:
	on = false
	reason = why
	parts.clear()
	events.clear()
	event_bytes = 0
	bytes = 0
	_close_at = -1
	_end = {}


func _fail(why: String) -> String:
	stop(why)
	return why


## kind: "command" or "value". Returns "" or why the recording had to end.
func add(kind: String, name: String, data: Variant) -> String:
	if not on or _end:
		return ""
	var kept: Variant = data
	if kind == "command":
		var wrong := DevFiles.find_unsaveable(data, "data")
		if wrong:
			# Without this command a replay would take another course
			stop("the command '%s' can't be recorded: %s" % [name, wrong])
			return reason
		kept = _own(data)
	parts[-1].entries.append([last_tick + 1, kind, name, kept])
	var size := 48 + name.length() + _size(kept)
	parts[-1].bytes += size
	bytes += size
	return ""


## Returns "" or, the first time, why it wasn't noted. Nothing depends on an event, so the recording goes on.
func note_event(name: String, data: Variant) -> String:
	if not on or _end:
		return ""
	var wrong := DevFiles.find_unsaveable(data, "data")
	if wrong:
		if _refused.has(name):
			return ""
		_refused[name] = true
		return "the event '%s' can't be noted: %s" % [name, wrong]
	events.append([last_tick, name, _own(data)])
	event_bytes += 48 + name.length() + _size(events[-1][2])
	while events.size() > 200 or event_bytes > limit / 8:
		var old: Array = events.pop_front()
		event_bytes -= 48 + old[1].length() + _size(old[2])
	return ""


## The game may use its arrays and dictionaries again for the next touch. So those are kept as bytes, which nothing can change, and which know their size.
static func _own(data: Variant) -> Variant:
	return data if typeof(data) < TYPE_OBJECT else var_to_bytes(data)


## The data of a command or event as the game gave it. Bytes that a game gives are wrapped too, so bytes here are always a wrapping.
static func given(kept: Variant) -> Variant:
	return bytes_to_var(kept) if kept is PackedByteArray else kept


static func _size(kept: Variant) -> int:
	match typeof(kept):
		TYPE_NIL: return 0
		TYPE_PACKED_BYTE_ARRAY: return kept.size()
		TYPE_STRING, TYPE_STRING_NAME, TYPE_NODE_PATH: return 8 + 2 * str(kept).length()
	return 16


## A check failed at this tick: don't let its cause roll out
func keep_failure(tick: int) -> void:
	if on and _close_at < 0:
		_close_at = tick + roundi(seconds * _sim.rate / 3.0)


## After each finished tick
func ticked(tick: int) -> void:
	if not on or _end:
		return
	if tick != last_tick + 1:
		begin(_sim, "the game went from tick %d to %d by itself, so the history starts there" % [last_tick, tick])
		return
	last_tick = tick
	if _sim.can("hash"):
		parts[-1].hashes.append(_sim.state_hash())
		parts[-1].bytes += 8
		bytes += 8
	if tick - parts[-1].tick >= maxi(1, roundi(every * _sim.rate)):
		_checkpoint()
	_make_room()
	if on and _close_at >= 0 and tick >= _close_at:
		_end = _now()
		reason = "it stops at tick %d, to keep what led to the failed check" % tick


func _now() -> Dictionary:
	var state := var_to_bytes(_sim.save())
	return {"tick": last_tick, "state": state, "fingerprint": DevFiles.fingerprint(state)}


func _checkpoint() -> void:
	var from := Time.get_ticks_usec()
	var state := var_to_bytes(_sim.save())
	var part := {"tick": last_tick, "state": state, "fingerprint": DevFiles.fingerprint(state), "values": _values.snapshot(), "entries": [], "hashes": PackedInt64Array(), "bytes": state.size() + 200}
	parts.append(part)
	bytes += part.bytes
	cost = Time.get_ticks_usec() - from


func _make_room() -> void:
	# The part behind the first must still reach back far enough
	while parts.size() > 1 and last_tick - parts[1].tick >= seconds * _sim.rate:
		_drop_first()
	while bytes > limit and parts.size() > 1:
		_drop_first()
		reason = "shorter than %s s, because %.1f MB is the limit" % [String.num(seconds, 1), limit / 1048576.0]
	if bytes > limit:
		stop("one checkpoint with its commands takes more than the limit of %.1f MB" % (limit / 1048576.0))


func _drop_first() -> void:
	bytes -= parts[0].bytes
	parts.pop_front()


func window() -> Dictionary:
	if not on:
		return {"recording": false, "reason": reason}
	return {"recording": true, "from_tick": parts[0].tick, "to_tick": last_tick, "seconds": snappedf((last_tick - parts[0].tick) / _sim.rate, 0.01), "target_seconds": seconds,
		"checkpoints": parts.size(), "event_bytes": event_bytes, "every_tick": _sim.can("hash"), "commands": parts.reduce(func(sum: int, part: Dictionary) -> int: return sum + part.entries.size(), 0), "bytes": bytes, "limit_bytes": limit, "checkpoint_bytes": parts[-1].state.size(),
		"checkpoint_usec": cost, "reason": reason}


## A copy that later ticks don't change, with the state as it is now
func freeze() -> Dictionary:
	if not on:
		return {}
	var copy: Array[Dictionary] = []
	for part in parts:
		var one := part.duplicate()
		one.entries = part.entries.duplicate()
		# Packed arrays are shared between a dictionary and its copy
		one.hashes = part.hashes.duplicate()
		copy.append(one)
	return {"parts": copy, "end": _end if _end else _now(), "events": events.duplicate(), "rate": _sim.rate, "exact": _sim.exact, "tolerance": _sim.tolerance}
