"""Answers exact questions about one small puzzle, offline, with Python's standard library only (3.9 or newer).

The puzzle: a row of stages, each with a set of legal sockets. Choose one per stage. The first placement is free, changing
the socket costs one, staying costs nothing. More than the budget loses. Two routes differ if their ordered sockets differ.
Copy this file into a game (test/puzzle/) and replace the model; the claims, the bounds and the result stay the same.

  python staged_sockets.py solve level.json --claim unique-optimum [--method staged|enumerate] [--max-steps N]
  python staged_sockets.py replay level.json result.json
  python staged_sockets.py analyse level.json
  python staged_sockets.py generate --seed 7 --count 5 --attempts 500 --budget 3 --min-cost 2
  python staged_sockets.py trace level.json --route 1,1,7,3,3 --route 0,1,7,3,3

Prints one JSON object; --out <file> writes it as UTF-8 instead. Exit codes:
0 proved, accepted or complete; 1 refuted, rejected or a partial batch; 2 invalid input, wrong arguments or an error in this program;
3 unknown, unsupported or nothing to replay.
"""
import argparse
import hashlib
import itertools
import json
import random
import sys
import time
import traceback

MODEL = "staged-sockets/1"
RESULT = "godotkit-puzzle-result/1"
SCOPES = {
    "solvable": "some legal complete route costs no more than the budget",
    "minimum-cost": "the lowest cost of any legal complete route; the budget is ignored",
    "unique-optimum": "exactly one legal complete route has the lowest cost; the budget is ignored",
    "unique-within-budget": "exactly one legal complete route costs no more than the budget",
}
MAX_STEPS = 1_000_000


class InvalidInput(ValueError):
    """The input breaks the format. Says nothing about any level."""


class UnsupportedModel(ValueError):
    """A well-formed level of rules that this program doesn't know."""


class Stopped(Exception):
    """The search ended before it was complete."""


# --- Input ---------------------------------------------------------------------------------------------------------------

def parse(text):
    def once(pairs):
        keys = [key for key, _ in pairs]
        if len(set(keys)) < len(keys):
            raise InvalidInput(f"a key is there twice: {keys}")
        return dict(pairs)
    try:
        return json.loads(text, object_pairs_hook=once)
    except InvalidInput:
        raise
    except (ValueError, RecursionError) as error:
        raise InvalidInput(f"not JSON: {error}") from None


def whole(value):
    return type(value) is int and value >= 0  # True is an int in Python, and 1.0 isn't one


def check_level(data):
    """Returns the level in its one normal form, or raises. A stage is a set: its order means nothing."""
    if not isinstance(data, dict) or not isinstance(data.get("model"), str):
        raise InvalidInput('a level is an object with "model", "stages" and "budget"')
    if data["model"] != MODEL:
        raise UnsupportedModel(f"model {data['model']!r}; this program knows {MODEL!r}")
    if set(data) != {"model", "stages", "budget"}:
        raise InvalidInput(f"expected the keys model, stages and budget, got {sorted(data)}")
    stages, budget = data["stages"], data["budget"]
    if budget is not None and not whole(budget):
        raise InvalidInput(f"budget must be a whole number from 0, or null for no limit, got {budget!r}")
    if not isinstance(stages, list) or not stages:
        raise InvalidInput("stages must be a list with at least one stage")
    for number, stage in enumerate(stages):
        if not isinstance(stage, list) or not all(whole(socket) for socket in stage):
            raise InvalidInput(f"stage {number} must be a list of whole numbers from 0")
        if len(set(stage)) < len(stage):
            raise InvalidInput(f"stage {number} names a socket twice, which would count its routes twice")
    return {"model": MODEL, "stages": [sorted(stage) for stage in stages], "budget": budget}


def digest(level):
    return "sha256:" + hashlib.sha256(json.dumps(level, sort_keys=True, separators=(",", ":")).encode()).hexdigest()


# --- Rules: what the game does. No search in here, and the searches below don't use it, so replay is a check of its own --------

