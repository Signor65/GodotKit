extends Logger
## Keeps the last engine and script errors since the tools started. Calls come from any thread.

const KEEP := 50
const KINDS: Array[String] = ["error", "warning", "script", "shader"]

## Set by the main thread; good enough to say when an error came
var tick := -1
var total := 0
## Those that aren't warnings and came from the main thread: did the call just now report one?
var mine := 0

var _watched: Array[Dictionary] = []
var _watched_count := -1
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
	if item.kind != "warning":
		if OS.get_thread_caller_id() == OS.get_main_thread_id():
			mine += 1
		if _watched_count >= 0:
			_watched_count += 1
			if _watched.size() < 10:
				_watched.append(item)
	_items.append(item)
	if _items.size() > KEEP:
		_items.pop_front()
	_lock.unlock()


func recent() -> Array[Dictionary]:
	_lock.lock()
	var copy := _items.duplicate(true)
	_lock.unlock()
	return copy


## From here on, errors of every thread are counted, and the first ten kept however many follow
func watch() -> void:
	_lock.lock()
	_watched.clear()
	_watched_count = 0
	_lock.unlock()


## Ends watch(). Returns {"count", "first"}, without warnings.
func watched() -> Dictionary:
	_lock.lock()
	var found := {"count": maxi(0, _watched_count), "first": _watched.duplicate(true)}
	_watched_count = -1
	_lock.unlock()
	return found


## Not warnings
func count() -> int:
	return recent().filter(func(item: Dictionary) -> bool: return item.kind != "warning").size()
