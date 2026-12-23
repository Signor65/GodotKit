extends RefCounted
## Named sets of changed settings in user://devtools/presets, one JSON file each. Loading one gives exactly what was saved: settings that it doesn't name go
## back to their defaults. A preset with a value that isn't allowed changes nothing.

const DevFiles := preload("files.gd")
const DevValues := preload("values.gd")
const SCHEMA := 1

var _values: DevValues
var _project: String


func _init(values: DevValues, project: String) -> void:
	_values = values
	_project = project


static func names() -> Array[String]:
	var found: Array[String] = []
	for file in DirAccess.get_files_at(DevFiles.PRESETS) if DirAccess.dir_exists_absolute(DevFiles.PRESETS) else PackedStringArray():
		if file.ends_with(".json") and DevFiles.is_name(file.get_basename()):
			found.append(file.get_basename())
	return found


## What a preset file holds: the changed settings, and their defaults at that time
func describe(name: String, extra := {}) -> Dictionary:
	var values := {}
	var defaults := {}
	for id: String in _values.changed_ids():
		if not _values.about(id).read_only:
			values[id] = _values.to_json(id, _values.read(id))
			defaults[id] = _values.to_json(id, _values.about(id).default)
	var data := {"schema": SCHEMA, "kind": "godotkit.preset", "project_id": _project, "game": str(ProjectSettings.get_setting("application/config/name", "")), "name": name, "saved": DevFiles.now_text(), "values": values, "defaults": defaults}
	data.merge(extra)
	return data


func save(name: String, extra := {}) -> String:
	if not DevFiles.is_name(name):
		return "'%s' can't be a preset name: letters, digits, - and _, up to 64" % name
	return DevFiles.write_json("%s/%s.json" % [DevFiles.PRESETS, name], describe(name, extra))


## Returns {"data": ...} or {"error": ...}
func read(name: String) -> Dictionary:
	if not DevFiles.is_name(name):
		return {"error": "'%s' isn't a preset name" % name}
	var found := DevFiles.read_json("%s/%s.json" % [DevFiles.PRESETS, name])
	if found.has("error"):
		return found
	var wrong := judge(found.data)
	return {"error": "%s: %s" % [name, wrong]} if wrong else found


func judge(data: Dictionary) -> String:
	if data.get("kind") != "godotkit.preset" or data.get("values") is not Dictionary:
		return "this isn't a preset"
	if data.get("schema") != SCHEMA:
		return "it has schema %s, and these tools read %d" % [data.get("schema"), SCHEMA]
	if data.get("project_id") != _project:
		return "it belongs to another game (%s)" % data.get("game", "unknown")
	return ""


## Returns {"applied": [ids], "missing": [ids], "renamed": {old: new}} or {"error": text, "wrong": {id: reason}}
func load_preset(name: String) -> Dictionary:
	var found := read(name)
	return found if found.has("error") else load_values(found.data.values)


## The same for values that come from elsewhere, such as a capture
func load_values(given: Dictionary) -> Dictionary:
	var wanted := {}
	var missing: Array[String] = []
	var renamed := {}
	var wrong := {}
	for old: String in given:
		var id := _values.resolve(old)
		if not id:
			missing.append(old)
			continue
		if id != old:
			renamed[old] = id
		var value := _values.from_json(id, given[old])
		if value[1]:
			wrong[old] = value[1]
		else:
			wanted[id] = value[0]
	if not wrong:
		for id: String in _values.changed_ids():
			if not wanted.has(id) and not _values.about(id).read_only:
				wanted[id] = _values.about(id).default
		wrong = _values.apply_all(wanted)
	if wrong:
		return {"error": "nothing was changed, because of " + "; ".join(wrong.keys().map(func(id: String) -> String: return "%s: %s" % [id, wrong[id]])), "wrong": wrong}
	return {"applied": wanted.keys(), "missing": missing, "renamed": renamed}


## [{id, a, b}] for every setting that differs. "" compares with the current values, "default" with the defaults.
func compare(a: String, b: String) -> Dictionary:
	var sides: Array[Dictionary] = []
	for name: String in [a, b]:
		if name in ["", "default"]:
			sides.append({} if name else _values.snapshot())
			continue
		var found := read(name)
		if found.has("error"):
			return found
		sides.append(found.data.values)
	var rows: Array[Dictionary] = []
	var all := {}
	for side in sides:
		all.merge(side)
	for id: String in all:
		var known := _values.resolve(id)
		var fallback: Variant = _values.to_json(known, _values.about(known).default) if known else null
		var one: Variant = sides[0].get(id, fallback)
		var two: Variant = sides[1].get(id, fallback)
		if not _equal(one, two):
			rows.append({"id": id, "a": one, "b": two})
	return {"differences": rows}


static func _equal(a: Variant, b: Variant) -> bool:
	if a is Array and b is Array and a.size() == b.size():
		return range(a.size()).all(func(i: int) -> bool: return _equal(a[i], b[i]))
	return DevValues._same(a, b)
