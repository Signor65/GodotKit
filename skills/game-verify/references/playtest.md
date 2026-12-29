# Gameplay evaluation and human playtests

Before a playtest, settle what analysis can: bots and simulations for run length, dominant strategies and difficulty spikes, and the code for rules that never fire.
Label these as simulated or design analysis.

## Questions for people
Choose two or three per session:
- Do they work out the goal without being told? How long does it take?
- Do controls do what they expected? Where do they repeat a gesture?
- When they lose, can they say why? Do they blame themselves or the game?
- Do they pause to choose, or just react? Do two players play differently?
- When does it get repetitive? Do they restart without being asked?

## Session
Three to five people find most big problems. Ten minutes each, on the hardware it is made for: a phone in the hand they'd use, or a PC with the mouse, keyboard or controller they'd choose. Give this and nothing else:

> "This is an early version. I'm testing the game, not you. Please play as you would at home and say what you're thinking. I can't answer questions until the end."

Then keep quiet. Write down what they do, with times: hesitations, wrong guesses, sighs, laughter, restarts. Don't rescue them unless they are stuck for over a minute, and
note it if you do.

Ask afterwards, openly: "What was that game about?" "What were you trying to do just before the end?" "What was most annoying?" "Was there a moment you'd show a friend?" Avoid
"Did you like it?", "Was it too hard?" and anything that names the feature under test.

If the game is built from a brief (`docs/handover.md` names it), keep one note per session in `docs/playtests/<date>-<n>.md`: build and brief revision, who and how familiar, device, what they did, their words, and apart from that what you make of it and the user's decision, or `pending`. Never fill in what nobody observed.

## Read the results
What people did outranks what they said, and what they said is wrong outranks how they'd fix it. One person is an anecdote; the same stumble from three of five is a
problem. Set the thresholds beforehand, for example "at least three of five restart unprompted". Report the number of players and who they were, since friends and
developers are kinder and more skilled than strangers.

If the game has `addons/godotkit_devtools`, `play.ps1 -Scenario <id> -Seed <n> -Preset <name>` gives each player the same start, and F2 keeps what led to a strange moment. Close the panel before handing it over.

For the user testing alone: play it cold the next day, as a player would (a phone one-handed with the sound off, a PC game with the input you use least), and write the first three annoyances before fixing anything.
