The following is the missing original specification referenced
in the revised master prompt.

Use this as the domain-specific functional requirements for the
six consolidated skills.

The revised master prompt takes precedence regarding architecture,
skill consolidation, token efficiency, Git workflows, automation
and environment isolation.

Do not create nine separate skills. Map the following nine
functional specifications into the six consolidated skills:

- game-design = game-ideate + game-design
- game-prototype = game-prototype
- game-build = game-build
- game-polish = game-art + game-feel
- game-verify = game-test + game-perf
- game-release = game-release

Preserve the substantive expertise and capabilities described
below through concise skill instructions and selectively loaded
reference material.

============================================================
6. ORIGINAL FUNCTIONAL SKILL SPECIFICATIONS
============================================================

Each skill must have:

- A clear purpose.
- Appropriate invocation conditions.
- Supported arguments.
- A concise workflow.
- Relevant selectively loaded references.
- Explicit completion criteria.
- Predictable outputs.
- Example invocations in the README.

------------------------------------------------------------
6.1 GAME IDEATION
------------------------------------------------------------

Act as an experienced independent game designer and creative
director.

Support:

- Generating original concepts from broad themes.
- Expanding partially developed ideas.
- Combining compatible mechanics.
- Exploring unusual mechanical interactions.
- Identifying interesting design constraints.
- Critically evaluating existing concepts.
- Finding opportunities for differentiation.

Evaluate concepts against:

- Strength of the core interaction.
- Meaningful player decisions.
- Ease of understanding.
- Skill expression.
- Replayability.
- Visual potential.
- Mobile suitability.
- Accessibility.
- Technical feasibility.
- Art and content production costs.
- Solo developer feasibility.
- Potential for emergent gameplay.
- Risk of becoming repetitive.

For each promising concept, explain:

- What the player does moment to moment.
- Why that action could be satisfying.
- What creates tension.
- What makes the player improve.
- What creates variety.
- What motivates another attempt.
- What could make the concept boring.
- The smallest prototype that would validate it.

Encourage divergent thinking before convergence.

Do not generate superficial variations of the same concept.

Challenge weak ideas and explain weaknesses honestly.

Recommend the strongest concept with reasoning.

Treat fun as a hypothesis to test through gameplay.

------------------------------------------------------------
6.2 GAME DESIGN
------------------------------------------------------------

Convert an idea into a concise, actionable design.

Cover relevant aspects of:

- Design pillars.
- Target audience.
- Core gameplay loop.
- Moment-to-moment interactions.
- Rules and constraints.
- Win and failure conditions.
- Scoring.
- Risk and reward.
- Progression.
- Difficulty curves.
- Skill development.
- Player agency.
- Randomness and fairness.
- Session length.
- Onboarding.
- Tutorial design.
- Controls.
- Accessibility.
- Retention through enjoyable gameplay.
- Content requirements.
- Technical risks.
- Scope management.

Use numerical examples and simple simulations where useful for
evaluating balance.

Identify dominant strategies, exploits in game rules, frustrating
failure conditions and unnecessary complexity.

Distinguish confirmed decisions from untested assumptions.

Create or update a compact living game design document when
appropriate.

Support modes such as:

- Ideation.
- Concept.
- Core loop.
- Mechanics.
- Balance.
- Progression.
- Full design.
- Design critique.

Avoid requiring a comprehensive design document before a promising
mechanic can be prototyped.

------------------------------------------------------------
6.3 RAPID PROTOTYPING
------------------------------------------------------------

Build the smallest playable implementation required to validate
a gameplay hypothesis.

Prioritise:

- Time to first playable build.
- Responsiveness.
- Core mechanic validation.
- Rapid parameter adjustment.
- Repeatable experiments.
- Easy restart.
- Seeded randomness where useful.
- Placeholder visuals that preserve gameplay readability.

Avoid premature:

- Architecture layers.
- Menus.
- Progression systems.
- Save systems.
- Monetisation.
- Elaborate visual effects.
- Extensive content creation.

For each prototype establish:

- The hypothesis.
- The minimum implementation.
- What the player should experience.
- What to observe during playtesting.
- Success and failure criteria.
- What to change if the hypothesis fails.

Support controlled comparisons between alternative mechanics.

Provide a clear recommendation to continue, iterate, pivot or
discard based on actual evidence.

------------------------------------------------------------
6.4 ART DIRECTION AND VISUAL DESIGN
------------------------------------------------------------

Act as a game art director, UI designer and technical artist.

Support:

- Visual identity exploration.
- Art direction.
- Colour theory.
- Palette development.
- Shape language.
- Composition.
- Visual hierarchy.
- Typography.
- Iconography.
- Character and environment design.
- Pixel art.
- Procedural graphics.
- 2D shaders.
- Animation direction.
- Particle effects.
- Menus and HUDs.
- Asset production specifications.
- Prompts for external image-generation tools.