class Game:
    def __init__(self, stages, budget):
        self.stages, self.budget = stages, budget
        self.placed, self.socket, self.cost, self.status = 0, -1, 0, "playing"

    def place(self, socket):
        """Returns "" if the socket was accepted, otherwise the reason. A rejected action changes nothing."""
        if self.status != "playing":
            return "game over"
        if socket not in self.stages[self.placed]:
            return "not legal here"
        if self.placed > 0 and socket != self.socket:
            self.cost += 1
        self.socket = socket
        self.placed += 1
        if self.budget is not None and self.cost > self.budget:
            self.status = "lost"
        elif self.placed == len(self.stages):
            self.status = "won"
        return ""

    def state(self):
        return {"placed": self.placed, "socket": self.socket, "cost": self.cost, "status": self.status}


def replay_route(stages, budget, route):
    """Plays a complete route. Returns its cost and "", or None and what is wrong."""
    game = Game(stages, budget)
    for number, socket in enumerate(route):
        refused = game.place(socket)
        if refused:
            return None, f"action {number} ({socket}): {refused}"
    if game.status != "won":
        return None, f"ends as {game.status!r} after {len(route)} of {len(stages)} stages, cost {game.cost}"
    return game.cost, ""


# --- Two searches that share no logic ----------------------------------------------------------------------------------------

class Search:
    """What a search has found so far, and its limits. It stays usable when the search is stopped."""

    def __init__(self, max_steps=MAX_STEPS, seconds=None, stop=None):
        self.max_steps, self.stop = max_steps, stop
        self.deadline = None if seconds is None else time.monotonic() + seconds
        self.steps = 0
        self.ways = {}  # cost: number of legal complete routes
        self.routes = {}  # cost: the first two of them
        self.stopped = None

    def step(self):
        if self.steps >= self.max_steps:
            raise Stopped("step limit")
        if self.stop and self.stop():
            raise Stopped("interrupted")
        if self.deadline is not None and time.monotonic() > self.deadline:
            raise Stopped("time limit")
        self.steps += 1

    def add(self, cost, ways, routes):
        # Example first: an interruption between the lines may count too little, never too much
        kept = self.routes.setdefault(cost, [])
        kept.extend(list(route) for route in itertools.islice(routes, 2 - len(kept)))
        self.ways[cost] = self.ways.get(cost, 0) + ways

    def run(self, method, *args):
        try:
            method(self, *args)
        except Stopped as reason:
            self.stopped = str(reason)
        except KeyboardInterrupt:
            self.stopped = "interrupted"
        except MemoryError:
            self.stopped = "out of memory"
        return self


def enumerate_routes(search, stages, max_routes=None, most=None):
    """Every combination, without shortcuts. max_routes stops it once that many routes cost no more than `most`."""
    found = 0
    for route in itertools.product(*stages):
        search.step()
        cost = sum(a != b for a, b in zip(route, route[1:]))
        search.add(cost, 1, [route])
        found += most is None or cost <= most
        if max_routes is not None and found >= max_routes:
            raise Stopped("route limit")


def count_by_stage(search, stages):
    """One stage at a time. A state is (socket, cost). Routes that meet in a state are added up, and every predecessor is kept:
    with only one, the cost would still be right, but the number of routes and the second route would be lost."""
    layers = []
    for number, sockets in enumerate(stages):
        layer = {}
        for before, (ways, _) in (layers[-1].items() if number else [(None, (1, []))]):
            for socket in sockets:
                search.step()
                state = (socket, before[1] + (socket != before[0]) if before else 0)
                entry = layer.setdefault(state, [0, []])
                entry[0] += ways
                entry[1].append(before)
        layers.append(layer)
    for state, (ways, _) in sorted(layers[-1].items()):
        search.add(state[1], ways, walk_back(layers, state))


def walk_back(layers, last):
    open_ends: list = [(len(layers) - 1, last, (last[0],))]
    while open_ends:
        number, state, route = open_ends.pop()
        if number == 0:
            yield route
            continue
        for before in layers[number][state][1]:
            open_ends.append((number - 1, before, (before[0],) + route))


