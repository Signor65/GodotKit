extends Logger
## Keeps the last engine and script errors since the tools started. Calls come from any thread.

const KEEP := 50
const KINDS: Array[String] = ["error", "warning", "script", "shader"]

## Set by the main thread; good enough to say when an error came
var tick := -1
var total := 0

var _lock := Mutex.new()
var _items: Array[Dictionary] = []


func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, script_backtraces: Array[ScriptBacktrace]) -> void:
	var item := {"kind": KINDS[error_type] if error_type < KINDS.size() else "error", "text": rationale if rationale else code, "at": "%s:%d %s" % [file, line, function], "msec": Time.get_ticks_msec(), "tick": tick}
	for trace in script_backtraces:
		if trace.get_frame_count():
			item.script = "%s:%d %s" % [trace.get_frame_file(0), trace.get_frame_line(0), trace.get_frame_function(0)]
			break
	_lock.lock()
	total += 1
	_items.append(item)
	if _items.size() > KEEP:
		_items.pop_front()
	_lock.unlock()


func recent() -> Array[Dictionary]:
	_lock.lock()
	var copy := _items.duplicate(true)
	_lock.unlock()
	return copy


## Not warnings
func count() -> int:
	return recent().filter(func(item: Dictionary) -> bool: return item.kind != "warning").size()
