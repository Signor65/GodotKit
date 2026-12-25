# A new game from a brief, in phases

For a new game, or a large part of one, that starts from a design document, usually `docs/brief.md`. Features, fixes and tweaks in a game that is already being played don't need this.

## Files
| File | Whose | What |
| :- | :- | :- |
| `docs/brief.md` | The user's, often written with another assistant | The one current design, with a revision. Don't edit it; propose changes in the handover. With a brief there is no `docs/design.md` |
| `docs/concept.png`, `docs/levels.json` | The user's | Optional: the look, and exact data. The brief says what they decide |
| `docs/review.md` | `game-critic` | The verdict on one revision |
| `docs/handover.md` | Yours | What is built, and what it waits for |
| `docs/playtests/<session>.md` | The user's, or written down for them | What people did and said, with build and revision |

If they contradict each other on platform, scope or revision, ask before the work that depends on it. A playtest note outranks the brief about what happened; the user decides what follows from it. A note about another build is history, not a verdict on this one.

## Before you build
1. Read the handover's status first. If it says `awaiting play` or `awaiting decision` and the user hasn't answered that, in this session or in a playtest note with a decision, say what is waited for and stop.
2. No `docs/review.md` for this revision: offer `/godotkit:game-critic` before the first phase, unless the user has said to build. A verdict of rework or replace, and no word from the user since: stop and put its questions to them.
3. Build one phase: the one the user asked for, else the brief's current experiment. The user asking for it is the approval; note it in the handover. A brief that lists later phases doesn't approve them.

## The first phase
The smallest thing that answers the brief's question, played with the real input: one round, start to end, with a quick restart. Plain shapes, but whatever the question depends on is in: a game about touch needs its response, one about sound its sound. Leave out other modes, more
levels, menus and final art. No Blender models yet. Tuning values where the user can reach them.
The rules may be written properly from the start, with a test, since they stay.

Play it before you hand it over, with real input from the first screen to a win and a loss, and look at the pictures as someone who knows nothing. If the review or the brief names a likely misreading, look for exactly that. Fix what is unclear; don't start on beauty.

## Later phases
Content, then look, sound and interface, then the release candidate, or as the brief says. One phase, one session: the files carry what matters, and a fresh session costs less and is less attached to what it built. Where performance decides the feel, measure on the target phone in the first phase that can show it, and before adding expensive effects.

## Then stop
Every phase ends with a build to play, `docs/handover.md` and the end of your turn. This holds although a prompt, brief or plan written beforehand says to go on without stopping: whether it is clear and fun can only be found by a person, and everything built on a wrong answer is lost. Say in one line that you stopped for this. Only the user, knowing that this phase is ready to play, can skip it.

`docs/handover.md`, at most a page, rewritten each time. If a file of that name already holds something else, put this on top and keep the rest:

```markdown
# Handover
Status: awaiting play | awaiting decision | in work | blocked
Build <id or commit>, brief revision <n>, phase <name>, <date>. Approved by the user: <what, when>
## Play it
Command or APK, controls, how long a round takes
## Watch for
The question of this phase. One neutral task to give a player, without the answer in it
## Built, and checked how
Result, device, settings. What was not checked, and that nobody has played it yet
## Different from the brief, and proposals
## Open questions
## Next, if approved
```

Tell the user: how to play it, what to watch for, that a note goes into `docs/playtests/`, and to start a new session for the next phase.
