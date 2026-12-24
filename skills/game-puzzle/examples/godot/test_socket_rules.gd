extends "res://test/harness.gd"
## Plays the traces that staged_sockets.py wrote in the game's own rules, and compares the answer and the state after every action.
## Stops a case at its first difference: what follows would only repeat it.

const Rules := preload("res://rules/socket_rules.gd")
const TRACE := "res://test/puzzle/trace.json"


func test_rules_match_the_trace() -> void:
	var trace: Variant = JSON.parse_string(FileAccess.get_file_as_string(TRACE))
	if not check(trace is Dictionary and trace.get("format") == "godotkit-puzzle-trace/1" and trace.get("model") == "staged-sockets/1", "%s is no trace of this model" % TRACE):
		return
	var stages: Array = trace.level.stages.map(whole)
	check(trace.cases.size() > 0, "the trace has no cases")
	for number: int in trace.cases.size():
		play("case %d" % number, Rules.new(stages, int(trace.level.budget)), trace.cases[number].steps)


func play(label: String, rules: Rules, steps: Array) -> void:
	check(steps.size() > 0, "%s has no steps" % label)
	for number: int in steps.size():
		var step: Dictionary = steps[number]
		var at := "%s, action %d (%d)" % [label, number, int(step.place)]
		if not equal(rules.place(int(step.place)), step.refused, "%s, refused" % at):
			return
		var want: Dictionary = step.state
		var expected := {"placed": int(want.placed), "socket": int(want.socket), "cost": int(want.cost), "status": want.status}
		if not equal({"placed": rules.placed, "socket": rules.socket, "cost": rules.cost, "status": rules.status}, expected, at):
			return


## JSON has only one kind of number, and Godot reads it as float.
func whole(stage: Array) -> Array:
	return stage.map(func(value: float) -> int: return int(value))