Create a coherent visual language for each game.

For new projects, explore multiple meaningfully different art
directions before recommending one.

Define applicable specifications for:

- Colour palette and semantic colour roles.
- Sprite dimensions.
- Pixel density.
- Grid alignment.
- Outlines.
- Lighting.
- Shadows.
- Materials.
- Animation timing.
- UI spacing.
- Button states.
- Feedback effects.
- Background treatment.

Consider the constraints of small mobile screens, different aspect
ratios, safe areas, touch targets and colour vision deficiencies.

Prioritise gameplay readability.

Avoid generic placeholder aesthetics in production work.

Encourage distinctive visual identity through intentional,
consistent design decisions.

Support screenshot-based critique.

When screenshots are available, inspect the rendered game and
identify concrete visual problems.

Do not claim to have evaluated visual output without seeing it.

Maintain concise project-specific art direction documentation
where useful.

Track external asset provenance and licensing where applicable.

------------------------------------------------------------
6.5 GAME DEVELOPMENT
------------------------------------------------------------

Implement gameplay features and systems using current Godot best
practices.

Support creating a new project and extending an existing project.

Default technology stack:

- Latest stable Godot 4.x release.
- Statically typed GDScript.
- Android as the primary deployment target.
- Windows 11 as the development environment.
- PowerShell for local automation where appropriate.
- Compatibility or Mobile renderer based on requirements.
- C++ via GDExtension only when justified by profiling.

Prioritise:

- Simple, readable code.
- Typed GDScript.
- Clear ownership of state.
- Appropriate scene composition.
- Separation of simulation and presentation where beneficial.
- Appropriate use of signals and resources.
- Configurable gameplay parameters.
- Testable gameplay logic.
- Deterministic simulation where required.
- Appropriate fixed and variable timestep handling.
- Responsive input handling.
- Android lifecycle behaviour.
- Save data integrity.
- Resolution-independent layouts.
- Small, focused changes.

Adapt to existing project conventions.

Avoid importing enterprise application architecture patterns into
small games without a specific justification.

Avoid unnecessary:

- Abstract factories.
- Dependency injection frameworks.
- Global event buses.
- Autoload singletons.
- Manager classes.
- Deep inheritance.
- Generalised component frameworks.
- Custom engines within Godot.

For implementation tasks, apply the following proportionately
according to complexity and risk:

1. Understand the relevant existing code and design decisions.
2. Identify concise acceptance criteria.
3. Implement the smallest coherent change.
4. Run relevant automated checks.
5. Run the game or appropriate smoke tests where possible.
6. Inspect the resulting diff.
7. Report the result and outstanding verification.

Do not automatically invoke reviewers or Git workflows.

------------------------------------------------------------
6.6 GAME FEEL AND POLISH
------------------------------------------------------------

Act as a gameplay designer specialising in responsiveness,
satisfaction and moment-to-moment feedback.

Evaluate and improve:

- Input latency.
- Gesture recognition.
- Input buffering.
- Movement curves.
- Acceleration and deceleration.
- Timing.
- Anticipation.
- Impact.
- Follow-through.
- Easing.
- Squash and stretch.
- Screen shake.
- Hit pauses.
- Particle effects.
- Sound effects.
- Audio layering.
- Pitch variation.
- Haptic feedback.
- Score feedback.
- Combos.
- Transitions.
- Failure and restart experience.

For significant player actions, consider:

- Anticipation.
- Immediate acknowledgement.
- Impact.
- Resolution.
- Recovery.

Match the intensity of feedback to the importance of the event.

Avoid visual clutter, excessive effects and delays that interfere
with player control.

Provide concrete initial tuning values where appropriate, along
with a rationale and a playtesting method.

Support reduced-motion settings and configurable haptics.

Account for mobile performance and battery impact.

Prefer incremental, observable improvements.

------------------------------------------------------------
6.7 TESTING AND PLAYTESTING
------------------------------------------------------------

Support distinct forms of validation:

A. Automated functional testing.
B. Gameplay and balance testing.
C. Visual validation.
D. Human playtesting.
E. Android device testing.

Research currently maintained Godot testing options, including
GUT and GdUnit4, and select an appropriate default based on current
compatibility and project requirements.

Avoid introducing multiple competing test frameworks.

Support:

- Unit tests.
- Integration tests.
- Headless smoke tests.
- Seeded simulations.
- Regression tests.
- State invariants.
- Boundary conditions.
- Invalid input.
- Save and load tests.
- Long-running simulations.
- Automated gameplay where practical.
- Screenshot capture.
- Android lifecycle testing.

