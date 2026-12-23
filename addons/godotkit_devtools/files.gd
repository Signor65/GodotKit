extends RefCounted
## Names, paths and files of the development tools. A file is written completely or not at all.

const VERSION := "1.1.1"
const ROOT := "user://devtools"
const PRESETS := ROOT + "/presets"
const CAPTURES := ROOT + "/captures"
const PULLED := ROOT + "/pulled"
const CONFIG := "res://devtools/devtools.json"
const ADAPTER := "res://devtools/adapter.gd"
const BUILD := "res://devtools/build.json"
const MAX_JSON := 64 * 1024 * 1024

static var _id_rule := RegEx.create_from_string("^[a-z0-9_]+(\\.[a-z0-9_]+)*$")
static var _name_rule := RegEx.create_from_string("^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$")


## Of a setting, metric, scenario or check: "sand.fall_speed"
static func is_id(text: String) -> bool:
	return text.length() <= 64 and _id_rule.search(text) != null


## Of a preset or capture. It becomes a file name, so no dots, slashes or names that Windows reserves.
static func is_name(text: String) -> bool:
	return _name_rule.search(text) != null and text.to_lower() not in ["con", "prn", "aux", "nul"] and not text.to_lower().match("com?") and not text.to_lower().match("lpt?")


static func write_bytes(path: String, bytes: PackedByteArray) -> String:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var part := "%s.%d.part" % [path, OS.get_process_id()]
	var file := FileAccess.open(part, FileAccess.WRITE)
	if file == null:
		return "can't write %s: %s" % [path.get_file(), error_string(FileAccess.get_open_error())]
	file.store_buffer(bytes)
	file.flush()
	var error := file.get_error()
	file.close()
	if error == OK:
		error = DirAccess.rename_absolute(part, path)
	if error != OK:
		DirAccess.remove_absolute(part)
		return "can't write %s: %s" % [path.get_file(), error_string(error)]
	return ""


static func write_json(path: String, data: Dictionary) -> String:
	return write_bytes(path, (JSON.stringify(data, "\t", false, true) + "\n").to_utf8_buffer())


## For long lists: one line for each entry of the object, instead of one for each number
static func write_lines(path: String, data: Dictionary) -> String:
	var lines: Array[String] = []
	for key: String in data:
		lines.append("%s: %s" % [JSON.stringify(key), JSON.stringify(data[key], "", false, true)])
	return write_bytes(path, ("{\n" + ",\n".join(lines) + "\n}\n").to_utf8_buffer())


## Returns {"data": Dictionary} or {"error": String}. Never prints an engine error for a bad file.
static func read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"error": "%s doesn't exist" % path.get_file()}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"error": "can't open %s: %s" % [path.get_file(), error_string(FileAccess.get_open_error())]}
	if file.get_length() > MAX_JSON:
		return {"error": "%s is larger than %d MB" % [path.get_file(), MAX_JSON / 1048576]}
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		return {"error": "%s isn't valid JSON (line %d: %s)" % [path.get_file(), json.get_error_line(), json.get_error_message()]}
	if json.data is not Dictionary:
		return {"error": "%s doesn't hold a JSON object" % path.get_file()}
	return {"data": json.data}


## Game states keep their exact types in JSON: 64-bit integers, vectors, packed arrays. Objects can't get in or out.
static func pack(value: Variant) -> Variant:
	return JSON.from_native(value)


static func unpack(value: Variant) -> Variant:
	return JSON.to_native(value)


## Is this what pack() writes? Anything else becomes null, or loses a part, without a word to the caller.
static func is_packed(value: Variant) -> bool:
	var again: Variant = JSON.parse_string(JSON.stringify(pack(unpack(value)), "", true, true))
	return JSON.stringify(again, "", true, true) == JSON.stringify(value, "", true, true)


## A whole number from JSON, where every number is a float
static func is_whole(value: Variant) -> bool:
	return value is int or value is float and is_finite(value) and value == floorf(value)


## Where in this value is something that can't be saved? "" if nowhere.
static func find_unsaveable(value: Variant, at := "state", depth := 0) -> String:
	if depth > 32:
		return at.left(60) + "... is nested too deeply, or contains itself"
	match typeof(value):
		TYPE_OBJECT, TYPE_CALLABLE, TYPE_SIGNAL, TYPE_RID:
			return "%s is a %s" % [at, type_string(typeof(value))]
		TYPE_ARRAY:
			for i: int in value.size():
				var found := find_unsaveable(value[i], "%s[%d]" % [at, i], depth + 1)
				if found:
					return found
		TYPE_DICTIONARY:
			for key: Variant in value:
				var found := find_unsaveable(key, "a key of " + at, depth + 1)
				if not found:
					found = find_unsaveable(value[key], "%s.%s" % [at, key], depth + 1)
				if found:
					return found
	return ""


