extends SceneTree
## Smallest useful test base, for a game without a test framework. Copy it to res://test/harness.gd.
## A test file is test/test_<topic>.gd:
##
##   extends "res://test/harness.gd"
##
##   func test_grains_are_conserved() -> void:
##       var sim := GrainSim.new(20, 30, 7)
##       sim.fill_random(0.4)
##       var before := sim.count()
##       run_ticks("seed 7", 500, func(_tick: int) -> void: sim.step(),
##           func() -> String: return "" if sim.count() == before else "grains %d, expected %d" % [sim.count(), before])
##
## Run: verify.ps1 -Project <dir> -Mode Test [-Target test_<topic>[:test_name]]

var _test := ""
var _checks := 0
var _failures := 0


func _initialize() -> void:
	# Autoloads are ready one frame later.
	await process_frame
	var only := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--only="):
			only = arg.trim_prefix("--only=")
	var passed := 0
	var failed := 0
	for method in get_method_list():
		_test = method.name
		if not _test.begins_with("test_") or (only != "" and _test != only):
			continue
		_checks = 0
		_failures = 0
		@warning_ignore("redundant_await")
		await call(_test)
		if _checks == 0:
			fail("made no checks")
		if _failures == 0:
			passed += 1
		else:
			failed += 1
	print("TESTS %d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)


func check(condition: bool, what: String) -> bool:
	_checks += 1
	if not condition:
		fail(what)
	return condition


func equal(actual: Variant, expected: Variant, what: String) -> bool:
	return check(typeof(actual) == typeof(expected) and actual == expected, "%s: expected %s, got %s" % [what, expected, actual])


func near(actual: float, expected: float, tolerance: float, what: String) -> bool:
	return check(absf(actual - expected) <= tolerance, "%s: expected %s +/- %s, got %s" % [what, expected, tolerance, actual])


func fail(what: String) -> void:
	_failures += 1
	print("FAILED %s: %s" % [_test, what])


## Allow one engine error that contains this text, for a test that provokes it on purpose.
func expect_error(text: String) -> void:
	print("EXPECT ERROR: " + text)


## Runs step(tick) and then invariant() for each tick. invariant returns "" or what is wrong.
## Stops at the first bad tick and reports it with the label, which should hold the seed.
func run_ticks(label: String, ticks: int, step: Callable, invariant: Callable) -> bool:
	if ticks < 1:
		return check(false, "%s: run_ticks needs at least 1 tick, got %d" % [label, ticks])
	for tick in range(1, ticks + 1):
		step.call(tick)
		var problem: String = invariant.call()
		if problem != "":
			return check(false, "%s, tick %d: %s" % [label, tick, problem])
	return check(true, "")
