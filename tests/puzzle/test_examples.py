"""Tests of skills/game-puzzle/examples. Started by tests/puzzle.ps1, or by itself:  python -B tests/puzzle/test_examples.py

The numbers of the reference puzzle are written here by hand, not taken from the program. Seeds are printed when a comparison fails.
"""
import contextlib
import io
import itertools
import json
import os
import random
import subprocess
import sys
import tempfile
import unittest

EXAMPLES = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "..", "skills", "game-puzzle", "examples"))
FIXTURES = os.path.join(EXAMPLES, "fixtures")
sys.path.insert(0, EXAMPLES)
sys.dont_write_bytecode = True
import shape_layouts  # noqa: E402  # pyright: ignore[reportMissingImports]
import staged_sockets as sockets  # noqa: E402  # pyright: ignore[reportMissingImports]

METHODS = ("staged", "enumerate")


def level(stages, budget):
    return sockets.check_level({"model": sockets.MODEL, "stages": stages, "budget": budget})


def fixture(name):
    return os.path.join(FIXTURES, name)


def reference(budget: "int | None" = 2):
    return level([[0, 1], [1, 2], [7], [3], [3, 4]], budget)


def short(result):
    """What two methods have to agree on."""
    return {"outcome": result["outcome"], "cost": result["cost"], "count": result["count"], "complete": result["complete"]}


def run(*args):
    """The command line, in this process. Returns the exit code and the answer."""
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        code = sockets.main(list(args))
    return code, json.loads(out.getvalue() or "{}")


class Reference(unittest.TestCase):
    def test_eight_routes_and_their_costs(self):
        for method in (sockets.enumerate_routes, sockets.count_by_stage):
            found = sockets.Search().run(method, reference()["stages"])
            self.assertIsNone(found.stopped)
            self.assertEqual(found.ways, {2: 1, 3: 4, 4: 3})

    def test_claims(self):
        for method in METHODS:
            for claim in sockets.SCOPES:
                result = sockets.solve(reference(), claim, method)
                self.assertEqual((result["outcome"], result["complete"], result["witness"]), ("proved", True, {"route": [1, 1, 7, 3, 3], "cost": 2}), (method, claim))
                self.assertEqual((result["cost"]["value"], result["cost"]["kind"], result["count"]["value"], result["count"]["kind"]), (2, "exact", 1, "exact"))
                self.assertEqual(sockets.check_result(reference(), result), (1, []))

    def test_other_budgets(self):
        for method in METHODS:
            for budget, count in ((1, 0), (2, 1), (3, 5), (4, 8), (None, 8)):
                result = sockets.solve(reference(budget), "unique-within-budget", method)
                self.assertEqual((result["count"]["value"], result["outcome"]), (count, "proved" if count == 1 else "refuted"), (method, budget))
            lost = sockets.solve(reference(1), "solvable", method)
            self.assertEqual((lost["outcome"], lost["witness"], lost["cost"]["value"]), ("refuted", None, 2))
            several = sockets.solve(reference(3), "unique-within-budget", method)
            self.assertEqual(sockets.check_result(reference(3), several), (2, []))

    def test_starting_at_0_is_legal_and_loses(self):
        for rest in itertools.product([1, 2], [7], [3], [3, 4]):
            game = sockets.Game(reference()["stages"], 2)
            self.assertEqual(game.place(0), "")
            self.assertEqual(game.state(), {"placed": 1, "socket": 0, "cost": 0, "status": "playing"})
            answers = [game.place(socket) for socket in rest]
            self.assertEqual(game.status, "lost")
            self.assertEqual(answers, ["", "", "", "game over"])

    def test_analysis_worked_out_by_hand(self):
        metrics = sockets.analyse(reference())["metrics"]
        self.assertEqual((metrics["branching"], metrics["forced_stages"], metrics["routes_by_cost"], metrics["slack"]), ([2, 2, 1, 1, 2], 2, {"2": 1, "3": 4, "4": 3}, 0))
        self.assertEqual(metrics["choices"], {"best": 5, "recoverable": 0, "trap": 2, "over_budget": 1})
        self.assertEqual(sockets.analyse(reference(3))["metrics"]["choices"], {"best": 11, "recoverable": 3, "trap": 0, "over_budget": 1})
        self.assertIsNone(sockets.analyse(reference(1))["metrics"]["choices"])
        self.assertEqual(sockets.analyse(reference(1))["metrics"]["slack"], -1)
        self.assertIsNone(sockets.analyse(reference(), max_steps=3)["metrics"])


