@AGENTS.md

## Only for Claude Code
The rules are in `AGENTS.md`, which Codex reads too. Change them there; this file is only for what Codex doesn't have.
- "Plan first" is Plan Mode. "A code review" is `/code-review high`.
- If the LSP tool answers for `.gd` files, find definitions and references with it before reading whole files. An error from it that doesn't fit the saved file is old: `verify -Mode Quick` decides. Never change right code to silence it.
