---
name: game-puzzle
description: "Answer an exact question about the rules of a Godot game by searching them: can this level be won, what is the cheapest solution, is it the only one, how many are there, generate levels that must have one, find traps and slack, check a solution against the game. Use for puzzles, levels and turn-based rules with countable moves, also when asked 'is this level even possible?'. Not for whether something is fun or what the rules should be; that is game-design. Not for movement, physics feel, shaders or ordinary bugs."
argument-hint: "[model|solve|prove|generate|analyse|validate] [level, rules or question]"
---

# Game puzzle

Paths: `references/` is beside this file, and `<kit>` is the folder two levels above it, with `scripts/`, `templates/` and the other skills. `<godot>` is the console build that the game's `AGENTS.md` or `CLAUDE.md` names. `<gk> verify -Mode Quick` is `pwsh -NoProfile -File godotkit.ps1 verify -Mode Quick` in the game's folder: that picks the copy of GodotKit that the game works with. Only where there is no `godotkit.ps1`: `pwsh -NoProfile -File "<kit>/scripts/verify.ps1" -Project <dir> -Mode Quick`.

Optional: most games need none of this. Infer the mode if none is named, and read only its reference.

| Mode | Use for | Read |
| :- | :- | :- |
| model | Writing the rules down so that they can be searched | `references/model.md` |
| solve, prove | A solution, the lowest cost, "impossible", "the only one" | `references/solve.md` |
| generate, analyse, balance | Levels that meet a condition; traps, choices, slack | `references/generate.md` |
| validate, regression | Replaying solutions and refused actions in the game's own rules | `references/validate.md` |

A shape puzzle, or any other where the order of the actions doesn't matter: "Orders, layouts, shapes" in `model.md`.

## Work in proportion
1. Read the rules in the game's code. The code is what the game does. If it and the user's words differ, say so and ask which one counts.
2. Write the model in a few lines, and say exactly which claim the question asks for. "Solvable", "costs 2", "only one solution" and "only one cheapest solution" are four claims.
3. If a table by hand or ten lines of code settle it, do that. Otherwise write the smallest search in the game's `test/puzzle/` folder, which exports leave out. Set a limit on steps before the first run.
4. Replay each solution through rules that the search doesn't use, best the game's own.
5. Answer with the claim, its scope, the solution or counterexample, and whether the search was complete.

## Rules
- A search that stopped (step limit, time, memory, Ctrl+C) can show that something exists. It never shows that something is impossible, unique or cheapest. Say "unknown", with what was found so far.
- Nor does a model that leaves something out: name what it leaves out. A continuous or hidden part of the rules isn't searched by trying some values.
- Invalid input is an error in the input, not an unsolvable level.
- The search is a tool beside the game. No solver, solution or lookup goes into code that ships, and the game's rules don't know that it exists.
- Counts of choices and traps describe the rules. Difficulty shows only when people play.
- Keep each run to about a minute, unless the user agreed to more.
- The example needs Python 3.9 or newer; nothing else in GodotKit does. If Python is missing, say that the example was skipped, don't install it, and write the search in GDScript as a test instead, or reason it out.

Other skills: `godotkit:game-design` decides what the rules should be, `godotkit:game-build` changes the game, `godotkit:game-verify` runs the engine, captures and tests.

## Done when
The question has one answer: proved, refuted or unknown, with its scope and limits, and every solution shown was replayed. What wasn't checked, such as the real game or the device, is named.