class Methods(unittest.TestCase):
    def test_same_answers_on_seeded_levels(self):
        for seed in range(400):
            rng = random.Random(seed)
            stages = [[socket for socket in range(4) if rng.random() < 0.55] for _ in range(1 + int(rng.random() * 5))]
            puzzle = level(stages, None if seed % 7 == 0 else int(rng.random() * 5))
            searches = [sockets.Search().run(method, puzzle["stages"]) for method in (sockets.enumerate_routes, sockets.count_by_stage)]
            self.assertEqual(searches[0].ways, searches[1].ways, f"seed {seed}: {puzzle}")
            for claim in sockets.SCOPES:
                results = [sockets.solve(puzzle, claim, method) for method in METHODS]
                self.assertEqual(short(results[0]), short(results[1]), f"seed {seed}, {claim}: {puzzle}")
                for result in results:
                    self.assertEqual(sockets.check_result(puzzle, result)[1], [], f"seed {seed}, {claim}: {puzzle}")

    def test_routes_that_meet_are_all_counted(self):
        stages = [[0, 1, 2], [5], [0, 1, 2], [5], [0, 1, 2]]  # everything meets in 5, twice
        found = sockets.Search().run(sockets.count_by_stage, stages)
        self.assertEqual(found.ways, {4: 27})
        self.assertEqual(len({tuple(route) for route in found.routes[4]}), 2)
        one_end = level([[0, 1], [5]], 1)  # both routes end in the same state, so the second one is only found through its own predecessor
        for claim in ("unique-optimum", "unique-within-budget"):
            result = sockets.solve(one_end, claim)
            self.assertEqual((result["outcome"], {tuple(result[name]["route"]) for name in ("witness", "counterexample")}), ("refuted", {(0, 5), (1, 5)}))
        many = sockets.solve(level([list(range(9)), [20]] * 40, None), "minimum-cost")
        self.assertEqual((many["count"]["value"], many["count"]["kind"]), (9 ** 40, "exact"))  # far beyond any enumeration

    def test_tied_optima(self):
        for method in METHODS:
            result = sockets.solve(level([[1, 2], [1, 2]], 0), "unique-optimum", method)
            self.assertEqual((result["outcome"], result["count"]["value"], result["cost"]["value"]), ("refuted", 2, 0))
            self.assertEqual({tuple(result[name]["route"]) for name in ("witness", "counterexample")}, {(1, 1), (2, 2)})

    def test_zero_is_a_cost_and_a_budget(self):
        for method in METHODS:
            result = sockets.solve(level([[3], [3, 4], [3]], 0), "unique-within-budget", method)
            self.assertEqual((result["outcome"], result["cost"]["value"], result["witness"]), ("proved", 0, {"route": [3, 3, 3], "cost": 0}))
            self.assertEqual(sockets.solve(level([[9]], 0), "minimum-cost", method)["cost"]["value"], 0)

    def test_empty_stage(self):
        for method in METHODS:
            for stages in ([[]], [[], [1]], [[0, 1], [], [1]], [[1], []]):
                for claim in sockets.SCOPES:
                    result = sockets.solve(level(stages, 9), claim, method)
                    self.assertEqual((result["outcome"], result["complete"], result["cost"], result["count"]["value"], result["witness"]), ("refuted", True, None, 0, None), (method, stages, claim))
        self.assertEqual(sockets.analyse(level([[1], []], 9))["metrics"]["routes_by_cost"], {})


