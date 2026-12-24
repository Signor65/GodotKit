# Model

Write this down before any search, in chat or at the top of the solver. Leave out what can't change the answer, and say that you did.

| | Question | In the example |
| :- | :- | :- |
| State | What decides everything that can still happen? | Stage, socket, changes so far |
| Actions | What can the player do, and when is it legal? | Choose one of the sockets that this stage allows |
| Order of a step | What happens first when several things happen at once? | Legal? Then cost, then loss, then win |
| Goal | When is it won? | All stages have a socket and the cost is within the budget |
| Loss | When is it over? | The cost goes over the budget, at once |
| Cost | What counts, and what is free? | A change costs 1; staying and the first placement cost 0 |
| Bounds | What ends the search? | One stage after the other, so it ends by itself; also a step limit |
| Assumptions | What did you decide because the rules don't say? | A stage without a legal socket is a level that can't be won, not an error |
| Symmetries | Which changes leave every solution as it is? | New names for the sockets |
| Same or different | When are two solutions different? | When the ordered sockets differ |

Three rows cause most wrong answers:
- **State too small**: two situations with the same state must have the same future. A used power-up, a turn counter or a direction of travel belongs in it if a rule asks for it. The cost so far does if there is a budget and you search per state.
- **Same or different**: decide it with the user before counting. "Only one solution" may mean the actions, their order, or only the finished picture.
- **Loss**: "over budget at the end" and "over budget at any time" differ once something gives points back.

## What a search can't cover by itself
- **Continuous** values (position, angle, time, force): choose exact cells or fractions if the rules allow it. If you try a grid of values instead, a solution found is real only after a replay in the game, and "none found" is no proof.
- **Hidden** values (a shuffled deck, an enemy's plan): say whether the player knows them. "Can be won with luck", "can be won whatever comes" and "wins 60% of games" are three questions. Searching with the seed known answers only the first.
- **Randomness**: with a fixed seed the rules are an ordinary puzzle, for that seed only.
- **No end**: if states can repeat, remember the ones already seen. If the state can grow for ever, set a limit; the answer then is "none within n moves".

## Geometry
Exact claims need whole numbers or fractions: cells, `Fraction`, cross products of whole coordinates. With floats, write down the tolerance, and check that no result lies near it.
Decide ties: does touching count as overlapping, does a point on the line belong to the shape? Say how a value is rounded, and round like the game.
A discrete check of a layout says nothing about rigid bodies settling into it. One successful physics replay shows a solution with that build, seed, frame rate and machine, no more.

## Orders, layouts, shapes
In the socket puzzle, order is part of the solution. When pieces fill a board, many orders make the same picture. `examples/shape_layouts.py` counts all three on small boards:

| Board | Orders | Layouts | Different after turning or mirroring |
| :- | -: | -: | -: |
| 2x3, three dominoes | 18 | 3 | 2 |
| 2x3, two corner pieces | 4 | 2 | 1 |
| 1x4, two dominoes | 2 | 1 | 1 |

So the 1x4 board has a unique layout, but not a unique order. To adapt the approach:
1. Identify a layout by the set of its placements, and a placement by the cells it covers. Pieces that look the same aren't numbered; a turned piece on the same cells is the same placement.
2. Remove the order in the search instead of afterwards: always cover the first free cell. Something has to cover it, so nothing is missed, and only one placement of each layout does, so nothing comes twice.
3. Compare with the slow way, playing every order, on small boards. That is the independent check.
4. Count turned and mirrored layouts as one only if the board maps onto itself, and only if gravity, colours and a start corner don't make them different for the player.

If the player's order matters for legality (a piece must be supported, a path may be blocked), a layout alone isn't a solution: also find an order that works.
