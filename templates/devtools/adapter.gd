extends RefCounted
## What GodotKit's development tools may see and change in this game. It belongs to the game: write it like any other script, and keep it in Git.
## Nothing in the game refers to this file or to the tools, and release exports leave both out.
## How to write it: the "In-game development tools" guide of the game-verify skill.


## Once at the start: scenarios
func setup(_tools: Object) -> void:
	pass


## Each time a scene has started: its settings, metrics, checks and simulation. They go away with the scene.
func scene(_tools: Object, _root: Node) -> void:
	pass
	# A setting. Its current value is the default, "sim" becomes its group, and changing it goes through the game's own code:
	# _tools.value("sim.fall_every", {"min": 1, "max": 30, "unit": "ticks", "get": func() -> int: return _root.sim.fall_every, "set": func(to: int) -> void: _root.sim.fall_every = to})
	# A number to watch:
	# _tools.metric("sim.grains", {"get": func() -> int: return _root.sim.grains(), "pin": true})
