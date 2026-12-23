extends RefCounted
## The game's own simulation, as its adapter describes it. The game keeps its ticks, commands, random numbers and state; this only calls what it was given.
##
##   tick   func() -> int          number of the last finished tick
##   step   func() -> void         runs exactly one tick, now
##   save   func() -> Dictionary   everything that decides what happens next, with the state of its random numbers. Not the input that waits for the next tick.
##   load   func(state) -> void    puts that back
##   apply  func(name, data)       gives the game a command that its next tick uses, the same way as play does. Plain data only
##   hash   func() -> int          optional: a number for the whole state, with that of its random numbers, taken after every tick. Only with it can a replay prove a fix
##   seed   func() -> int          optional
##   refresh func() -> void        optional: redraw after ticks that ran while the game was paused
##   rate   ticks per second (60)
##   tolerance  for float physics: how far numbers may be apart in a replay. `exact` is then false. Only checkpoints whose state was kept can be compared.

const KEYS: Array[String] = ["tick", "step", "save", "load", "apply", "hash", "seed", "refresh", "rate", "exact", "tolerance", "owner"]

var owner: Object
var rate := 60.0
var exact := true
var tolerance := 0.0
var _calls := {}


func setup(about: Dictionary) -> String:
	for key: Variant in about:
		if key not in KEYS:
			return "unknown key '%s'. There are: %s" % [key, ", ".join(KEYS)]
		if about[key] is Callable:
			if not about[key].is_valid():
				return "'%s' can't be called" % key
			_calls[key] = about[key]
	if not can("tick"):
		return "it needs a 'tick'"
	rate = float(about.get("rate", 60.0))
	tolerance = float(about.get("tolerance", 0.0))
	exact = bool(about.get("exact", tolerance <= 0.0))
	return "" if rate > 0.0 else "'rate' must be above 0"


func can(what: String) -> bool:
	return _calls.has(what)


func tick() -> int:
	return int(_calls.tick.call())


func step() -> void:
	_calls.step.call()


func save() -> Variant:
	return _calls.save.call()


## Returns "" or why the game didn't take it
func restore(state: Variant) -> String:
	var answer: Variant = _calls.load.call(state)
	return answer if answer is String else "load() refused the state" if answer is bool and not answer else ""


func apply(name: String, data: Variant) -> void:
	_calls.apply.call(name, data)


func state_hash() -> int:
	return int(_calls.hash.call())


func current_seed() -> Variant:
	return int(_calls.seed.call()) if can("seed") else null


func refresh() -> void:
	if can("refresh"):
		_calls.refresh.call()


## What can be claimed about a recording, each on its own: commands are written down, a scenario can be set up again, a replay gives the same states.
func support() -> Dictionary:
	var lacking := ["step", "save", "load", "apply"].filter(func(what: String) -> bool: return not can(what))
	return {
		"step": can("step"),
		"checkpoints": can("save") and can("load"),
		"replay": "none" if lacking else "exact" if exact else "within a tolerance",
		"reason": "the game's adapter gives no " + ", ".join(lacking) if lacking else "",
	}


## Where two states first differ, as "path: a, not b". "" if they agree, with numbers allowed to differ by `within`.
static func first_difference(a: Variant, b: Variant, within := 0.0, at := "state") -> String:
	if (a is float or a is int) and (b is float or b is int):
		var same: bool = a == b if within <= 0.0 else absf(a - b) <= within
		return "" if same else "%s: %s, not %s" % [at, b, a]
	if typeof(a) != typeof(b):
		return "%s: a %s, not a %s" % [at, type_string(typeof(b)), type_string(typeof(a))]
	match typeof(a):
		TYPE_DICTIONARY:
			for key: Variant in a:
				if not b.has(key):
					return "%s.%s is gone" % [at, key]
				var found := first_difference(a[key], b[key], within, "%s.%s" % [at, key])
				if found:
					return found
			for key: Variant in b:
				if not a.has(key):
					return "%s.%s is new" % [at, key]
			return ""
		TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4, TYPE_COLOR, TYPE_QUATERNION:
			for i in (2 if a is Vector2 else 3 if a is Vector3 else 4):
				if absf(a[i] - b[i]) > within:
					return "%s: %s, not %s" % [at, b, a]
			return ""
	if typeof(a) == TYPE_ARRAY or typeof(a) >= TYPE_PACKED_BYTE_ARRAY:
		if a == b:
			return ""
		if a.size() != b.size():
			return "%s has %d entries, not %d" % [at, b.size(), a.size()]
		for i: int in a.size():
			var found := first_difference(a[i], b[i], within, "%s[%d]" % [at, i])
			if found:
				return found
		return ""
	return "" if a == b else "%s: %s, not %s" % [at, str(b).left(80), str(a).left(80)]
