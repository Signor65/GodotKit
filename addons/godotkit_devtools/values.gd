extends RefCounted
## The settings that a game offers for tuning. Reading and changing goes through the game's own getters and setters. A change is temporary: it lives in
## _wanted, is applied again when a scene that has the setting starts anew, and never reaches a file unless it is saved as a preset.

signal changed(id: String)

const DevFiles := preload("files.gd")
const KEYS: Array[String] = ["get", "set", "label", "group", "help", "type", "min", "max", "step", "unit", "options", "default", "check", "restart", "aliases", "source", "owner"]
const TYPES := {TYPE_BOOL: "bool", TYPE_INT: "int", TYPE_FLOAT: "float", TYPE_COLOR: "color", TYPE_VECTOR2: "vector2", TYPE_VECTOR3: "vector3", TYPE_VECTOR2I: "vector2i", TYPE_VECTOR3I: "vector3i", TYPE_STRING: "option"}

## Set, but the game only uses it from the next start on
var pending := {}
## What went wrong with a change that was made before a scene started again
var notes: Array[String] = []

var _items := {}
var _wanted := {}


## Returns "" or why this can't be offered.
func add(id: String, about: Dictionary, owner: Object) -> String:
	if not DevFiles.is_id(id):
		return "'%s' isn't a usable id: lower case, digits, _ and dots" % id
	for key: Variant in about:
		if key not in KEYS:
			return "unknown key '%s'. There are: %s" % [key, ", ".join(KEYS)]
	if _items.has(id):
		return "it is already registered"
	var read: Callable = about.get("get", Callable())
	if not read.is_valid():
		return "it needs a 'get'"
	var now: Variant = read.call()
	var item := about.duplicate()
	item.id = id
	item.owner = owner
	item.label = str(about.get("label", id.get_slice(".", id.get_slice_count(".") - 1).capitalize()))
	item.group = str(about.get("group", id.get_slice(".", 0).capitalize() if "." in id else "General"))
	item.unit = str(about.get("unit", ""))
	item.read_only = not Callable(about.get("set", Callable())).is_valid()
	if about.has("options"):
		item.type = "option"
		var options: Variant = about.options
		if options is Dictionary:
			item.names = options.keys().map(str)
			item.values = options.values()
		elif options is Array or options is PackedStringArray:
			item.names = Array(options).map(str)
			item.values = range(options.size()) if now is int else Array(options)
		if not item.get("names"):
			return "'options' must be a list of names, or a dictionary of name: value"
	else:
		item.type = str(about.get("type", TYPES.get(typeof(now), "")))
		if item.type not in TYPES.values() or item.type == "option":
			return "its value is a %s. Offer bool, int, float, Color, a Vector, or give 'options'" % type_string(typeof(now))
	item.default = about.get("default", now)
	var wrong := _judge(item, item.default)
	if wrong:
		return "its default is not allowed: " + wrong
	_items[id] = item
	pending.erase(id)
	if _wanted.has(id):
		var again := apply(id, _wanted[id])
		if again:
			_wanted.erase(id)
			notes.append("%s is back at its default: %s" % [id, again])
		pending.erase(id)
	return ""


func drop_owner(owner: Object) -> void:
	for id: String in _items.keys():
		if _items[id].owner == owner:
			_items.erase(id)


func ids() -> Array:
	return _items.keys()


func has(id: String) -> bool:
	return _items.has(id)


func about(id: String) -> Dictionary:
	return _items[id]


func read(id: String) -> Variant:
	return _items[id].get.call()


func is_changed(id: String) -> bool:
	return not _same(read(id), _items[id].default)


func changed_ids() -> Array:
	return _items.keys().filter(is_changed)


## Returns "" or why the game didn't take it. The value is checked first, so a wrong one never reaches the game.
func apply(id: String, value: Variant) -> String:
	if not _items.has(id):
		return "there is no setting " + id
	var item: Dictionary = _items[id]
	if item.read_only:
		return id + " is read only"
	value = _fit(item, value)
	var wrong := _judge(item, value)
	if wrong:
		return wrong
	var before: Variant = read(id)
	var answer: Variant = item.set.call(value)
	if answer is String and answer:
		return answer
	if answer is bool and not answer:
		return "the game refused %s" % text(id, value)
	if _same(value, item.default):
		_wanted.erase(id)
	else:
		_wanted[id] = value
	if item.get("restart", false) and not _same(before, value):
		pending[id] = true
	if not _same(before, read(id)):
		changed.emit(id)
	return ""


## Only changes what differs. Returns the reasons of those that failed, by id.
func reset(which: Array) -> Dictionary:
	var failed := {}
	for id: String in which:
		if _items.has(id) and not _items[id].read_only and is_changed(id):
			var wrong := apply(id, _items[id].default)
			if wrong:
				failed[id] = wrong
	return failed


