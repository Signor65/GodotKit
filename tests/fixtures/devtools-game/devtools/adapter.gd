extends RefCounted
## What the development tools may see and change in the fixture. Nothing in the game refers to this file.


func setup(tools: Object) -> void:
	tools.scenario("empty", {"about": "The board as a new game has it", "tags": ["start"], "start": _start.bind(0), "seed": 1, "ticks": 600})
	tools.scenario("almost_full", {"about": "Nearly every cell taken", "tags": ["stress"], "start": _start.bind(110), "seed": 7, "ticks": 600})
	tools.scenario("two_drops", {"about": "Two drops into one column within a fall", "tags": ["regression"], "start": _start.bind(20), "seed": 3, "ticks": 400,
		"commands": [[1, "move", -1], [40, "drop"], [200, "move", 1], [200, "move", 1], [200, "drop"], [361, "drop"], [362, "drop"]]})


func scene(tools: Object, root: Node) -> void:
	var sim: RefCounted = root.sim
	tools.value("sim.fall_every", {"label": "Fall every", "unit": "ticks", "min": 1, "max": 30, "get": func() -> int: return sim.fall_every, "set": func(to: int) -> void: sim.fall_every = to, "source": "res://sim.gd", "help": "Ticks between two falls", "aliases": ["sim.fall_ticks"]})
	tools.value("sim.spawn_chance", {"label": "Spawn chance", "min": 0.0, "max": 1.0, "step": 0.01, "get": func() -> float: return sim.spawn_chance, "set": func(to: float) -> void: sim.spawn_chance = to, "source": "res://sim.gd"})
	tools.value("sim.clear_at", {"label": "Clear at", "unit": "grains", "min": 2, "max": 10, "restart": true, "get": func() -> int: return sim.clear_at, "set": func(to: int) -> void: sim.clear_at = to, "source": "res://sim.gd",
		"check": func(to: int) -> String: return "the fixture refuses 9" if to == 9 else ""})
	tools.value("look.color", {"label": "Grain colour", "get": func() -> Color: return root.grain_color, "set": func(to: Color) -> void: root.grain_color = to, "source": "res://main.gd"})
	tools.value("look.shape", {"label": "Shape", "options": ["square", "round"], "get": func() -> String: return root.shape, "set": func(to: String) -> void: root.shape = to})
	tools.value("look.offset", {"label": "Board position", "min": 0, "max": 700, "get": func() -> Vector2: return root.offset, "set": func(to: Vector2) -> void: root.offset = to})
	tools.value("look.presses", {"label": "Presses seen", "type": "int", "get": func() -> int: return root.presses.input})
	tools.metric("sim.grains", {"label": "Grains", "get": func() -> int: return sim.grains(), "warn": 90, "bad": 120, "pin": true})
	tools.metric("sim.step_ms", {"label": "Step", "unit": "ms", "kind": "the last tick", "get": func() -> float: return root.step_ms, "warn": 2.0, "bad": 8.0})
	tools.check("mass", {"get": sim.lost_grains})
	tools.condition("cleared", {"met": func() -> bool: return sim.cleared > 0, "about": "A row was cleared"})
	tools.view("grid", {"label": "Empty cells", "get": func() -> bool: return root.show_grid, "set": func(on: bool) -> void: root.show_grid = on; root.queue_redraw()})
	tools.simulation({"tick": func() -> int: return sim.tick, "step": root.advance, "save": sim.save, "load": sim.restore, "apply": func(name: String, data: Variant) -> void: sim.queue.append([name, data]),
		"hash": func() -> int: return hash(sim.save()), "seed": func() -> int: return sim.game_seed, "refresh": root.queue_redraw, "rate": 60})
	sim.ticked.connect(tools.ticked)
	sim.command_used.connect(tools.command)


func _start(root: Node, run: Dictionary, grains: int) -> void:
	root.sim.start(run.seed, grains)
