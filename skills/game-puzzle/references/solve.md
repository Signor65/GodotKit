# Solve and prove

## Choose the search
Take the first row that fits, and say why it does.

| The model | Search | Mind |
| :- | :- | :- |
| Few combinations, up to about a million | Try them all | The best check for every other method. Work out the number first |
| Every action costs the same | Breadth-first (BFS) | Mark a state as seen when it is queued. Gives the fewest actions, not all solutions |
| Costs differ, none below 0 | Dijkstra | A state is settled when it leaves the queue, not when it enters. Costs of 0 are fine |
| Decisions in stages, each stage once | Dynamic programming, one stage at a time | To count, add up the ways into a state and keep every predecessor |
| Costs below 0 | None of these | Check for loops that pay for themselves: then there is no lowest cost |

- **Loops that cost nothing**: a shortest route needs none, so seen states keep BFS and Dijkstra finite. But the number of routes becomes infinite. Count only routes that visit no state twice, or limit the length, and say so.
- **No natural end**: a limit on depth proves "none within n moves". Only a search that ran out of new states proves "none".
- **Counting shortest routes**: one predecessor per state gives one route and hides the ties. Add up the ways of all predecessors with the lowest cost.
- A heuristic (greedy, random, beam, an A* estimate that can be too high) finds solutions. It proves nothing about the ones it didn't find.

## Claims
Each needs something else. Say which one was asked for and which ones were established.

| Claim | Proved by | Refuted by |
| :- | :- | :- |
| Can be won | One solution, replayed | A complete search without one |
| Impossible | A complete search, or an argument such as parity | One solution |
| Lowest cost is c | A solution of cost c, and a complete search below c | A cheaper one |
| Only one cheapest route | Lowest cost proved, and a complete count of 1 at that cost | A second route of that cost |
| Only one route within the budget | A complete count of 1 | A second route within the budget; the search may stop there |
| Only one layout | A complete count of layouts, not of orders | A second layout |

A refuted "only one" always comes with both solutions. With none at all it is refuted too: give the count 0.
State the **scope** (which levels, which rules, which budget) and **why the search missed nothing**, in a sentence each.

## The result
`staged_sockets.py` prints this, and a solver in a game should give the same fields:

| Field | Meaning |
| :- | :- |
| `format`, `model`, `input` | Version of the form and of the rules, and SHA-256 of the level in its normal form. Raise the model's version when a rule changes |
| `method`, `bounds`, `seed` | How, with which limits, and the seed if chance was involved, otherwise null |
| `claim`, `scope` | What was asked, in words |
| `outcome` | `proved`, `refuted`, `unknown`, and apart from these `invalid` (bad input) and `unsupported` (rules this program doesn't know) |
| `complete`, `why` | Whether everything was searched, and the argument or the reason it stopped |
| `cost`, `count` | With `kind`: `exact`, or `at_most` for a cost and `at_least` for a count when the search stopped. Null when nothing is known |
| `witness`, `counterexample` | Solutions to replay |
| `search` | Steps, and what stopped it. No times: the same input gives the same output |

## Run the example
From any folder, in PowerShell. It needs Python 3.9 or newer, and nothing else. `py list` or `python --version` shows whether it is there. If `py list` shows none, don't start `python`: Windows' install manager may then download one.

```powershell
$puzzle = "${CLAUDE_SKILL_DIR}/examples"     # without Claude: "$HOME/.claude/plugins/marketplaces/godotkit/skills/game-puzzle/examples"
python "$puzzle/staged_sockets.py" solve "$puzzle/fixtures/reference.json" --claim unique-optimum
python "$puzzle/staged_sockets.py" solve "$puzzle/fixtures/reference.json" --claim unique-optimum --method enumerate     # the slow check
python "$puzzle/staged_sockets.py" solve "$puzzle/fixtures/reference.json" --claim unique-within-budget --method enumerate --max-routes 1     # unknown
python "$puzzle/shape_layouts.py"
```

Exit codes: 0 proved, 1 refuted, 2 invalid input or arguments, 3 unknown or unsupported. `--out <file>` writes the answer as UTF-8; `>` in Windows PowerShell 5.1 doesn't.

The reference level allows `[0,1] [1,2] [7] [3] [3,4]` with a budget of 2. It has eight legal routes: one costs 2 (`1,1,7,3,3`), four cost 3, three cost 4. Starting at 0 is legal and loses.

To use it for a game, copy `staged_sockets.py` to the game's `test/puzzle/`, and replace `check_level`, `Game` and the two searches. Keep `Search`, `judge` and the fields of the result, and keep the searches from calling `Game`: the replay
is only a check while it is separate. Compare both searches on a few hundred tiny seeded levels before you trust the fast one.