static func fingerprint(bytes: PackedByteArray) -> String:
	if bytes.is_empty():
		return "empty"
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(bytes)
	return context.finish().hex_encode().left(16)


## Sorts by time, and two in the same millisecond still differ.
static func new_id() -> String:
	var now := Time.get_unix_time_from_system()
	var local := Time.get_datetime_dict_from_system()
	return "%04d%02d%02d-%02d%02d%02d-%03d-%04x" % [local.year, local.month, local.day, local.hour, local.minute, local.second, int(fmod(now, 1.0) * 1000.0), randi_seeded() & 0xffff]


## The game's own global random numbers must not change because of a capture.
static func randi_seeded() -> int:
	var own := RandomNumberGenerator.new()
	own.randomize()
	return own.randi()


## Local time with its offset from UTC: 2026-12-23T16:19:07+02:00
static func now_text() -> String:
	var bias: int = Time.get_time_zone_from_system().bias
	return "%s%s%02d:%02d" % [Time.get_datetime_string_from_system(), "-" if bias < 0 else "+", absi(bias) / 60, absi(bias) % 60]


# --- Which code made this evidence?

## A fingerprint of the game's scripts, scenes, resources and shaders, and the Git commit when there is one. An export carries the one it was made from.
static func identify_code() -> Dictionary:
	if not OS.has_feature("editor"):
		return read_json(BUILD).get("data", {"code": "", "commit": "", "from": "export"})
	var paths: Array[String] = []
	_collect("res://", paths)
	paths.sort()
	var all := HashingContext.new()
	all.start(HashingContext.HASH_SHA256)
	for path in paths:
		all.update((path + "\n").to_utf8_buffer())
		# Line endings differ between a checkout and an editor's save
		var text := FileAccess.get_file_as_string(path).replace("\r\n", "\n").to_utf8_buffer()
		if text:
			all.update(text)
	return {"code": all.finish().hex_encode().left(16), "files": paths.size(), "commit": _commit(), "from": "project"}


static func _collect(folder: String, into: Array[String]) -> void:
	if FileAccess.file_exists(folder.path_join(".gdignore")):
		return
	for file in DirAccess.get_files_at(folder):
		if file.get_extension() in ["gd", "tscn", "tres", "gdshader", "gdshaderinc"]:
			into.append(folder.path_join(file))
	for sub in DirAccess.get_directories_at(folder):
		if not sub.begins_with(".") and not (folder == "res://" and sub in ["addons", "android", "builds", "test", "tests"]):
			_collect(folder.path_join(sub), into)


## Reads .git by hand, because starting git would hold up the game.
static func _commit() -> String:
	var folder := ProjectSettings.globalize_path("res://").trim_suffix("/")
	while folder and not FileAccess.file_exists(folder + "/.git") and not DirAccess.dir_exists_absolute(folder + "/.git"):
		var up := folder.get_base_dir()
		if up == folder:
			return ""
		folder = up
	var git := folder + "/.git"
	if FileAccess.file_exists(git):  # a worktree: "gitdir: <folder>"
		git = _line(git).trim_prefix("gitdir: ")
		if git.is_relative_path():
			git = folder.path_join(git)
	var head := _line(git + "/HEAD")
	if not head.begins_with("ref: "):
		return head
	var ref := head.trim_prefix("ref: ")
	var shared := git
	if FileAccess.file_exists(git + "/commondir"):
		shared = git.path_join(_line(git + "/commondir")).simplify_path()
	for place: String in [git, shared]:
		if FileAccess.file_exists(place.path_join(ref)):
			return _line(place.path_join(ref))
	if FileAccess.file_exists(shared + "/packed-refs"):
		for line in FileAccess.get_file_as_string(shared + "/packed-refs").split("\n"):
			if line.strip_edges().ends_with(" " + ref):
				return line.get_slice(" ", 0)
	return ""


static func _line(path: String) -> String:
	return FileAccess.get_file_as_string(path).get_slice("\n", 0).strip_edges() if FileAccess.file_exists(path) else ""