class Stopping(unittest.TestCase):
    def test_step_limit_never_claims_too_much(self):
        for budget in (1, 2, 3):
            for method in METHODS:
                full = {claim: sockets.solve(reference(budget), claim, method) for claim in sockets.SCOPES}
                for claim, whole in full.items():
                    needed = whole["search"]["steps"]
                    for steps in range(needed + 2):
                        result = sockets.solve(reference(budget), claim, method, max_steps=steps)
                        self.assertEqual(result["complete"], steps >= needed)
                        self.assertIn(result["outcome"], ("unknown", whole["outcome"]), (budget, method, claim, steps))
                        if steps < needed:
                            self.assertEqual(result["search"], {"steps": steps, "stopped": "step limit"})
                            if result["count"]:
                                self.assertEqual(result["count"]["kind"], "at_least")
                                self.assertLessEqual(result["count"]["value"], whole["count"]["value"])
                            if result["cost"]:
                                self.assertEqual(result["cost"]["kind"], "at_most")
                                self.assertGreaterEqual(result["cost"]["value"], whole["cost"]["value"])

    def test_limit_after_one_witness(self):
        for limit in ({"max_steps": 5}, {"max_routes": 1}):
            result = sockets.solve(reference(), "unique-within-budget", "enumerate", **limit)
            self.assertEqual((result["outcome"], result["complete"], result["count"]["value"], result["count"]["kind"], result["witness"]["route"]), ("unknown", False, 1, "at_least", [1, 1, 7, 3, 3]))
            self.assertEqual(sockets.solve(reference(), "unique-optimum", "enumerate", **limit)["outcome"], "unknown")
            found = sockets.solve(reference(), "solvable", "enumerate", **limit)
            self.assertEqual((found["outcome"], found["complete"]), ("proved", False))
        two = sockets.solve(reference(3), "unique-within-budget", "enumerate", max_routes=2)
        self.assertEqual((two["outcome"], two["complete"], two["count"]["kind"]), ("refuted", False, "at_least"))

    def test_interrupted_and_out_of_time(self):
        for method in METHODS:
            for error, name in ((KeyboardInterrupt, "interrupted"), (MemoryError, "out of memory")):
                calls = []

                def stop():
                    calls.append(1)
                    if len(calls) > 3:
                        raise error
                result = sockets.solve(reference(1), "solvable", method, stop=stop)
                self.assertEqual((result["outcome"], result["complete"], result["search"]["stopped"]), ("unknown", False, name))
            self.assertEqual(sockets.solve(reference(1), "solvable", method, stop=lambda: True)["outcome"], "unknown")
            late = sockets.solve(reference(1), "solvable", method, seconds=-1)
            self.assertEqual((late["outcome"], late["search"]["stopped"]), ("unknown", "time limit"))


class Input(unittest.TestCase):
    def test_refused(self):
        good = {"model": sockets.MODEL, "stages": [[1], [2]], "budget": 1}
        for change in ({"budget": -1}, {"budget": True}, {"budget": 1.0}, {"budget": "1"}, {"stages": []}, {"stages": None}, {"stages": [1]}, {"stages": [[1, 1]]},
                       {"stages": [[True]]}, {"stages": [["1"]]}, {"stages": [[-1]]}, {"extra": 1}, {"model": 3}):
            with self.assertRaises(sockets.InvalidInput, msg=str(change)):
                sockets.check_level({**good, **change})
        for text in ("", "{", "[]", "NaN", '{"model": "staged-sockets/1", "model": "x"}', "[" * 100_000, "1" * 5000):
            with self.assertRaises(sockets.InvalidInput, msg=text[:20]):
                sockets.check_level(sockets.parse(text))
        with self.assertRaises(sockets.UnsupportedModel):
            sockets.check_level({**good, "model": "staged-sockets/2"})

    def test_exit_codes_of_the_command(self):
        with tempfile.TemporaryDirectory() as folder:
            def write(name, text, encoding="utf-8"):
                path = os.path.join(folder, name)
                with open(path, "w", encoding=encoding) as file:
                    file.write(text)
                return path
            good = '{"model": "staged-sockets/1", "stages": [[1], [2]], "budget": 1}'
            for path, args, code, outcome in (
                    (fixture("reference.json"), ["--claim", "unique-optimum"], 0, "proved"), (fixture("tied.json"), ["--claim", "unique-optimum"], 1, "refuted"),
                    (fixture("blocked.json"), [], 1, "refuted"), (fixture("reference.json"), ["--max-steps", "1"], 3, "unknown"),
                    (fixture("invalid.json"), [], 2, "invalid"), (os.path.join(folder, "none.json"), [], 2, "invalid"), (write("cut.json", good[:30]), [], 2, "invalid"),
                    (write("other.json", good.replace("/1", "/2")), [], 3, "unsupported"), (write("bom.json", good, "utf-8-sig"), [], 0, "proved"), (write("utf16.json", good, "utf-16"), [], 2, "invalid"),
                    (fixture("reference.json"), ["--max-steps", "0"], 2, "invalid"), (fixture("reference.json"), ["--seconds", "nan"], 2, "invalid"), (fixture("reference.json"), ["--max-routes", "1"], 2, "invalid")):
                got, answer = run("solve", path, *args)
                self.assertEqual((got, answer["outcome"]), (code, outcome), (path, args))
                if outcome in ("invalid", "unsupported"):
                    self.assertNotIn("claim", answer)
            # Python ends a crash with 1, which would read as "refuted"
            crash = subprocess.run([sys.executable, "-B", os.path.join(EXAMPLES, "staged_sockets.py"), "solve", fixture("reference.json"), "--out", os.path.join(folder, "no", "x.json")],
                                   capture_output=True, text=True, timeout=30)
            self.assertEqual(crash.returncode, 2, crash.stderr)

    def test_digest_ignores_order_only(self):
        same = level([[1, 0], [2, 1], [7], [3], [4, 3]], 2)
        self.assertEqual(sockets.digest(same), sockets.digest(reference()))
        self.assertNotEqual(sockets.digest(reference(3)), sockets.digest(reference()))


