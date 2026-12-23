============================================================
PRIORITY INSTRUCTIONS — HARNESS ARCHITECTURE
============================================================

The following instructions take precedence over conflicting
instructions elsewhere in this prompt.

I already have an established Claude Code harness that I use
primarily for professional enterprise software development.

This includes various plugins, skills, hooks, Git workflows,
review workflows and quality-of-life improvements.

I want to establish a separate, lightweight game development
environment that builds primarily on native Claude Code
functionality.

Do not assume that my existing development harness should be
inherited by the game development environment.

The game development toolkit must be independently usable
without my existing enterprise development tooling.

============================================================
PHASE 0 — EXISTING HARNESS AUDIT
============================================================

Before implementing the game development toolkit, inspect my
existing Claude Code environment.

Identify and categorise:

- Installed plugins.
- Enabled plugins.
- Global skills.
- Project-level skills.
- Custom commands.
- Custom subagents.
- MCP servers.
- Language servers.
- Lifecycle hooks.
- Git hooks.
- Global CLAUDE.md instructions.
- Project-level CLAUDE.md instructions.
- Imported instruction files.
- Settings files and their effective scope.
- Automatic planning requirements.
- Automatic brainstorming requirements.
- Automatic review requirements.
- Automatic Git and pull request workflows.
- Context injection mechanisms.
- Session startup behaviour.
- Quality-of-life integrations.

Pay particular attention to:

- GitFlow.
- Superpowers.
- ClaudeForge.
- Mandatory pull request creation.
- Mandatory pull request reviews.
- Automated reviewer agents.
- Mandatory test-driven development workflows.
- Automatic skill invocation.
- Background orchestration.
- Instructions that force particular development processes.

Determine where each behaviour actually originates.

Do not assume that disabling a plugin removes independently
installed hooks, instructions or skills.

Produce a concise audit table containing:

- Component.
- Purpose.
- Configuration source.
- Scope.
- Automatic activation behaviour.
- Estimated context or execution overhead.
- Recommendation for game development.
- Reason for the recommendation.

Do not output credentials, tokens or other sensitive values.

============================================================
ENVIRONMENT ISOLATION
============================================================

Create a game development configuration that retains my existing
quality-of-life improvements while selectively excluding irrelevant
development workflows.

Preserve where available:

- Custom status bar.
- Chat history integration.
- Herdr compatibility.
- Notifications.
- Terminal integrations.
- Personal usability improvements.
- Existing authentication.
- Existing account configuration.
- Security and credential safeguards.
- Native Claude Code functionality.

Exclude from game development by default:

- GitFlow.
- Mandatory pull request workflows.
- Mandatory reviewer workflows.
- Superpowers.
- ClaudeForge workflow orchestration.
- Enterprise-specific development skills.
- Irrelevant MCP servers.
- Irrelevant language servers.
- Automatic documentation workflows.
- Forced brainstorming.
- Forced planning.
- Forced test-driven development.
- Automatic multi-agent orchestration.

Use supported project-level and local configuration mechanisms
wherever possible.

Verify current Claude Code documentation before implementing
configuration changes.

Do not uninstall or globally disable existing plugins.

Do not break existing ERP development workflows.

Do not modify unrelated repositories.

Do not modify global configuration without explicit approval.

If complete isolation cannot be achieved through project-level
configuration, identify the remaining inherited behaviour and
present the least intrusive alternatives.

Investigate a dedicated configuration profile or launcher only
if project-level isolation proves insufficient.

Ensure that quality-of-life features continue working in the
resulting environment.

Apply the lightweight configuration to the toolkit development
repository itself where possible, so that creating and maintaining
the toolkit does not inherit unnecessary enterprise workflows.

Verify effective configuration in a fresh Claude Code session
where possible.

============================================================
DEVELOPMENT PHILOSOPHY
============================================================

This environment is intended for solo, AI-assisted game
development.

Optimise for:

- Rapid iteration.
- Low time to first playable build.
- Creative experimentation.
- Low token consumption.
- Short feedback loops.
- Readable code.
- Practical correctness.
- Easy rollback.
- Observable improvements.
- Minimal development ceremony.

Prefer native Claude Code capabilities whenever they are
sufficient.

Introduce custom functionality only when it provides a clear,
repeatable and measurable benefit.

Do not reproduce native Claude Code functionality through
additional orchestration layers.

Do not require detailed plans for small changes.

Do not require brainstorming for clearly specified tasks.

Do not generate design documents for routine adjustments.

Do not automatically invoke reviews after every implementation.

Do not automatically invoke subagents for ordinary tasks.

Do not require unit tests for purely cosmetic changes.

Use engineering judgement to determine the appropriate level
of planning, documentation, testing and review.

============================================================
RISK-BASED DEVELOPMENT WORKFLOW
============================================================

Classify work informally according to its complexity, impact
and reversibility.

SMALL CHANGES

Examples:

- Adjusting gravity.
- Changing colours.
- Adjusting animation timing.
- Tweaking sound effects.
- Changing scoring parameters.
- Modifying particle effects.
- Adjusting jelly elasticity.

Workflow:

- Inspect relevant implementation.
- Make the change.
- Perform appropriate lightweight validation.
- Report the result concisely.

No mandatory planning, documentation, branching, PRs,
subagents or formal reviews.

STANDARD FEATURES

Examples:

- Implementing combo scoring.
- Adding a menu.
- Introducing a new piece type.
- Implementing a gameplay modifier.
- Improving touch controls.

