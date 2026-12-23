extends RefCounted
## Numbers and labels that say how the game is doing. The game offers getters. They are called only a few times a second, and only while someone looks, records
## or captures. Numbers are also custom monitors of Godot, so its profiler and bench.gd see the same ones.

const DevFiles := preload("files.gd")
const KEYS: Array[String] = ["get", "label", "unit", "kind", "warn", "bad", "below", "pin", "owner"]
const HISTORY := 120

var interval := 0.25
var _items := {}
var _frames := PackedFloat32Array()
var _frame_at := 0
var _last := 0
var _wait := 0.0


func _init() -> void:
	_frames.resize(HISTORY)
	add("fps", {"get": func() -> Variant: return int(Engine.get_frames_per_second()) if _frame_at else null, "label": "FPS", "pin": true, "kind": "average of the last second"}, null, false)
	add("frame_ms", {"get": func() -> Variant: return frame_stats().average if _frame_at else null, "label": "Frame", "unit": "ms", "pin": true, "kind": "average of the last %d frames" % HISTORY}, null, false)
	add("frame_worst_ms", {"get": func() -> Variant: return frame_stats().worst if _frame_at else null, "label": "Worst frame", "unit": "ms", "pin": true, "kind": "worst of the last %d frames" % HISTORY}, null, false)
	add("draw_calls", {"get": func() -> int: return int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)), "label": "Draw calls", "kind": "the last frame"}, null, false)
	add("memory_mb", {"get": func() -> float: return Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0, "label": "Memory", "unit": "MB", "kind": "now"}, null, false)
	add("nodes", {"get": func() -> int: return int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)), "label": "Nodes", "kind": "now"}, null, false)


func add(id: String, about: Dictionary, owner: Object, monitor := true) -> String:
	if not DevFiles.is_id(id):
		return "'%s' isn't a usable id: lower case, digits, _ and dots" % id
	for key: Variant in about:
		if key not in KEYS:
			return "unknown key '%s'. There are: %s" % [key, ", ".join(KEYS)]
	if _items.has(id):
		return "it is already registered"
	if not Callable(about.get("get", Callable())).is_valid():
		return "it needs a 'get'"
	var item := {"get": about.get, "label": str(about.get("label", id.get_slice(".", id.get_slice_count(".") - 1).capitalize())), "unit": str(about.get("unit", "")), "kind": str(about.get("kind", "now")),
		"warn": about.get("warn"), "bad": about.get("bad"), "below": bool(about.get("below", false)), "pin": bool(about.get("pin", false)), "owner": owner, "monitor": &"", "history": PackedFloat32Array(), "value": null}
	var name := StringName(id.replace(".", "/"))
	if monitor and not Performance.has_custom_monitor(name):
		Performance.add_custom_monitor(name, _number.bind(id))
		item.monitor = name
	_items[id] = item
	return ""


func drop_owner(owner: Object) -> void:
	for id: String in _items.keys():
		if _items[id].owner == owner:
			if _items[id].monitor:
				Performance.remove_custom_monitor(_items[id].monitor)
			_items.erase(id)


func drop_all() -> void:
	for id: String in _items:
		if _items[id].monitor:
			Performance.remove_custom_monitor(_items[id].monitor)
	_items.clear()


func ids() -> Array:
	return _items.keys()


func about(id: String) -> Dictionary:
	return _items[id]


func _number(id: String) -> float:
	var value: Variant = _items[id].get.call() if _items.has(id) else 0.0
	return float(value) if value is float or value is int or value is bool else 0.0


## Called every frame while metrics are wanted
func frame() -> void:
	var now := Time.get_ticks_usec()
	if _last:
		_frames[_frame_at % HISTORY] = (now - _last) / 1000.0
		_frame_at += 1
		_wait += (now - _last) / 1000000.0
	_last = now
	if _wait >= interval:
		_wait = 0.0
		sample()


func stop() -> void:
	_last = 0


func sample() -> void:
	for id: String in _items:
		var item: Dictionary = _items[id]
		item.value = item.get.call()
		if item.value is float or item.value is int:
			if item.history.size() >= HISTORY:
				item.history.remove_at(0)
			item.history.append(item.value)


func frame_times() -> PackedFloat32Array:
	if _frame_at <= HISTORY:
		return _frames.slice(0, _frame_at)
	var at := _frame_at % HISTORY
	return _frames.slice(at) + _frames.slice(0, at)


func frame_stats() -> Dictionary:
	var times := frame_times()
	if times.is_empty():
		return {"average": 0.0, "worst": 0.0, "p95": 0.0, "frames": 0}
	var total := 0.0
	for time in times:
		total += time
	times.sort()
	return {"average": snappedf(total / times.size(), 0.01), "worst": snappedf(times[-1], 0.01), "p95": snappedf(times[ceili(times.size() * 0.95) - 1], 0.01), "frames": times.size()}


## 0 fine, 1 worth a look, 2 bad
func level(id: String) -> int:
	var item: Dictionary = _items[id]
	if not (item.value is float or item.value is int):
		return 0
	for step: Array in [[item.bad, 2], [item.warn, 1]]:
		if step[0] != null and (item.value <= step[0] if item.below else item.value >= step[0]):
			return step[1]
	return 0


func text(id: String) -> String:
	var item: Dictionary = _items[id]
	var value: Variant = item.value
	if value == null:
		return "-"
	return (String.num(value, 2) if value is float else str(value)) + (" " + item.unit if item.unit else "")


func summary() -> Dictionary:
	var all := {}
	for id: String in _items:
		var value: Variant = _items[id].value
		all[id] = {"value": value if value is float or value is int or value is bool or value == null else str(value), "unit": _items[id].unit, "kind": _items[id].kind}
	return all


func history() -> Dictionary:
	var all := {}
	for id: String in _items:
		if _items[id].history:
			all[id] = Array(_items[id].history)
	return {"every_seconds": interval, "values": all, "frame_ms": Array(frame_times())}
