extends RefCounted
## The rules of the example puzzle, as a game would have them. They know nothing of a solver or of solutions.
## In a real game this is the game's own rules class; only the test beside it is worth copying.

var stages: Array
var budget: int
var placed := 0
var socket := -1
var cost := 0
var status := "playing"


func _init(level_stages: Array, level_budget: int) -> void:
	stages = level_stages
	budget = level_budget


## Returns "" if the socket was accepted, otherwise the reason. A refused action changes nothing.
func place(to: int) -> String:
	if status != "playing":
		return "game over"
	if to not in stages[placed]:
		return "not legal here"
	if placed > 0 and to != socket:
		cost += 1
	socket = to
	placed += 1
	if cost > budget:
		status = "lost"
	elif placed == stages.size():
		status = "won"
	return ""
