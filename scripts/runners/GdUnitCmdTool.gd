extends "res://addons/gdUnit4/bin/GdUnitCmdTool.gd"
## Runs gdUnit4 unchanged, then writes down which engine errors its tests expected: the ones raised inside an
## assert_error(...) call. Each call expects one error, so any others it raises are left out, and verify.ps1 reports them.
## gdUnit4 itself ignores push_error and engine errors by default, and everything outside a test.
## The file name matters: gdUnit4 looks for it on the command line.

var _audit := Audit.new()


class Audit extends Logger:
	var _script_errors := {}
	var _other_errors := {}
	var _mutex := Mutex.new()

	func _log_error(_function: String, _file: String, _line: int, code: String, rationale: String, _editor_notify: bool,
			error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		for trace in script_backtraces:
			for i in trace.get_frame_count():
				if not trace.get_frame_file(i).ends_with("GdUnitGodotErrorAssertImpl.gd"):
					continue
				var context: Variant = load("res://addons/gdUnit4/src/core/thread/GdUnitThreadManager.gd").get_current_context()
				var call_id: int = context.get_assert().get_instance_id()
				var errors := _script_errors if error_type == ERROR_TYPE_SCRIPT else _other_errors
				_mutex.lock()
				if not errors.has(call_id):
					errors[call_id] = str(rationale if rationale != "" else code).get_slice("\n", 0)
				_mutex.unlock()
				return

	func save(path: String) -> void:
		var file := FileAccess.open(path, FileAccess.WRITE)
		# gdUnit4 fails a test with a script error that wasn't the expected one, so in a passing call it was.
		for call_id: int in _script_errors:
			file.store_line(_script_errors[call_id])
		for call_id: int in _other_errors:
			if not _script_errors.has(call_id):
				file.store_line(_other_errors[call_id])


func _initialize() -> void:
	OS.add_logger(_audit)
	super()


func _finalize() -> void:
	OS.remove_logger(_audit)
	if OS.has_environment("GODOTKIT_EXPECTED"):
		_audit.save(OS.get_environment("GODOTKIT_EXPECTED"))
	super()