## All or nothing: checks every value first, and puts everything back when the game refuses one. values: id to value, as the game has them.
func apply_all(wanted: Dictionary) -> Dictionary:
	var failed := {}
	for id: String in wanted:
		var wrong := "there is no such setting" if not _items.has(id) else "it is read only" if _items[id].read_only else _judge(_items[id], _fit(_items[id], wanted[id]))
		if wrong:
			failed[id] = wrong
	if failed:
		return failed
	var before := {}
	for id: String in wanted:
		before[id] = read(id)
		var wrong := "" if _same(before[id], wanted[id]) else apply(id, wanted[id])
		if wrong:
			before.erase(id)
			for done: String in before:
				apply(done, before[done])
			return {id: wrong}
	return {}


func forget_changes() -> void:
	_wanted.clear()


## Remembers changes for settings that only a later scene has.
func expect(id: String, value: Variant) -> void:
	_wanted[id] = value


# --- As JSON and as text

## Every setting that can be changed, by id
func snapshot() -> Dictionary:
	var all := {}
	for id: String in _items:
		if not _items[id].read_only:
			all[id] = to_json(id, read(id))
	return all


func to_json(id: String, value: Variant) -> Variant:
	var item: Dictionary = _items[id]
	if item.type == "option":
		var at: int = item.values.find(value)
		return item.names[at] if at >= 0 else str(value)
	match typeof(value):
		TYPE_COLOR: return "#" + (value as Color).to_html()
		TYPE_VECTOR2, TYPE_VECTOR2I: return [value.x, value.y]
		TYPE_VECTOR3, TYPE_VECTOR3I: return [value.x, value.y, value.z]
	return value


## Returns [value, ""] or [null, why not]
func from_json(id: String, data: Variant) -> Array:
	var item: Dictionary = _items[id]
	var number := data is float or data is int
	match item.type:
		"bool":
			if data is bool:
				return [data, ""]
		"int":
			if number and is_equal_approx(data, roundf(data)):
				return [int(data), ""]
		"float":
			if number:
				return [float(data), ""]
		"option":
			if data is String:
				var at: int = item.names.find(data)
				return [item.values[at], ""] if at >= 0 else [null, "'%s' is none of %s" % [data, ", ".join(item.names)]]
		"color":
			if data is String and Color.html_is_valid(data):
				return [Color.html(data), ""]
		_:
			var size := 2 if item.type.begins_with("vector2") else 3
			if data is Array and data.size() == size and data.all(func(n: Variant) -> bool: return n is float or n is int):
				match item.type:
					"vector2": return [Vector2(data[0], data[1]), ""]
					"vector3": return [Vector3(data[0], data[1], data[2]), ""]
					"vector2i": return [Vector2i(int(data[0]), int(data[1])), ""]
					"vector3i": return [Vector3i(int(data[0]), int(data[1]), int(data[2])), ""]
	return [null, "%s isn't a %s" % [JSON.stringify(data).left(60), item.type]]


func text(id: String, value: Variant) -> String:
	var shown: Variant = to_json(id, value)
	var unit: String = _items[id].unit
	return (String.num(shown, 4).trim_suffix(".0") if shown is float else str(shown)) + (" " + unit if unit else "")


## The new id of a setting that a preset knows under an old one, "" if nobody has it
func resolve(id: String) -> String:
	if _items.has(id):
		return id
	for other: String in _items:
		if id in _items[other].get("aliases", []):
			return other
	return ""


# --- Rules

func _fit(item: Dictionary, value: Variant) -> Variant:
	if item.type == "float" and value is int:
		return float(value)
	if item.type == "int" and value is float and is_equal_approx(value, roundf(value)):
		return int(value)
	return value


func _judge(item: Dictionary, value: Variant) -> String:
	if item.type == "option":
		if value not in item.values:
			return "it must be one of " + ", ".join(item.names)
	elif TYPES.get(typeof(value), "") != item.type:
		return "it must be a %s, not a %s" % [item.type, type_string(typeof(value))]
	var parts: Array = [value]
	if value is Vector2 or value is Vector2i:
		parts = [value.x, value.y]
	elif value is Vector3 or value is Vector3i:
		parts = [value.x, value.y, value.z]
	if item.type != "option" and item.type != "bool" and item.type != "color":
		for part: float in parts:
			if not is_finite(part):
				return "it must be a finite number"
			if item.has("min") and part < item.min and not is_equal_approx(part, item.min):
				return "%s is below the minimum, %s" % [part, item.min]
			if item.has("max") and part > item.max and not is_equal_approx(part, item.max):
				return "%s is above the maximum, %s" % [part, item.max]
	var check: Callable = item.get("check", Callable())
	var answer: Variant = check.call(value) if check.is_valid() else ""
	return answer if answer is String else "" if answer != false else "the game doesn't allow %s" % value


static func _same(a: Variant, b: Variant) -> bool:
	if (a is float or a is int) and (b is float or b is int):
		return is_equal_approx(a, b)
	if typeof(a) != typeof(b):
		return false
	if a is Vector2 or a is Vector3 or a is Color:
		return a.is_equal_approx(b)
	return a == b