# --- Claims --------------------------------------------------------------------------------------------------------------------

def judge(search, claim, budget):
    """Turns what was found into proved, refuted or unknown. A stopped search can show that something exists, never that nothing else does."""
    complete = search.stopped is None
    cheapest = min(search.ways, default=None)
    if claim in ("solvable", "unique-within-budget"):
        costs, of = [cost for cost in sorted(search.ways) if budget is None or cost <= budget], "routes within the budget"
    else:
        costs, of = [] if cheapest is None else [cheapest], "routes of the lowest cost"
    count = sum(search.ways[cost] for cost in costs)
    examples = [{"route": route, "cost": cost} for cost in costs for route in search.routes[cost]][:2]
    if claim == "solvable" and count:
        outcome = "proved"
    elif claim == "unique-within-budget" and count > 1:
        outcome = "refuted"
    elif not complete:
        outcome = "unknown"
    elif claim in ("solvable", "minimum-cost"):
        outcome = "proved" if count else "refuted"
    else:
        outcome = "proved" if count == 1 else "refuted"
    # Until the search is complete, a cheaper route may still turn up, so the number of cheapest ones isn't even a lower bound
    counted = complete or of == "routes within the budget"
    return {
        "outcome": outcome,
        "cost": None if cheapest is None else {"of": "cheapest legal route", "value": cheapest, "kind": "exact" if complete else "at_most"},
        "count": {"of": of, "value": count, "kind": "exact" if complete else "at_least"} if counted else None,
        "witness": examples[0] if examples else None,
        "counterexample": examples[1] if claim.startswith("unique") and len(examples) > 1 else None,
    }


def solve(level, claim, method="staged", max_steps=MAX_STEPS, max_routes=None, seconds=None, stop=None):
    if claim not in SCOPES:
        raise InvalidInput(f"no claim {claim!r}; there are {', '.join(SCOPES)}")
    if max_routes is not None and method != "enumerate":
        raise InvalidInput("a route limit needs the method enumerate: staged counts all routes at once")
    stages, budget = level["stages"], level["budget"]
    search = Search(max_steps, seconds, stop)
    if method == "enumerate":
        search.run(enumerate_routes, stages, max_routes, budget if claim in ("solvable", "unique-within-budget") else None)
        why = "every combination of one legal socket per stage was looked at"
    else:
        search.run(count_by_stage, stages)
        why = "every legal socket was tried from every reachable (socket, cost), stage by stage, and all ways into a state were added up"
    found = judge(search, claim, budget)
    return {
        "format": RESULT, "model": MODEL, "input": digest(level), "method": method,
        "claim": claim, "scope": SCOPES[claim],
        "bounds": {"budget": budget, "max_steps": max_steps, "max_routes": max_routes, "seconds": seconds},
        "seed": None, "complete": search.stopped is None, "why": why if search.stopped is None else f"stopped: {search.stopped}",
        **found, "search": {"steps": search.steps, "stopped": search.stopped},
    }


def check_result(level, result):
    """Replays the routes in a result. Returns how many there were and what is wrong. It confirms the examples, not that nothing else exists."""
    if not isinstance(result, dict) or result.get("format") != RESULT:
        raise InvalidInput(f"not a result in the format {RESULT}")
    if result.get("claim") not in tuple(SCOPES):
        raise InvalidInput(f"no claim {result.get('claim')!r}")
    if result.get("input") != digest(level) or result.get("model") != MODEL:
        return 0, ["the result belongs to another level or model"]
    claim, outcome, lowest, wrong, routes = result["claim"], result.get("outcome"), result.get("cost"), [], []
    limit = level["budget"] if claim in ("solvable", "unique-within-budget") else None
    for name in ("witness", "counterexample"):
        example = result.get(name)
        if example is None:
            continue
        if not isinstance(example, dict) or not isinstance(example.get("route"), list) or not all(whole(s) for s in example["route"]) or not whole(example.get("cost")):
            raise InvalidInput(f"{name} must hold a route of whole numbers and its cost")
        cost, problem = replay_route(level["stages"], limit, example["route"])
        if problem:
            wrong.append(f"{name}: {problem}")
        elif cost != example["cost"]:
            wrong.append(f"{name}: costs {cost}, the result says {example['cost']}")
        elif claim in ("minimum-cost", "unique-optimum") and (not isinstance(lowest, dict) or lowest.get("value") != cost):
            wrong.append(f"{name}: costs {cost}, which isn't the lowest cost in the result")
        routes.append(example)
    if outcome == "proved" and result.get("witness") is None:
        wrong.append("proved, but without a witness")
    if outcome == "proved" and result.get("counterexample") is not None:
        wrong.append("proved, but with a counterexample")
    count = result.get("count")
    if outcome == "refuted" and claim.startswith("unique") and isinstance(count, dict) and count.get("value") != 0 and len(routes) < 2:
        wrong.append("not unique, but without two routes to show it")
    if len(routes) == 2 and routes[0]["route"] == routes[1]["route"]:
        wrong.append("the counterexample is the witness again")
    return len(routes), wrong


