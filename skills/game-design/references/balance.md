# Balance

1. **Write down the target** as something measurable: median run of 90 seconds, a beginner clears level 3 in under
   five tries, a risky line pays about 1.5 times the safe one but fails a third of the time.
2. **Do the arithmetic first.** Expected value per action and per second for each strategy. Many problems show up
   here without any simulation.
3. **Simulate when the arithmetic can't answer**: interacting rules, long runs, or distributions rather than averages.
   Prefer the game's own simulation class run headless over a model written from scratch, because a model tests your
   assumptions and not the game.
   Keep each run to about a minute: start with a few seeds, print results as they come, give the script a time limit, and
   run independent cases as parallel processes. Go longer only if the spread is too wide to answer the question.
4. **Compare simple bots**: random, greedy, cautious, and one that exploits the suspected weakness. If random does
   nearly as well as greedy, decisions don't matter. If one simple bot beats everything, that is the dominant strategy.
5. **Report distributions** (p10, p50, p90), the number of seeds and the version of the numbers used. Use the same
   seeds before and after a change. Stop adding runs when the answer stops changing, and say so if the spread is still wide.
   In a game with `addons/godotkit_devtools`, two variants can be two presets, and `play.ps1 -ComparePresets 'a,b'` lists what differs.
6. **Change one number at a time**, by enough to notice (often 20 to 50%), then fine-tune.

A question with a definite answer (can this level be won, how many solutions does it have) isn't a matter of samples: `/godotkit:game-puzzle` searches all of them.

Useful checks:
- Growth: if scores multiply (combo times level times chain), work out the 99th-percentile run. It decides the
  number format and whether early points still matter.
- Difficulty: plot failure rate against time or level. Spikes and flat stretches both need a reason.
- Economy: list every source and sink. Anything with a source and no sink inflates.
- Exploits: can the player gain by waiting, undoing, failing on purpose, or repeating the safest action?

Bots measure rules, not enjoyment. Label results as simulated, and name what only a human playtest can settle.
