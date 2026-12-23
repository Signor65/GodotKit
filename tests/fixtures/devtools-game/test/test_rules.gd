extends "res://test/harness.gd"

const Sim := preload("res://sim.gd")


func test_grains_are_kept() -> void:
	for seed_value: int in [1, 7]:
		var sim := Sim.new()
		sim.start(seed_value, 40)
		run_ticks("seed %d" % seed_value, 500, func(tick: int) -> void:
			if tick % 7 == 0: sim.queue.append(["drop", null])
			sim.step(), sim.lost_grains)
