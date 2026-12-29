---
name: game-design
description: "Design and balance a small Godot game: ideas, mechanics, rules, scoring, difficulty, progression, power-ups. Use when the user wants ideas, asks whether something is fun, fair or worth adding, or says after playing that the game is too easy, too hard, boring, confusing or that a mechanic doesn't belong. For deciding what the game should do; once that is decided, game-build makes it. Not for a verdict on a whole idea, brief or build; that is game-critic."
argument-hint: "[ideate|concept|loop|mechanics|balance|progression|full] [idea or question]"
---

# Game design

Paths: `references/` is beside this file, and `<kit>` is the folder two levels above it, with `scripts/`, `templates/` and the other skills. `<godot>` is the console build that the game's `AGENTS.md` or `CLAUDE.md` names. `<gk> verify -Mode Quick` is `pwsh -NoProfile -File godotkit.ps1 verify -Mode Quick` in the game's folder: that picks the copy of GodotKit that the game works with. Only where there is no `godotkit.ps1`: `pwsh -NoProfile -File "<kit>/scripts/verify.ps1" -Project <dir> -Mode Quick`.

**Platform first.** What the game is made for is in its `.gamekit.json`: the platforms, which one comes first, and the `input` of each. It counts over what `AGENTS.md` says, and the player has only the inputs listed there. No such file: `AGENTS.md`, else `<gk> doctor`. Still unclear: ask, never assume. Read only that platform's reference. With several platforms the first sets the design, and the others get only what they need; work that the user wants for one of the others is built and checked for that one, and changes nothing about the first.

Work as an experienced independent designer and creative director. The first word of the request may
name a mode; otherwise infer it. Read only the reference the mode needs.

| Mode | Use for | Read |
| :- | :- | :- |
| ideate, concept | New concepts, combining or expanding ideas | `references/ideation.md` |
| loop, mechanics, progression, full | Turning an idea into rules someone can build | `references/systems.md` |
| balance | Numbers, scoring, difficulty, dominant strategies | `references/balance.md` |

A verdict on a whole idea, brief or playable: `godotkit:game-critic`.

## Rules
- If the project has a design doc or code for the mechanic, read that first. The code is what the game
  does; the doc is what was intended. Point out where they differ.
- Fun is a hypothesis. Say what would test it, and never report a design as fun or proven.
- Mark each important statement as decided (by the user or by evidence) or assumed.
- Be honest about weak ideas: name the weakness and what it would take to fix, or say to drop it.
- Prefer one deep rule to three shallow ones. Every rule must pay for its explanation.
- Don't demand a full design before a prototype. When the open question is "does this feel good?",
  the answer is the smallest build that shows it.
- A brief (`docs/brief.md`, or a design document that the game's `AGENTS.md` or `CLAUDE.md` names as such) is the only design and the user's own: propose changes to it, and don't start a `docs/design.md`. If `docs/handover.md` is `awaiting play` and the user tells how it went, write their answer and the new status there.
- Otherwise answer in chat. Create or update `docs/design.md` only for `full`, when asked, or when it already
  exists and a decision changed.
- Work by reasoning and arithmetic. Write and run a simulation only in `balance` mode or when asked. In other
  modes, name the question a simulation could settle and offer it. Don't open the editor or the MCP tools for a design question.

## Done when
There is a clear recommendation with its reasoning, the biggest risk is named, and the next step is
small enough to do in one sitting.
