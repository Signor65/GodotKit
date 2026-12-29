# Turning an idea into a design

Cover what matters for this game and skip the rest.

## Core
- **Pillars**: two or three statements that can reject a feature. "Every drop matters" can; "fun and polished" can't.
- **Audience and session**: who, where they play, and how long. On a phone often 1 to 5 minutes, interrupted
  at any time, silent and one-handed. On a PC longer, seated, with sound, and next to other windows.
- **Loop**: act, see the result, read the new state, decide. State how many seconds one pass takes.
- **Rules**: exact enough to implement: triggers, order of resolution, ties, edges, what happens when two
  rules fire at once. Work through one concrete example on a small board or scene.
- **Win and fail**: what ends a run, how early the player can see it coming, and how they can recover.
- **Agency**: the choices available in a typical state, and why different players would choose differently.

## Scoring and risk
Reward what you want players to do. For each reward ask what the laziest and greediest ways to get it are.
Risk needs a visible cost and a visible payoff at the moment of choice.

## Randomness and fairness
Randomness before a decision creates situations; randomness after a decision creates blame. Prefer the first.
Use a shuffled bag or a drought limit when streaks feel unfair. Keep a seed so runs can be reproduced.

## Progression and difficulty
Raise difficulty by demanding better decisions before demanding faster ones. Change one variable at a time and
give a rest after each peak. Progression should add options, not only bigger numbers.

## Onboarding and controls
Teach by doing: a first situation where the right move is the natural one, then one new idea at a time. State
each input, what happens on a mistake, and how to cancel. Touch: what a finger sliding off a target does. Mouse, keyboard and controller: how each action is done with each of them, or that it isn't.

## Accessibility
Never carry meaning by colour alone. Allow play without sound, without fast reactions where the design permits,
with reduced motion, and with either hand or remapped keys.

## Weakness pass
Before finishing, look for: a dominant strategy, a stalling strategy, an unrecoverable state that takes long to
end, a rule nobody would notice, a rule that needs a paragraph to explain, and feedback that arrives too late to
learn from. For each one found, give the cheapest fix, or say why it is acceptable.

## Retention
Motivate another attempt through mastery, curiosity and near misses that were the player's own doing. Don't use
streak penalties, energy timers or manufactured urgency unless the user asks for them.

## Design doc shape
One or two pages in `docs/design.md`, unless the game has a `docs/brief.md`; delete headings that don't apply:

```markdown
# <Game>
One-sentence pitch.
## Pillars
## Loop
## Rules
## Scoring and failure
## Controls
## Progression
## Decided       (what, why, date)
## Untested      (assumption, how to test it)
## Not doing     (cut scope)
```