Workflow:

- Understand the relevant requirements.
- Plan briefly if useful.
- Implement the feature.
- Validate relevant behaviour.
- Inspect the resulting diff.
- Report important decisions and remaining limitations.

COMPLEX OR HIGH-IMPACT CHANGES

Examples:

- Replacing the simulation algorithm.
- Implementing save data migrations.
- Introducing multithreading.
- Implementing native extensions.
- Changing core game architecture.
- Preparing a production release.

Workflow:

- Use native Plan Mode when beneficial.
- Identify important technical risks.
- Establish acceptance criteria.
- Implement incrementally.
- Perform targeted automated testing.
- Benchmark where relevant.
- Conduct a focused review where justified.

Use independent reviewer subagents only when the likely
benefit exceeds the additional cost.

Do not automatically escalate ordinary changes into complex
workflows.

============================================================
SIMPLIFIED GIT WORKFLOW
============================================================

Do not inherit my existing GitFlow development process.

Use a lightweight Git workflow suitable for a solo developer.

- Allow local development directly on main where appropriate.
- Use feature branches for substantial changes where useful.
- Use experimental branches for alternative implementations.
- Support Git worktrees for parallel experiments.
- Prefer small, coherent commits.
- Encourage checkpoints before substantial experiments.
- Inspect diffs before committing.
- Respect existing uncommitted user changes.
- Never discard unrelated work.
- Do not automatically create pull requests.
- Do not automatically request pull request reviews.
- Do not automatically initiate multi-agent code reviews.
- Do not automatically push remote changes.
- Do not automatically merge remote branches.

Perform commits, pushes and other repository operations according
to my explicit instructions and applicable repository policies.

Respect existing remote branch protection and organisation
requirements.

If the current repository or inherited workflow requires a PR,
identify the exact source of that requirement.

Do not recreate GitFlow as a new game-specific skill.

Native Git commands and Claude Code capabilities should be
sufficient for most version control operations.

============================================================
REVISED SKILL ARCHITECTURE
============================================================

Consolidate the nine originally proposed skills into six
primary skills:

1. game-design

   Covers ideation, creative exploration, design critique,
   game mechanics, progression, balancing and game design
   documentation.

2. game-prototype

   Covers rapid prototyping, experimental mechanics,
   alternative implementations and hypothesis validation.

3. game-build

   Covers Godot development, architecture, implementation,
   debugging and feature development.

4. game-polish

   Covers art direction, visual design, UI, animation,
   particles, audio, haptics, responsiveness and game feel.

5. game-verify

   Covers automated testing, gameplay evaluation, physical
   device testing, visual validation, profiling, benchmarking,
   performance optimisation and regression detection.

6. game-release

   Covers Android configuration, builds, deployment, packaging
   and release readiness.

Retain the substantive domain knowledge described in the
original nine skill specifications.

Organise specialised knowledge into selectively loaded
reference files.

Support optional arguments and sub-modes so that invoking a
skill loads only the knowledge required for the current task.

Avoid loading the entire domain reference library.

Design the skills to work independently.

Do not create a mandatory pipeline that requires each skill
to run before the next.

Ordinary natural-language development requests should remain
possible without explicitly invoking a skill.

============================================================
MINIMUM VIABLE HARNESS
============================================================

Start with the smallest effective implementation.

The initial target is:

- Six primary game development skills.
- No custom permanent subagents.
- No additional orchestration framework.
- No mandatory review workflow.
- No automatic LLM-based hooks.
- No automatic full-project validation after each edit.
- No mandatory design documentation workflow.
- No additional MCP servers unless concretely justified.
- Minimal always-loaded instructions.
- Selectively loaded domain references.
- A small number of useful deterministic scripts.

Prefer explicit invocation for expensive workflows.

Consider making most skills explicitly invocable where this
meaningfully reduces recurring context overhead.

Investigate whether a small number of automatically discoverable
skills would improve natural-language requests without creating
unnecessary context overhead.

Do not build functionality simply because Claude Code supports it.

For every proposed custom hook, subagent, MCP server or
automation mechanism, establish:

- What specific problem it solves.
- Why native Claude Code functionality is insufficient.
- When it activates.
- Its estimated token and runtime cost.
- How it can be disabled.
- Whether it affects unrelated projects.

Exclude additions that cannot demonstrate sufficient benefit.

============================================================
VALIDATION OF THE FINAL ENVIRONMENT
============================================================

In addition to the original validation requirements, verify
that the following requests can be handled without unnecessary
workflow orchestration:

1. Increase gravity by 10%.

2. Make the jelly slightly less bouncy.

3. Change the explosion colour.

4. Investigate why grains occasionally duplicate.

5. Compare two alternative connectivity algorithms.

6. Prototype an alternative scoring mechanic.

7. Commit the current changes locally without creating a PR.

8. Create an experimental Git worktree.

9. Perform a targeted performance review.

10. Prepare a debug APK.

Confirm that trivial requests do not automatically trigger:

- Brainstorming sessions.
- Formal specifications.
- Mandatory Plan Mode.
- Multiple reviewer agents.
- Pull requests.
- Full test suites.
- Unrelated documentation updates.

Confirm that existing ERP development repositories retain
their previous behaviour.

Report any configuration changes that require a new Claude
Code session before taking effect.

The final objective is a lightweight, highly capable game
development environment that preserves my personal usability
improvements without inheriting unnecessary enterprise
development processes.