class Replay(unittest.TestCase):
    def test_corrupted_results_are_rejected(self):
        good = sockets.solve(reference(), "unique-optimum")
        for change, problem in (
                ({"witness": {"route": [0, 1, 7, 3, 3], "cost": 2}}, "costs 3"), ({"witness": {"route": [1, 1, 7, 3, 9], "cost": 2}}, "not legal here"),
                ({"witness": {"route": [1, 1, 7, 3], "cost": 2}}, "after 4 of 5"), ({"witness": {"route": [1, 1, 7, 3, 3, 3], "cost": 2}}, "game over"),
                ({"witness": {"route": [0, 1, 7, 3, 3], "cost": 3}}, "isn't the lowest"), ({"witness": None}, "without a witness"), ({"input": "sha256:0"}, "another level"),
                ({"counterexample": good["witness"]}, "with a counterexample"), ({"outcome": "refuted", "counterexample": good["witness"]}, "witness again"), ({"outcome": "refuted"}, "without two routes")):
            _, wrong = sockets.check_result(reference(), {**good, **change})
            self.assertTrue(any(problem in text for text in wrong), (change, wrong))
        over = {**sockets.solve(reference(), "solvable"), "witness": {"route": [0, 1, 7, 3, 3], "cost": 3}}
        self.assertTrue(sockets.check_result(reference(), over)[1])
        for broken in (None, [], {}, {**good, "claim": ["x"]}, {**good, "witness": 3}, {**good, "witness": {"route": [True], "cost": 0}}):
            with self.assertRaises(sockets.InvalidInput, msg=str(broken)):
                sockets.check_result(reference(), broken)

    def test_command(self):
        with tempfile.TemporaryDirectory() as folder:
            path = os.path.join(folder, "result.json")

            def replay(puzzle, change):
                run("solve", fixture(puzzle), "--claim", "unique-optimum", "--out", path)
                with open(path, encoding="utf-8") as file:
                    result = file.read()
                with open(path, "w", encoding="utf-8") as file:
                    file.write(change(result))
                code, answer = run("replay", fixture(puzzle), path)
                return code, answer["outcome"]
            self.assertEqual(replay("reference.json", lambda text: text), (0, "accepted"))
            self.assertEqual(replay("reference.json", lambda text: text.replace("[1, 1, 7, 3, 3]", "[1, 2, 7, 3, 3]")), (1, "rejected"))
            self.assertEqual(replay("blocked.json", lambda text: text), (3, "nothing to replay"))