# --- Analysis --------------------------------------------------------------------------------------------------------------------

METRICS = {
    "branching": "legal sockets at each stage",
    "forced_stages": "stages with exactly one legal socket",
    "routes_by_cost": "legal complete routes for each cost, budget ignored",
    "slack": "budget minus the lowest cost; negative means that the level can't be won",
    "choices": "each legal socket in each state from which the level can still be won, counted once per (stage, socket, cost), not per route: "
               "best = keeps the lowest total still possible; recoverable = raises it, but can still win; trap = the level goes on but can't be won any more; "
               "over_budget = loses at once",
}


def analyse(level, max_steps=MAX_STEPS):
    stages, budget = level["stages"], level["budget"]
    search = Search(max_steps).run(count_by_stage, stages)
    report = {"format": "godotkit-puzzle-analysis/1", "model": MODEL, "input": digest(level), "complete": search.stopped is None, "definitions": METRICS,
              "note": "properties of the rules, not measured difficulty: only players show that"}
    if search.stopped:
        return {**report, "stopped": search.stopped, "metrics": None}
    lowest = min(search.ways, default=None)
    metrics = {
        "branching": [len(stage) for stage in stages], "forced_stages": sum(len(stage) == 1 for stage in stages),
        "routes_by_cost": {str(cost): search.ways[cost] for cost in sorted(search.ways)},
        "slack": None if budget is None or lowest is None else budget - lowest, "choices": None,
    }
    if lowest is not None and (budget is None or lowest <= budget):
        # rest[n][socket]: the lowest cost of all stages after n, standing on that socket
        rest = [{socket: 0 for socket in stages[-1]}]
        for number in range(len(stages) - 2, -1, -1):
            rest.insert(0, {socket: min((after != socket) + cost for after, cost in rest[0].items()) for socket in stages[number]})
        kinds = dict.fromkeys(("best", "recoverable", "trap", "over_budget"), 0)
        states = {(None, 0)}
        for number, sockets in enumerate(stages):
            following = set()
            for before, cost in states:
                totals = {socket: cost + (before is not None and socket != before) + rest[number][socket] for socket in sockets}
                for socket, total in totals.items():
                    spent = total - rest[number][socket]
                    if budget is not None and spent > budget:
                        kinds["over_budget"] += 1
                    elif budget is not None and total > budget:
                        kinds["trap"] += 1
                    else:
                        kinds["best" if total == min(totals.values()) else "recoverable"] += 1
                        following.add((socket, spent))
            states = following
        metrics["choices"] = kinds
    return {**report, "stopped": None, "metrics": metrics}


# --- Generation ------------------------------------------------------------------------------------------------------------------

def same_level_key(level):
    """Equal for exactly those levels that differ only in the names of their sockets. The rules only ask whether two sockets are
    the same, so any renaming keeps every route and cost. A socket is known by the stages it is legal in; sorting those drops the names."""
    legal_in = {}
    for number, stage in enumerate(level["stages"]):
        for socket in stage:
            legal_in.setdefault(socket, []).append(number)
    return len(level["stages"]), level["budget"], tuple(sorted(map(tuple, legal_in.values())))


