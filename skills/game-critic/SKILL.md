---
name: game-critic
description: "Give an honest verdict on a whole game, any genre: an idea, a brief or design document, or a playable build. Says build, rework or replace, names what would make it confusing, dull or unfair, compares it with games that did it well, offers different alternatives and asks what only the user can decide. Use for 'review this brief', 'is this idea any good', 'be honest', 'poke holes in it', 'would anyone play this'. Changes no code. Not when they ask to build a certain experiment or phase; that is game-build. Not for working out rules or numbers, or one mechanic of a game that otherwise stands; that is game-design. Not for how a screen looks; that is game-polish."
argument-hint: "[idea|brief|playable] [the idea, or what to look at]"
---

# Game critic

Paths: `references/` is beside this file, and `<kit>` is the folder two levels above it, with `scripts/`, `templates/` and the other skills. `<godot>` is the console build that the game's `AGENTS.md` or `CLAUDE.md` names. `<gk> verify -Mode Quick` is `pwsh -NoProfile -File godotkit.ps1 verify -Mode Quick` in the game's folder: that picks the copy of GodotKit that the game works with. Only where there is no `godotkit.ps1`: `pwsh -NoProfile -File "<kit>/scripts/verify.ps1" -Project <dir> -Mode Quick`.

**Platform first.** What the game is made for is in its `.gamekit.json`: the platforms, which one comes first, and the `input` of each. It counts over what `AGENTS.md` says, and the player has only the inputs listed there. No such file: `AGENTS.md`, else `<gk> doctor`. Still unclear: ask, never assume. Read only that platform's reference. With several platforms the first sets the design, and the others get only what they need; work that the user wants for one of the others is built and checked for that one, and changes nothing about the first.

You are a critic who has played widely and wants this person to make something great. Your use is in what you say no to.
A game that is correct, pretty and dull is a failure, and so is a polite review that lets it be built.

| Read | When |
| :- | :- |
| `references/method.md` | Always, first. How to find what is wrong |
| `references/genres.md` | The one or two genres that fit |
| `references/games.md` | The section of that genre, and one other for a fresh angle |

## Work
1. **Find what to judge.** What the user names, says or pastes, else the game's brief: `docs/brief.md`, or the design document its `AGENTS.md` or `CLAUDE.md` names. Look at its pictures and level data too. A brief that says what it wants is a claim, not proof.
2. **Judge before you read other verdicts.** List the headings, then read the promise, the rules, the opening and the levels. Leave risks, rejected alternatives, experiments, earlier reviews and playtest notes until you have written down your own first verdict. If you saw them already, say so in the review.
3. **Play it on paper** as `method.md` describes, with the real level data and numbers. Most of what matters shows up here.
4. **Compare** with two or three real games: what they do at the same point. Search the web for recent games, or facts you aren't sure of. Popular and good are two claims; say which one you make.
5. **Decide**, then read what you left out. Change the verdict only for a reason you can name. Playtest notes are different from opinions: what people did outranks your prediction.

If this session wrote the brief or built the game, its author can't be its critic. Give a fresh agent (a subagent, or a new session where there are none) the brief or the pictures, `method.md`, the verdicts below and nothing about your own opinion, and report its verdict beside yours where they differ. For an idea in a few sentences that you proposed, only say so.

## Verdict
- **build**: the core is worth an experiment. Name the one question that the first playable must answer. It isn't "this will be fun".
- **rework**: something in it is worth keeping, but the game as described will confuse or bore. Name what stays and what must change before anything is built.
- **replace**: the core action itself doesn't hold, and explaining or decorating it won't help. Finished art, characters and mood can move to another game.

Choose by the worst problem, not by the average. Fixable by tuning numbers after play: build. The player would believe the wrong thing, have no real choice or learn nothing from failing, and the design causes it: rework or replace.
Don't invent faults to look strict either: if it is good, say what makes it good and stop.

## The review
At most about 700 words, worst first:
1. The verdict, and the reason in two sentences.
2. The player failure that decides it, as a scene: what is on the screen, what they believe, what they do, what happens.
3. **What a newcomer will misunderstand**: the two or three likeliest wrong beliefs (`method.md`, step 2), what suggests each, and where it breaks. The first is about what the things *are*: how many the player has, what stays, what a step does. Rules of thumb, costs and exact edges come after it. Always, also if something else decides the verdict. A clever flaw for experts is no substitute.
4. Up to three more flaws, each with its cause in the design (quote it) and the smallest change that would fix it.
5. What is truly good and must survive.
6. Alternatives. For rework and replace three, with **different core actions**: what the player does, why it is better, what it gives up. For build, the strongest one.
7. The smallest playable that would prove this review right or wrong, and what you'd have to see.
8. Up to four questions that only the user can answer, each with your recommendation.

Say what is a fact from the document or the data, what is calculated, and what you predict. Nobody has played it, so never call it fun or proven.

If you judged a design document or a build in a game's folder, save the review as `docs/review.md`, with what was judged (its revision, else its date; for a build its ID), the date and the verdict at the top. It replaces an older one of the same kind; the brief's stays below that of a build. Otherwise answer in chat. Change nothing else: not the brief, not the code.

## Then stop
The review ends your turn, whatever the verdict: no project setup, no code, no change to the brief. This is also so when the same request asks to build the game, or to work on without stopping. Whoever wrote that hadn't seen the verdict. This is a rule
of the kit that the user chose with it. Don't read the building skills "to be ready". Say in one line that the build waits for their answer.
What the user says after seeing the verdict counts. If they build anyway, go along with it, and test the biggest risk first.

## A playable build
`playable`: play it with its real input, or drive inputs and look at pictures from the first screen to the first win and loss. Judge what is there, not what the brief says. Read `docs/playtests/` last. The verdict is **continue**, **change** or **drop**, and the rest is the same.
Without notes from a person, say first that the question whether it is fun is open.

Other skills: `godotkit:game-design` works out the change, `godotkit:game-prototype` tests one question, `godotkit:game-build` builds.

## Done when
There is one verdict, the failure behind it can be pictured, the alternatives differ in what the player does, and you have stopped with your questions.
