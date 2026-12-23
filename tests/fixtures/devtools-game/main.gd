extends Node2D
## Shows the fixture's rules and hands them the player's taps. Knows nothing about the development tools.

const Sim := preload("sim.gd")

@export var grain_color := Color("e0b050")
@export var offset := Vector2(60, 200)
var show_grid := false
var shape := "square"
var sim := Sim.new()
var step_ms := 0.0
## How many presses reached the game, each way it can listen
var presses := {"input": 0, "unhandled": 0, "keys": 0}


func _ready() -> void:
	sim.start(1)


func _physics_process(_delta: float) -> void:
	advance()
	queue_redraw()


func advance() -> void:
	var from := Time.get_ticks_usec()
	sim.step()
	step_ms = (Time.get_ticks_usec() - from) / 1000.0


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed or event is InputEventScreenTouch and event.pressed:
		presses.input += 1
	elif event is InputEventKey and event.pressed and not event.echo:
		presses.keys += 1


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		presses.unhandled += 1
		sim.queue.append(["move", signi(int(event.position.x / 60.0) - 1 - sim.cursor)])
		sim.queue.append(["drop", null])


func _draw() -> void:
	draw_rect(Rect2(offset, Vector2(Sim.WIDTH, Sim.HEIGHT) * 60), Color("20262e"))
	for at in sim.cells.size():
		var place := Rect2(offset + Vector2(at % Sim.WIDTH, at / Sim.WIDTH) * 60, Vector2(58, 58))
		if sim.cells[at]:
			if shape == "round":
				draw_circle(place.get_center(), 28, grain_color.lightened(0.15 * sim.cells[at]))
			else:
				draw_rect(place, grain_color.lightened(0.15 * sim.cells[at]))
		elif show_grid:
			draw_rect(place, Color("38424f"), false)
	draw_rect(Rect2(offset + Vector2(sim.cursor * 60, -14), Vector2(58, 8)), Color.WHITE)
