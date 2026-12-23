extends RefCounted
## Rules of the fixture: grains fall in a grid, a cursor drops more, and a bottom row with enough of them is cleared. One step() is one tick, and the same
## seed and commands give the same game. DEFECT is only for the tests, which switch it on in their own copy.

signal ticked
signal command_used(name: String, data: Variant)

const DEFECT := false
const WIDTH := 10
const HEIGHT := 14

var fall_every := 6
var spawn_chance := 0.03
var clear_at := 6

var tick := 0
var cells := PackedInt32Array()
var cursor := 4
var spawned := 0
var cleared := 0
var game_seed := 1
var queue: Array[Array] = []
var _rng := RandomNumberGenerator.new()


func start(with_seed: int, grains := 0) -> void:
	game_seed = with_seed
	_rng.seed = with_seed
	cells.resize(WIDTH * HEIGHT)
	cells.fill(0)
	tick = 0
	cursor = 4
	spawned = 0
	cleared = 0
	queue.clear()
	while spawned < grains:
		_spawn(_rng.randi_range(WIDTH, WIDTH * HEIGHT - 1))


func step() -> void:
	tick += 1
	for command in queue:
		_use(command[0], command[1])
		command_used.emit(command[0], command[1])
	queue.clear()
	if _rng.randf() < spawn_chance:
		_spawn(_rng.randi_range(0, WIDTH - 1))
	if tick % fall_every == 0:
		_fall()
	ticked.emit()


func grains() -> int:
	return cells.size() - cells.count(0)


## "" while every grain is accounted for
func lost_grains() -> String:
	return "" if grains() + cleared == spawned else "%d grains, expected %d" % [grains(), spawned - cleared]


func save() -> Dictionary:
	return {"tick": tick, "cells": cells.duplicate(), "cursor": cursor, "spawned": spawned, "cleared": cleared, "seed": game_seed, "rng": _rng.state}


func restore(state: Dictionary) -> void:
	game_seed = state.seed
	_rng.seed = state.seed
	_rng.state = state.rng
	tick = state.tick
	cells = state.cells.duplicate()
	cursor = state.cursor
	spawned = state.spawned
	cleared = state.cleared
	queue.clear()


func _use(command: String, data: Variant) -> void:
	match command:
		"move": cursor = clampi(cursor + int(data), 0, WIDTH - 1)
		"drop": _spawn(cursor)


func _spawn(at: int) -> void:
	if cells[at] and not DEFECT:
		return
	cells[at] = 1 + (spawned % 3)
	spawned += 1


func _fall() -> void:
	for at in range(WIDTH * (HEIGHT - 1) - 1, -1, -1):
		if cells[at] and not cells[at + WIDTH]:
			cells[at + WIDTH] = cells[at]
			cells[at] = 0
	var bottom := WIDTH * (HEIGHT - 1)
	var count := WIDTH - cells.slice(bottom).count(0)
	if count >= clear_at:
		for at in range(bottom, bottom + WIDTH):
			cells[at] = 0
		cleared += count