def random_level(rng, stages, sockets, width, budget):
    """Only rng.random() is used: Python keeps its sequence the same between versions, which it doesn't promise for choice or sample."""
    made = []
    for _ in range(stages):
        left = list(range(sockets))
        size = width[0] + int(rng.random() * (width[1] - width[0] + 1))
        made.append(sorted(left.pop(int(rng.random() * len(left))) for _ in range(size)))
    return {"model": MODEL, "stages": made, "budget": budget}


def generate(seed, count, attempts, budget, min_cost=0, stages=5, sockets=5, width=(1, 3), max_steps=MAX_STEPS):
    """Levels that can be won within the budget, have exactly one cheapest route, and whose lowest cost is at least min_cost."""
    for name, value, least in (("seed", seed, 0), ("count", count, 1), ("attempts", attempts, 1), ("budget", budget, 0), ("min-cost", min_cost, 0), ("stages", stages, 1), ("sockets", sockets, 1)):
        if not whole(value) or value < least:
            raise InvalidInput(f"{name} must be a whole number from {least}, got {value!r}")
    if not 1 <= width[0] <= width[1] <= sockets:
        raise InvalidInput(f"width must be low-high between 1 and {sockets}")
    rng, levels, seen, tried = random.Random(seed), [], set(), 0
    rejected = dict.fromkeys(("same as an earlier candidate", "undecided", "not solvable within the budget", "several cheapest routes", "too cheap"), 0)
    interrupted = False
    while len(levels) < count and tried < attempts and not interrupted:
        tried += 1
        level = random_level(rng, stages, sockets, width, budget)
        key = same_level_key(level)
        if key in seen:
            rejected["same as an earlier candidate"] += 1
            continue
        seen.add(key)
        winnable, result = (solve(level, claim, max_steps=max_steps) for claim in ("solvable", "unique-optimum"))
        interrupted = "interrupted" in (winnable["search"]["stopped"], result["search"]["stopped"])
        if "unknown" in (winnable["outcome"], result["outcome"]):
            rejected["undecided"] += 1
        elif winnable["outcome"] != "proved":
            rejected["not solvable within the budget"] += 1
        elif result["outcome"] != "proved":
            rejected["several cheapest routes"] += 1
        elif result["cost"]["value"] < min_cost:
            rejected["too cheap"] += 1
        else:
            levels.append({"attempt": tried, "level": level, "result": {**result, "seed": seed}})
    full = len(levels) == count
    return {
        "format": "godotkit-puzzle-batch/1", "model": MODEL, "seed": seed,
        "request": {"count": count, "attempts": attempts, "budget": budget, "min_cost": min_cost, "stages": stages, "sockets": sockets, "width": list(width), "max_steps": max_steps,
                    "accept": "solvable within the budget, unique optimum, lowest cost at least min_cost", "same": "equal up to the names of the sockets"},
        "outcome": "complete" if full else "partial",
        "why": "every requested level was found" if full else f"{'interrupted: ' if interrupted else ''}only {len(levels)} of {count} after {tried} attempts; that doesn't show that no others exist",
        "tried": tried, "accepted": len(levels), "rejected": rejected, "levels": levels,
    }


# --- Trace for the game's own test --------------------------------------------------------------------------------------------------

def trace(level, routes):
    """Each action with the answer and the state after it, also for refused ones, for a test that plays them in the real game."""
    cases = []
    for route in routes:
        game, steps = Game(level["stages"], level["budget"]), []
        for socket in route:
            refused = game.place(socket)
            steps.append({"place": socket, "refused": refused, "state": game.state()})
        cases.append({"route": route, "steps": steps})
    return {"format": "godotkit-puzzle-trace/1", "model": MODEL, "input": digest(level), "level": level, "cases": cases}


# --- Command line ----------------------------------------------------------------------------------------------------------------

