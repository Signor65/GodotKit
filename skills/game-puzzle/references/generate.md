# Generate and analyse

## Generate
1. **Write the conditions as claims**: "winnable within 3, exactly one cheapest route, lowest cost at least 2". The last kind keeps out trivial levels. Vague ones ("interesting") need a metric or a person.
2. **Fix the seed, the number of attempts and the steps per level** before starting. Use one generator of your own, seeded once. In Python only `random.random()` keeps its sequence between versions, not `choice` or `sample`. In Godot use a `RandomNumberGenerator`, and don't expect
   the same numbers as in Python.
3. **Check every candidate completely.** One whose search stopped is rejected as undecided, never accepted.
4. **Drop repeats** by a key that is equal for levels that play the same. Only use a symmetry that keeps every rule: in the socket puzzle, new names for the sockets do. In a game where the distance between sockets costs something, they don't. Mirroring may keep the solutions and still be another level
   for the player; ask.
5. **Count why candidates were rejected.** If nearly all fail for one reason, change how levels are made: build backwards from a solution, or change a near miss.
6. **Stop honestly.** If the attempts run out, return the levels found, marked `partial`. That doesn't show that no others exist; for that, search all levels or give an argument.

```powershell
$puzzle = "<kit>/skills/game-puzzle/examples"
python "$puzzle/staged_sockets.py" generate --seed 7 --count 5 --attempts 500 --budget 3 --min-cost 2      # complete, exit 0
python "$puzzle/staged_sockets.py" generate --seed 7 --count 1 --attempts 500 --budget 4 --min-cost 5      # partial, exit 1: five stages have only four changes
```

The game gets the levels as data. Seeds, solutions and rejection counts stay in `test/puzzle/`, or in notes. If a level needs a "best" score, ship that number, not the route.

## Analyse and balance
Give a number only with its definition. `staged_sockets.py analyse <level>` prints both.

| Metric | Definition | Tells you |
| :- | :- | :- |
| Branching | Legal actions in each state, or at each stage | How much there is to look at |
| Forced decisions | States with exactly one legal action | How long the player only follows |
| Routes by cost | Complete routes for each cost | Whether nearly right is possible, or only perfect |
| Slack | Budget minus lowest cost | How many mistakes are allowed. 0: none |
| Recoverable mistakes | Actions that raise the lowest total still possible, but can still win | Forgiving or strict |
| Traps | Actions after which the game goes on, but can't be won | Where the player loses without noticing |

Say whether states or routes are counted: a trap that many routes pass is still one trap. Leave out a metric that means nothing for this game.

The reference level with budget 2 has slack 0 and two traps: starting at 0, and going from 1 to 2. In both, the player goes on for some stages before the loss shows. With budget 3 it has no trap and three recoverable mistakes. So the budget changes its character, not only how hard it is.

These describe the rules. "Harder" is a guess from them until people play: say "estimate", and use `godotkit:game-verify` (playtest) for the rest. What to do about it is for `godotkit:game-design` (balance). Tune with one change at a time, and analyse again.
