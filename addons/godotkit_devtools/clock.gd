extends RefCounted
## Pause and speed. It only undoes what it did itself: a game that paused itself stays paused, and its own time scale is kept.

const SPEEDS: Array[float] = [0.1, 0.25, 0.5, 1.0, 2.0, 4.0]

var held := false
var speed := 1.0

var _tree: SceneTree
var _base := 1.0
var _set := 1.0


func _init(tree: SceneTree) -> void:
	_tree = tree


func is_paused() -> bool:
	return _tree.paused


func hold() -> void:
	if not _tree.paused:
		_tree.paused = true
		held = true


func release() -> void:
	if held:
		_tree.paused = false
	held = false


func set_speed(factor: float) -> void:
	watch()
	speed = clampf(factor, 0.05, 8.0)
	_set = _base * speed
	Engine.time_scale = _set


## Every frame while something is held or slowed: has the game itself changed one of them since?
func watch() -> void:
	if held and not _tree.paused:
		held = false
	if speed == 1.0:
		_base = Engine.time_scale
	elif not is_equal_approx(Engine.time_scale, _set):
		_base = Engine.time_scale
		_set = _base * speed
		Engine.time_scale = _set


func restore() -> void:
	release()
	set_speed(1.0)