class Generation(unittest.TestCase):
    def test_batch_meets_its_request_and_repeats(self):
        batch = sockets.generate(7, 5, 500, 3, min_cost=2)
        self.assertEqual((batch["outcome"], batch["accepted"]), ("complete", 5))
        self.assertEqual(batch, sockets.generate(7, 5, 500, 3, min_cost=2))
        self.assertNotEqual(batch["levels"], sockets.generate(8, 5, 500, 3, min_cost=2)["levels"])
        self.assertEqual(sum(batch["rejected"].values()) + batch["accepted"], batch["tried"])
        self.assertEqual(len({sockets.same_level_key(one["level"]) for one in batch["levels"]}), 5)
        for one in batch["levels"]:
            costs = sorted(sum(a != b for a, b in zip(route, route[1:])) for route in itertools.product(*one["level"]["stages"]))
            self.assertTrue(2 <= costs[0] <= 3 and costs.count(costs[0]) == 1, one)
            self.assertEqual(sockets.check_result(sockets.check_level(one["level"]), one["result"]), (1, []))

    def test_impossible_request_ends_partial(self):
        batch = sockets.generate(7, 1, 500, 4, min_cost=5)  # five stages have four changes at most
        self.assertEqual((batch["outcome"], batch["accepted"], batch["tried"], batch["levels"]), ("partial", 0, 500, []))
        self.assertIn("doesn't show", batch["why"])
        some = sockets.generate(1, 50, 40, 1, stages=2, sockets=2, width=(1, 2))
        self.assertEqual((some["outcome"], some["tried"]), ("partial", 40))
        self.assertTrue(0 < some["accepted"] < 50 and some["rejected"]["same as an earlier candidate"] > 0)

    def test_undecided_is_not_accepted_and_bad_requests_are_refused(self):
        batch = sockets.generate(7, 1, 20, 3, max_steps=2)
        self.assertEqual((batch["accepted"], batch["rejected"]["undecided"]), (0, 20 - batch["rejected"]["same as an earlier candidate"]))
        for change in ({"seed": -7}, {"count": 0}, {"attempts": 0}, {"budget": -1}, {"width": (0, 2)}, {"width": (3, 2)}, {"width": (1, 6)}):
            with self.assertRaises(sockets.InvalidInput, msg=str(change)):
                sockets.generate(**{"seed": 7, "count": 1, "attempts": 1, "budget": 1, **change})

    def test_ctrl_c_ends_the_batch(self):
        real = sockets.Search.step

        def step(search):
            raise KeyboardInterrupt
        sockets.Search.step = step
        try:
            batch = sockets.generate(7, 1, 500, 3)
        finally:
            sockets.Search.step = real
        self.assertEqual((batch["outcome"], batch["tried"]), ("partial", 1))
        self.assertIn("interrupted", batch["why"])

    def test_same_level_key_means_renamed(self):
        subsets = [list(some) for size in (1, 2) for some in itertools.combinations(range(3), size)]
        puzzles = [level(list(stages), 1) for stages in itertools.product(subsets, repeat=3)]
        for number, one in enumerate(puzzles):
            renamed = {json.dumps([sorted(names[socket] for socket in stage) for stage in one["stages"]]) for names in itertools.permutations(range(3))}
            for other in puzzles[number:]:
                self.assertEqual(sockets.same_level_key(one) == sockets.same_level_key(other), json.dumps(other["stages"]) in renamed, (one, other))


class Shapes(unittest.TestCase):
    def test_orders_layouts_and_shapes(self):
        for name, counts in {"2x3, dominoes": (18, 3, 2), "2x3, corners": (4, 2, 1), "1x4, dominoes": (2, 1, 1), "1x3, dominoes": (0, 0, 0)}.items():
            result = shape_layouts.answer(name, 100_000)
            self.assertEqual((result["complete"], tuple(result["counts"].values())), (True, counts), name)
        self.assertEqual(shape_layouts.answer("1x4, dominoes", 100_000)["outcome"], "unique layout")
        self.assertEqual(shape_layouts.answer("1x3, dominoes", 100_000)["outcome"], "impossible")

    def test_stopped_is_unknown(self):
        for name in shape_layouts.BOARDS:
            result = shape_layouts.answer(name, 1)
            self.assertEqual((result["outcome"], result["complete"], result["counts"]), ("unknown", False, None))


class Golden(unittest.TestCase):
    """The whole answers, so that the format doesn't change by accident. Nothing in them depends on time or machine."""

    def test_answers(self):
        with open(fixture("golden.json"), encoding="utf-8") as file:
            cases = json.load(file)["cases"]
        self.assertGreater(len(cases), 5)
        for case in cases:
            args = [fixture(arg) if arg.endswith(".json") else arg for arg in case["args"]]
            self.assertEqual(run(*args), (case["exit"], case["answer"]), case["args"])

    def test_trace_for_godot_is_current(self):
        with open(fixture("trace.json"), encoding="utf-8") as file:
            kept = json.load(file)
        routes = [part for case in kept["cases"] for part in ("--route", ",".join(map(str, case["route"])))]
        self.assertEqual(run("trace", fixture("reference.json"), *routes), (0, kept))


if __name__ == "__main__":
    unittest.main()