def read(path):
    try:
        with open(path, encoding="utf-8-sig") as file:  # PowerShell 5.1 writes a BOM
            return parse(file.read())
    except UnicodeDecodeError:
        raise InvalidInput(f"{path} isn't UTF-8") from None
    except OSError as error:
        raise InvalidInput(f"can't read {path}: {error.strerror}") from None


def route_of(text):
    return [int(part) for part in text.split(",")]


def width_of(text):
    low, high = text.split("-")
    return int(low), int(high)


def as_text(answer):
    """JSON with one line for each key, and for each level or case."""
    def lines(value):
        if isinstance(value, list) and value and isinstance(value[0], dict):
            return "[\n  " + ",\n  ".join(map(json.dumps, value)) + "\n ]"
        return json.dumps(value)
    return "{\n " + ",\n ".join(f"{json.dumps(key)}: {lines(value)}" for key, value in answer.items()) + "\n}\n"


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ("solve", "replay", "analyse", "trace", "generate"):
        command = commands.add_parser(name)
        command.add_argument("--out", help="write the answer to this file")
        if name != "generate":
            command.add_argument("level")
        if name in ("solve", "analyse", "generate"):
            command.add_argument("--max-steps", type=int, default=MAX_STEPS, help="per search")
        if name == "solve":
            command.add_argument("--claim", choices=SCOPES, default="solvable")
            command.add_argument("--method", choices=("staged", "enumerate"), default="staged")
            command.add_argument("--max-routes", type=int, help="stop after this many matching routes (enumerate)")
            command.add_argument("--seconds", type=float, help="stop after this time; where it stops then differs from run to run")
        elif name == "replay":
            command.add_argument("result")
        elif name == "trace":
            command.add_argument("--route", type=route_of, action="append", required=True, help="such as 1,1,7,3,3; repeat for more")
        elif name == "generate":
            for option in ("seed", "count", "attempts", "budget"):
                command.add_argument(f"--{option}", type=int, required=True)
            for option, usual in (("min-cost", 0), ("stages", 5), ("sockets", 5)):
                command.add_argument(f"--{option}", type=int, default=usual)
            command.add_argument("--width", type=width_of, default=(1, 3), help="legal sockets per stage, low-high")
    args = parser.parse_args(argv)
    try:
        for limit in ("max_steps", "max_routes", "seconds"):
            if getattr(args, limit, None) is not None and not 0 < getattr(args, limit) < float("inf"):
                raise InvalidInput(f"--{limit.replace('_', '-')} must be a number above 0")
        if args.command == "generate":
            answer = generate(args.seed, args.count, args.attempts, args.budget, args.min_cost, args.stages, args.sockets, args.width, args.max_steps)
            code = 0 if answer["outcome"] == "complete" else 1
        else:
            level = check_level(read(args.level))
            if args.command == "solve":
                answer = solve(level, args.claim, args.method, args.max_steps, args.max_routes, args.seconds)
                code = {"proved": 0, "refuted": 1, "unknown": 3}[answer["outcome"]]
            elif args.command == "replay":
                replayed, wrong = check_result(level, read(args.result))
                outcome, code = ("rejected", 1) if wrong else ("accepted", 0) if replayed else ("nothing to replay", 3)
                answer = {"format": "godotkit-puzzle-replay/1", "model": MODEL, "input": digest(level), "outcome": outcome, "replayed": replayed, "problems": wrong}
            elif args.command == "analyse":
                answer = analyse(level, args.max_steps)
                code = 0 if answer["complete"] else 3
            else:
                answer, code = trace(level, args.route), 0
    except (InvalidInput, UnsupportedModel) as error:
        kind = "invalid" if isinstance(error, InvalidInput) else "unsupported"
        answer, code = {"format": RESULT, "model": MODEL, "input": None, "outcome": kind, "error": str(error)}, 2 if kind == "invalid" else 3
    text = as_text(answer)
    if args.out:
        with open(args.out, "w", encoding="utf-8", newline="\n") as file:
            file.write(text)
    else:
        sys.stdout.write(text)
    return code


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception:  # Python's own exit code for a crash is 1, which means refuted here
        traceback.print_exc()
        sys.exit(2)
