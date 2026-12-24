# Validate against the game

A solver answers for its model. Only a replay in the game's own rules shows that the model is the game.

1. **Replay the result in the model.** `staged_sockets.py replay <level> <result>` plays the solutions of a result again and rejects a changed route, a wrong cost and a result of another level. It confirms the routes shown, not that there are no others.
2. **Write a trace**: the solution, a legal route that loses, and actions that must be refused, each with the state after it.
3. **Play the trace in the game's rules** in a test, and compare after **every** action. A comparison at the end alone lets two mistakes cancel out.
4. **See it fail once**: change one expected number, run it, put it back, and run it again.
5. **Keep the smallest case that failed.** Take away stages, moves or pieces for as long as it still fails, then store it as a level or route with the reason in a comment.

```powershell
$puzzle = "${CLAUDE_SKILL_DIR}/examples"
python "$puzzle/staged_sockets.py" solve "$puzzle/fixtures/reference.json" --claim unique-optimum --out result.json
python "$puzzle/staged_sockets.py" replay "$puzzle/fixtures/reference.json" result.json
python "$puzzle/staged_sockets.py" trace "$puzzle/fixtures/reference.json" --route 1,1,7,3,3 --route 0,1,7,3,3,4 --route 2,1,7,2 --out trace.json
```

## In Godot
`examples/godot/test_socket_rules.gd` plays `examples/fixtures/trace.json`, so this part needs no Python. In a game made by `new-game.ps1`:

| From `examples/` | To the game | |
| :- | :- | :- |
| `godot/test_socket_rules.gd` | `test/` | Change the preload to the game's rules class, and `place` and the state to what it has |
| `fixtures/trace.json` | `test/puzzle/` | Or a trace of your own |
| `godot/socket_rules.gd` | `rules/` | Only to try the example. A game has its own rules |

`pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/verify.ps1" -Project <dir> -Mode Test -Target test_socket_rules -RequireTests`

With GUT or gdUnit4, write the same loop with their assertions. Godot reads every number in JSON as a float, so make them whole before comparing.
If the rules sit in a scene, moving them into a plain class is usually the smaller job (`/godotkit:game-build refactor`).

When the two differ, find out which one is wrong before changing either: the game's rule may be the bug, or the model may have misread it. After a correction of the model, everything it proved before has to be run again.

Input, rendering, physics, captures and phones: `/godotkit:game-verify`. A capture of the in-game tools can supply the route of a case, but its verdict is `game-verify`'s.
