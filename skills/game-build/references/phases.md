# A new game from a brief, in phases

For a new game, or a large part of one, that starts from a design document, the brief: `docs/brief.md`, or the design document that the user or the game's `AGENTS.md` or `CLAUDE.md` names, such as `docs/<Game>.md`.
It gates only the next phase. Fixes, tweaks and features that the user asks for by themselves go ahead as always, also while a phase waits to be played.

## Files
| File | Whose | What |
| :- | :- | :- |
| The brief | The user's, often written with another assistant | The one current design, with a revision, else its date. Don't edit it; propose changes in the handover. With a brief there is no `docs/design.md` |
| `docs/concept.png`, `docs/levels.json` | The user's | Optional: the look, and exact data. The brief says what they decide |
| `docs/review.md` | `game-critic` | The verdict on one revision of the brief, or on a build |
| `docs/handover.md` | Yours | What is built, and what it waits for |
| `docs/playtests/<session>.md` | The user's, or written down for them | What people did and said, with build and revision |

If they, `.gamekit.json` (platforms, which one is first, inputs) or the request contradict each other on platform, controls, scope or revision, say so and ask the smallest question that settles it, before the work that depends on it. Never settle it by editing the brief or the profile yourself. A game without a profile isn't a contradiction. A playtest note outranks the brief about what happened; the user decides what follows from it. A note about another build is history, not a verdict on this one.

## Before you build
1. Read the handover's status. At `awaiting play` or `awaiting decision`, look for the user's answer: what they say now, a decision in a playtest note, or a request that names the next phase or a change to this build. Any of these is enough: write it and the new status into the handover and go on.
   A general order to build the whole game, or a list of all its phases, isn't an answer. Then say what is waited for, ask once, and stop.
2. No `docs/review.md` for this revision, before the first phase: offer `godotkit:game-critic` in one line, and go on if the user asked to build. If a review is asked for as well, it comes first and ends the turn. The last verdict is rework, replace, change or drop, and the user hasn't reacted to it, with a new revision, an answer or a request for a certain experiment: stop and put its questions to them.
3. Name the target of this phase: the one that the user or the brief gives it, else the first platform. A phase for another target of the profile, such as Android only in a game for Windows first, is no contradiction: build it with that target's input and check it there, and leave `primaryPlatform` and the first platform's controls alone. A target that the profile lacks is one: ask whether to add it.
4. Build one phase: the one the user asked for, else the brief's current experiment. The user asking for it is the approval; note it in the handover. A brief that lists later phases doesn't approve them.

## The first phase
The smallest thing that answers the brief's question, played with the real input: one round, start to end, with a quick restart. Plain shapes, but whatever the question depends on is in: a game about touch or aiming needs its response, one about sound its sound. Leave out other modes, more
levels, menus and final art. Blender models only if the question depends on them. Tuning values where the user can reach them.
The rules may be written properly from the start, with a test, since they stay.

Play it before you hand it over, with real input from the first screen to a win and a loss, and look at the pictures as someone who knows nothing. If the review or the brief names a likely misreading, look for exactly that. Fix what is unclear; don't start on beauty.

## Later phases
Content, then look, sound and interface, then the release candidate, or as the brief says. One phase, one session: the files carry what matters, and a fresh session costs less and is less attached to what it built. Where performance decides the feel, measure on the target hardware in the first phase that can show it, and before adding expensive effects (`game-verify`, `performance.md`). The release candidate isn't done without it.

## Then stop
Every phase ends with a build to play, `docs/handover.md` and the end of your turn. This is the user's standing decision, and it holds although their prompt, the brief or a plan written beforehand says to go on without stopping: whether it is clear and fun can only be found by a person, and everything built on a wrong answer is lost. Say in one line that you stopped for this. Only the user, knowing that this phase is ready to play, can skip it.

When they answer, whichever skill is in use by then, write the answer and the new status into the handover at once: the next session knows only the files.

`docs/handover.md`, at most a page, rewritten each time. If a file of that name already holds something else, put this on top and keep the rest:

```markdown
# Handover
Status: awaiting play | awaiting decision | in work | blocked | done (nothing waits)
Build B<n, one more at each handover> (<commit, if it is committed>), brief revision <n>, phase <name>, for <target of this phase; the game's first platform if it is another>, <date>. Approved by the user: <what, when>
## Play it
Command, `.exe` or APK, controls, how long a round takes
## Watch for
The question of this phase. One neutral task to give a player, without the answer in it
## Built, and checked how
Result, platform it ran on, hardware, input really used, settings. A run in a window on this PC, with a mouse for a finger or on an emulator is a stand-in: call it that, not a check of the phone. What was not checked, and that nobody has played it yet
## Different from the brief, and proposals
## Open questions
## Next, if approved
```

Tell the user: how to play it, what to watch for, that a note goes into `docs/playtests/`, and to start a new session for the next phase.
