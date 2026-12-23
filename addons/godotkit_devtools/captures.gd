extends RefCounted
## Captures: one folder each in user://devtools/captures, with report.json as the entry. It is made under a temporary name, and gets its real one when it is
## complete. Works on plain data only, so that writing can happen on another thread.

const DevFiles := preload("files.gd")
const DevRecorder := preload("recorder.gd")
const SCHEMA := 1
const MAX_STATES := 4 * 1024 * 1024
## All that a capture made here can consist of. A folder with anything else in it has something of somebody's, and is never removed.
const OWN_FILES: Array[String] = ["report.json", "replay.json", "states.json", "settings.json", "metrics.json", "errors.json", "screenshot.png"]
const ASIDE := ".old-"

## Writing happens on another thread, and a note may be saved meanwhile
static var _lock := Mutex.new()


## evidence: {report, history, settings, metrics, errors}. Returns {"id", "folder", "missing", "removed", "not_removed"} or {"error"}.
static func write(evidence: Dictionary, image: Image, keep: int) -> Dictionary:
	var report: Dictionary = evidence.report
	var id: String = report.id
	var folder := "%s/%s" % [DevFiles.CAPTURES, id]
	var part := "%s/.part-%s" % [DevFiles.CAPTURES, id]
	var error := DirAccess.make_dir_recursive_absolute(part)
	if error != OK:
		return {"error": "can't make a folder for it: " + error_string(error)}
	report.project.code = DevFiles.identify_code()
	if image:
		if image.is_compressed():
			image.decompress()
		image.convert(Image.FORMAT_RGB8)
		_keep(report, "screenshot", "screenshot.png", DevFiles.write_bytes(part + "/screenshot.png", image.save_png_to_buffer()))
	if evidence.history:
		_write_history(report, evidence.history, part)
	_keep(report, "settings", "settings.json", DevFiles.write_json(part + "/settings.json", evidence.settings))
	_keep(report, "metrics", "metrics.json", DevFiles.write_lines(part + "/metrics.json", evidence.metrics))
	_keep(report, "errors", "errors.json", DevFiles.write_json(part + "/errors.json", evidence.errors))
	var wrong := DevFiles.write_json(part + "/report.json", report)
	if not wrong:
		error = DirAccess.rename_absolute(part, folder)
		wrong = error_string(error) if error != OK else ""
	if wrong:
		return {"error": "the capture isn't complete: %s. What there is stays in %s" % [wrong, ProjectSettings.globalize_path(part)]}
	var room := _retire(maxi(1, keep), report.project.id)
	return {"id": id, "folder": ProjectSettings.globalize_path(folder), "missing": report.missing, "removed": room.removed, "not_removed": room.left, "support": report.support, "failure": report.failure, "window": report.window}


static func _keep(report: Dictionary, name: String, file: String, wrong: String) -> void:
	if wrong:
		report.missing.append({"what": name, "why": wrong})
	else:
		report.artifacts[name] = file


static func _write_history(report: Dictionary, history: Dictionary, part: String) -> void:
	var first: Dictionary = history.parts[0]
	var entries := []
	var checkpoints := []
	var hashes := []
	for one: Dictionary in history.parts:
		if one != first:
			checkpoints.append({"tick": one.tick, "fingerprint": one.fingerprint})
		for entry: Array in one.entries:
			entries.append([entry[0], entry[1], entry[2], DevFiles.pack(DevRecorder.given(entry[3])) if entry[1] == "command" else entry[3]])
		for number: int in one.hashes:
			hashes.append(str(number))
	if history.end.tick > history.parts[-1].tick:
		checkpoints.append({"tick": history.end.tick, "fingerprint": history.end.fingerprint})
	var replay := {"schema": SCHEMA, "kind": "godotkit.replay", "project_id": report.project.id, "game": report.project.name, "capture": report.id, "code": report.project.code, "scene": report.scene,
		"timing": {"ticks_per_second": history.rate, "exact": history.exact, "tolerance": history.tolerance},
		"start": {"tick": first.tick, "fingerprint": first.fingerprint, "values": first["values"], "state": DevFiles.pack(bytes_to_var(first.state))},
		"entries": entries, "checkpoints": checkpoints, "tick_hashes": {"from_tick": first.tick + 1, "values": hashes}, "end": {"tick": history.end.tick, "fingerprint": history.end.fingerprint},
		"events": history.events.map(func(event: Array) -> Array: return [event[0], event[1], DevFiles.pack(DevRecorder.given(event[2]))]), "failure": report.failure}
	_keep(report, "replay", "replay.json", DevFiles.write_lines(part + "/replay.json", replay))
	# Later checkpoints, the newest first, as far as there is room: they let a replay say what differs, not only that something does
	var states := []
	var size := 0
	var list: Array = history.parts.slice(1)
	list.append(history.end)
	list.reverse()
	for one: Dictionary in list:
		if states and states[0].tick == one.tick:
			continue
		size += one.state.size() * 3
		if size > MAX_STATES:
			report.missing.append({"what": "states of %d checkpoints" % (list.size() - states.size()), "why": "larger than %d MB together; their fingerprints are in the replay" % (MAX_STATES / 1048576)})
			break
		states.push_front({"tick": one.tick, "state": DevFiles.pack(bytes_to_var(one.state))})
	_keep(report, "states", "states.json", DevFiles.write_lines(part + "/states.json", {"schema": SCHEMA, "states": states}))