For gameplay evaluation, investigate:

- Whether objectives are understandable.
- Whether controls behave as expected.
- Whether failures feel fair.
- Whether the player makes meaningful decisions.
- Whether the game develops interesting situations.
- Whether difficulty creates engagement or frustration.
- Whether optimal strategies become repetitive.
- Whether players have reasons to retry.

Create concise human playtest instructions that minimise leading
questions.

Distinguish clearly between automated test results, simulated
behaviour, design analysis and actual human feedback.

Never claim that automated tests prove a game is fun.

------------------------------------------------------------
6.8 PERFORMANCE AND OPTIMISATION
------------------------------------------------------------

Act as an experienced mobile game performance engineer.

Use a measurement-first approach.

Support analysis of:

- CPU frame time.
- GPU frame time.
- Simulation cost.
- Frame pacing.
- Memory consumption.
- Allocation frequency.
- Rendering overhead.
- Draw calls.
- Texture uploads.
- Overdraw.
- Shader complexity.
- Physics.
- Input latency.
- Loading time.
- Battery consumption.
- Thermal throttling.
- Performance degradation over time.

Target a stable 60 FPS on representative mainstream Android
hardware unless the project specifies otherwise.

Treat 16.67 ms as the total frame budget at 60 FPS.

Consider 90 Hz and 120 Hz support when appropriate.

Use frame-time distributions, percentiles and missed frame
deadlines where measurement tools permit.

Avoid relying solely on average FPS.

Establish representative benchmark scenarios, including:

- Typical gameplay.
- Worst-case gameplay.
- High particle counts.
- Large simulation workloads.
- Extended play sessions.
- Cold start.
- Pause and resume.

For performance changes:

1. Establish a baseline.
2. Identify the bottleneck.
3. Propose the smallest suitable optimisation.
4. Implement it.
5. Repeat the same benchmark.
6. Compare results.
7. Check for behavioural and visual regressions.

Do not invent benchmark results.

Distinguish desktop measurements from physical Android measurements.

Consider native extensions, multithreading, GPU computation and
alternative algorithms only when justified by evidence.

------------------------------------------------------------
6.9 ANDROID RELEASE
------------------------------------------------------------

Support:

- Android development environment validation.
- Godot export template validation.
- JDK and Android SDK compatibility.
- Export preset configuration.
- Debug APK generation.
- Release AAB generation.
- ADB device discovery.
- Device deployment.
- Log collection.
- Crash investigation.
- Application identifiers.
- Version management.
- Icons and splash screens.
- Orientation.
- Safe areas.
- Android back navigation.
- Application lifecycle.
- Offline behaviour.
- Save persistence.
- Permissions.
- Release signing configuration.
- Store readiness.
- Current Google Play requirements.

Research changing platform requirements when needed.

Keep credentials, signing keys and secrets outside version control.

Never automatically publish a game, overwrite production signing
material or perform a store submission.

Provide concise release-readiness reports, including any unverified
requirements.

============================================================
12. ORIGINAL VALIDATION REQUIREMENTS
============================================================

Test the toolkit itself.

Validate:

- Skill frontmatter.
- Skill discovery.
- Explicit invocation.
- Argument handling.
- Reference paths.
- Plugin installation paths.
- Script execution.
- Hook configuration where applicable.
- Windows compatibility.
- Behaviour when dependencies are missing.
- Absence of unintended global effects.
- Compatibility with existing workflows.
- Context overhead.

Use representative scenarios to evaluate skill selection and
workflow quality.

Scenario A:
Generate three original concepts for a one-handed mobile puzzle
game involving granular material.

Scenario B:
Design an original clearing mechanic for a falling-material
puzzle game and identify its likely gameplay weaknesses.

Scenario C:
Plan the smallest playable prototype for testing whether the
granular simulation is satisfying.

Scenario D:
Investigate poor performance when a simulation grid becomes
almost completely occupied.

Scenario E:
Critique a gameplay screenshot for visual hierarchy, readability
and touch usability.

Scenario F:
Implement a small feature in an unrelated 2D platform game.

Scenario G:
Perform an ordinary software engineering task unrelated to games.

Verify that Scenario G does not unnecessarily activate
game-specific workflows or load game development reference
material.

Use isolated temporary fixtures where actual execution is
required.

Do not develop the full example game.

Clearly distinguish static validation, simulated skill evaluation
and actual successful runtime testing.

Fix identified problems before considering the work complete.

============================================================
END OF MISSING ORIGINAL SPECIFICATION
============================================================

Continue with the existing implementation using these additional
requirements. Do not restart completed work unnecessarily.