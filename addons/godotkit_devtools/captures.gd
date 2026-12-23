extends RefCounted
## Captures: one folder each in user://devtools/captures, with report.json as the entry. It is made under a temporary name, and gets its real one when it is
## complete. Works on plain data only, so that writing can happen on another thread.

const Files := preload("files.gd")
const SCHEMA := 1
const MAX_STATES := 4 * 1024 * 1024


## evidence: {report, history, settings, metrics, errors}. Returns {"id", "folder", "missing", "removed"} or {"error"}.
static func write(evidence: Dictionary, image: Image, keep: int) -> Dictionary:
	var report: Dictionary = evidence.report
	var id: String = report.id
	var folder := "%s/%s" % [Files.CAPTURES, id]
	var part := "%s/.part-%s" % [Files.CAPTURES, id]
	var error := DirAccess.make_dir_recursive_absolute(part)
	if error != OK:
		return {"error": "can't make a folder for it: " + error_string(error)}
	report.project.code = Files.identify_code()
	if image:
		if image.is_compressed():
			image.decompress()
		image.convert(Image.FORMAT_RGB8)
		_keep(report, "screenshot", "screenshot.png", Files.write_bytes(part + "/screenshot.png", image.save_png_to_buffer()))
	if evidence.history:
		_write_history(report, evidence.history, part)
	_keep(report, "settings", "settings.json", Files.write_json(part + "/settings.json", evidence.settings))
	_keep(report, "metrics", "metrics.json", Files.write_lines(part + "/metrics.json", evidence.metrics))
	_keep(report, "errors", "errors.json", Files.write_json(part + "/errors.json", evidence.errors))
	var wrong := Files.write_json(part + "/report.json", report)
	if not wrong:
		error = DirAccess.rename_absolute(part, folder)
		wrong = error_string(error) if error != OK else ""
	if wrong:
		return {"error": "the capture isn't complete: %s. What there is stays in %s" % [wrong, ProjectSettings.globalize_path(part)]}
	return {"id": id, "folder": ProjectSettings.globalize_path(folder), "missing": report.missing, "removed": _retire(keep), "support": report.support, "failure": report.failure, "window": report.window}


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
			entries.append([entry[0], entry[1], entry[2], Files.pack(entry[3]) if entry[1] == "command" else entry[3]])
		for number: int in one.hashes:
			hashes.append(str(number))
	if history.end.tick > history.parts[-1].tick:
		checkpoints.append({"tick": history.end.tick, "fingerprint": history.end.fingerprint})
	var replay := {"schema": SCHEMA, "kind": "godotkit.replay", "project_id": report.project.id, "game": report.project.name, "capture": report.id, "code": report.project.code, "scene": report.scene,
		"timing": {"ticks_per_second": history.rate, "exact": history.exact, "tolerance": history.tolerance},
		"start": {"tick": first.tick, "fingerprint": first.fingerprint, "values": first["values"], "state": Files.pack(bytes_to_var(first.state))},
		"entries": entries, "checkpoints": checkpoints, "tick_hashes": {"from_tick": first.tick + 1, "values": hashes}, "end": {"tick": history.end.tick, "fingerprint": history.end.fingerprint},
		"events": history.events.map(func(event: Array) -> Array: return [event[0], event[1], Files.pack(event[2])]), "failure": report.failure}
	_keep(report, "replay", "replay.json", Files.write_lines(part + "/replay.json", replay))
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
		states.push_front({"tick": one.tick, "state": Files.pack(bytes_to_var(one.state))})
	_keep(report, "states", "states.json", Files.write_lines(part + "/states.json", {"schema": SCHEMA, "states": states}))


## Newest first. Pulled ones from a device are in a folder of their own, and nothing there is ever removed.
static func list() -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for root: String in [Files.CAPTURES, Files.PULLED]:
		if not DirAccess.dir_exists_absolute(root):
			continue
		for id in DirAccess.get_directories_at(root):
			if not Files.is_name(id):
				continue
			var read := Files.read_json("%s/%s/report.json" % [root, id])
			found.append({"id": id, "folder": "%s/%s" % [root, id], "pulled": root == Files.PULLED, "report": read.get("data", {}), "error": read.get("error", "")})
	found.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.id > b.id)
	return found


static func find(id: String) -> Dictionary:
	if Files.is_name(id):
		for root: String in [Files.CAPTURES, Files.PULLED]:
			var read := Files.read_json("%s/%s/report.json" % [root, id])
			if read.has("data"):
				return {"id": id, "folder": "%s/%s" % [root, id], "report": read.data}
	return {}


## Adds a note or changes the protection, and leaves everything else as it is
static func annotate(id: String, note: Variant, protect: Variant) -> String:
	var found := find(id)
	if not found:
		return "there is no capture " + id
	if note != null:
		found.report.note = str(note).left(2000)
	if protect != null:
		found.report.protected = bool(protect)
	return Files.write_json(found.folder + "/report.json", found.report)


## Removes the oldest captures beyond `keep`. Protected ones, and those whose report can't be read, don't count and stay.
static func _retire(keep: int) -> Array[String]:
	var removed: Array[String] = []
	var kept := 0
	for one in list():
		if one.pulled or one.error or one.report.get("protected", false):
			continue
		kept += 1
		if kept <= keep:
			continue
		for file in DirAccess.get_files_at(one.folder):
			DirAccess.remove_absolute("%s/%s" % [one.folder, file])
		if DirAccess.remove_absolute(one.folder) == OK:
			removed.append(one.id)
	return removed