## Is this report.json, from a folder named `id`, a capture of this game that these tools can read? "" or why not. The same rules as in devtools-data.ps1.
static func judge_report(report: Dictionary, id: String, project_id: String) -> String:
	if not _is(report.get("kind"), "godotkit.capture"):
		return "this is no capture"
	if not DevFiles.is_whole(report.get("schema")) or int(report.schema) != SCHEMA:
		return "it has schema %s, and these tools read %d" % [report.get("schema"), SCHEMA]
	if report.get("project") is not Dictionary or not _is(report.project.get("id"), project_id) or project_id == "":
		return "it belongs to another project (%s)" % (report.project.get("name", "unknown") if report.get("project") is Dictionary else "unknown")
	if not _is(report.get("id"), id):
		return "its report is that of another capture (%s)" % report.get("id")
	if report.get("support") is not Dictionary or report.get("window") is not Dictionary:
		return "its report isn't complete"
	return ""


## Is this a recording that can be played? "" or why not. Finds everything that can be known without touching the game.
static func judge_replay(data: Dictionary, project_id: String) -> String:
	if not _is(data.get("kind"), "godotkit.replay") or not DevFiles.is_whole(data.get("schema")) or int(data.schema) != SCHEMA:
		return "this isn't a recording that these tools can read (kind %s, schema %s)" % [data.get("kind"), data.get("schema")]
	if not _is(data.get("project_id"), project_id):
		return "it belongs to another game"
	for key: String in ["timing", "start", "end", "tick_hashes"]:
		if data.get(key) is not Dictionary:
			return "the recording is damaged: it has no " + key
	for key: String in ["entries", "checkpoints"]:
		if data.get(key) is not Array:
			return "the recording is damaged: it has no " + key
	for key: String in ["ticks_per_second", "tolerance"]:
		if data.timing.get(key) is not float and data.timing.get(key) is not int:
			return "the recording is damaged: it doesn't say its " + key
	if data.timing.get("exact") is not bool:
		return "the recording is damaged: it doesn't say whether it is exact"
	var start: Dictionary = data.start
	if not DevFiles.is_whole(start.get("tick")) or not DevFiles.is_whole(data.end.get("tick")) or data.end.tick < start.tick:
		return "the recording is damaged: its first and last tick aren't usable"
	if start.get("fingerprint") is not String or start.get("values") is not Dictionary or not start.has("state") or not DevFiles.is_packed(start.state):
		return "the recording is damaged: its first checkpoint isn't complete"
	if not DevFiles.is_whole(data.tick_hashes.get("from_tick", 0)) or data.tick_hashes.get("values", []) is not Array:
		return "the recording is damaged: its numbers for each tick aren't usable"
	var before := int(start.tick)
	for one: Variant in data.checkpoints:
		if one is not Dictionary or not DevFiles.is_whole(one.get("tick")) or one.get("fingerprint") is not String or int(one.tick) <= before or one.tick > data.end.tick:
			return "the recording is damaged: its checkpoints aren't in order or complete"
		before = int(one.tick)
	before = int(start.tick) + 1
	for i: int in data.entries.size():
		var entry: Variant = data.entries[i]
		var wrong := ""
		if entry is not Array or entry.size() != 4 or not DevFiles.is_whole(entry[0]) or entry[1] is not String or entry[1] not in ["command", "value"] or entry[2] is not String or entry[2] == "":
			wrong = "it isn't [tick, \"command\" or \"value\", name, data]"
		elif int(entry[0]) < before:
			wrong = "it is for tick %d, and the one before it, or the start, is later" % entry[0]
		# What was changed or sent after the last tick waits for the next one
		elif entry[0] > data.end.tick + 1:
			wrong = "it is for tick %d, after the end" % entry[0]
		elif entry[1] == "command" and not DevFiles.is_packed(entry[3]):
			wrong = "the data of the command '%s' can't be read" % entry[2]
		if wrong:
			return "the recording is damaged at entry %d: %s" % [i, wrong]
		before = int(entry[0])
	var failure: Variant = data.get("failure")
	if failure != null and (failure is not Dictionary or failure and (failure.get("check") is not String or not DevFiles.is_whole(failure.get("tick")))):
		return "the recording is damaged: its failed check isn't usable"
	return ""


static func _is(value: Variant, text: String) -> bool:
	return value is String and value == text


## Newest first, with the reason in `error` if one can't be used. Pulled ones from a device are in a folder of their own, and nothing there is ever removed.
static func list(project_id: String) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for root: String in [DevFiles.CAPTURES, DevFiles.PULLED]:
		if not DirAccess.dir_exists_absolute(root):
			continue
		for id in DirAccess.get_directories_at(root):
			if DevFiles.is_name(id):
				found.append(_read(root, id, project_id))
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.id > b.id)
	return found


static func _read(root: String, id: String, project_id: String) -> Dictionary:
	var folder := "%s/%s" % [root, id]
	var read := DevFiles.read_json(folder + "/report.json")
	var wrong: String = read.error if read.has("error") else judge_report(read.data, id, project_id)
	return {"id": id, "folder": folder, "pulled": root == DevFiles.PULLED, "report": read.get("data", {}), "error": wrong}


## One as in list(). Its `error` says why it can't be used, also when there is none.
static func find(id: String, project_id: String) -> Dictionary:
	if DevFiles.is_name(id):
		for root: String in [DevFiles.CAPTURES, DevFiles.PULLED]:
			if DirAccess.dir_exists_absolute("%s/%s" % [root, id]):
				return _read(root, id, project_id)
	return {"id": id, "folder": "", "pulled": false, "report": {}, "error": "there is no capture '%s'" % id}


## Adds a note or changes the protection, and leaves everything else as it is
static func annotate(id: String, project_id: String, note: Variant, protect: Variant) -> String:
	_lock.lock()
	var found := find(id, project_id)
	var wrong: String = found.error
	if not wrong:
		if note != null:
			found.report.note = str(note).left(2000)
		if protect != null:
			found.report.protected = bool(protect)
		wrong = DevFiles.write_json(found.folder + "/report.json", found.report)
	_lock.unlock()
	return wrong


## Removes the oldest captures of this game beyond `keep`. Only those that are provably its own count: not protected, not pulled, readable, of this project,
## and with nothing else in their folder. Returns {"removed": [ids], "left": [{id, why}]}, with those that would have been old enough.
static func _retire(keep: int, project_id: String) -> Dictionary:
	var removed: Array[String] = []
	var left: Array[Dictionary] = []
	_lock.lock()
	_put_back(project_id)
	var kept := 0
	for one in list(project_id):
		if one.pulled or one.error or one.report.get("protected", false):
			continue
		var strange := _what_else(one.folder)
		if not strange:
			kept += 1
			if kept <= keep:
				continue
			strange = _remove(one.id, project_id)
			if not strange:
				removed.append(one.id)
				continue
		if kept >= keep:
			left.append({"id": one.id, "why": strange})
	_lock.unlock()
	return {"removed": removed, "left": left}


## Moves it aside first, in one step: whoever is writing a note finds either the whole capture or none. Then looks again, and only then removes file by file.
static func _remove(id: String, project_id: String) -> String:
	var folder := "%s/%s" % [DevFiles.CAPTURES, id]
	var aside := "%s/%s%s" % [DevFiles.CAPTURES, ASIDE, id]
	if DirAccess.dir_exists_absolute(aside) or DirAccess.rename_absolute(folder, aside) != OK:
		return "its folder is in use"
	var read := DevFiles.read_json(aside + "/report.json")
	var wrong: String = read.error if read.has("error") else judge_report(read.data, id, project_id)
	if not wrong and read.data.get("protected", false):
		wrong = "it was protected just now"
	if not wrong:
		wrong = _what_else(aside)
	if wrong:
		DirAccess.rename_absolute(aside, folder)
		return wrong
	# The report last: with it, what is left of an interrupted removal can still be told to be ours
	for file: String in OWN_FILES.slice(1) + OWN_FILES.slice(0, 1):
		if FileAccess.file_exists(aside.path_join(file)):
			DirAccess.remove_absolute(aside.path_join(file))
	return "" if DirAccess.remove_absolute(aside) == OK else "not all of it could be removed: " + ProjectSettings.globalize_path(aside)


## A removal that was cut off left the folder aside. It gets its name again, and is judged like any other.
static func _put_back(project_id: String) -> void:
	var root := DirAccess.open(DevFiles.CAPTURES)
	if root == null:
		return
	root.include_hidden = true
	for name in root.get_directories():
		var id := name.trim_prefix(ASIDE)
		if name.begins_with(ASIDE) and DevFiles.is_name(id) and not root.dir_exists(id):
			var read := DevFiles.read_json("%s/%s/report.json" % [DevFiles.CAPTURES, name])
			if read.has("data") and judge_report(read.data, id, project_id) == "":
				root.rename(name, id)


## "" if the folder holds nothing but the files of a capture
static func _what_else(folder: String) -> String:
	var parent := DirAccess.open(folder.get_base_dir())
	var inside := DirAccess.open(folder)
	if parent == null or inside == null:
		return "its folder can't be read"
	if parent.is_link(folder.get_file()):
		return "its folder is a link"
	inside.include_hidden = true
	for name in inside.get_directories():
		return "there is a folder in it: " + name
	for name in inside.get_files():
		if name not in OWN_FILES:
			return "there is another file in it: " + name
		if inside.is_link(name):
			return "%s in it is a link" % name
	return ""
