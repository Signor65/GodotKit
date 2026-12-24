# Implement code intelligence in GodotKit and configure my Windows harness

Work in my local Signor65/GodotKit repository. Implement, provision and verify this end to end. A plan alone does not finish the task. Maintain the lightweight, Android-first, GDScript-first workflow. Optimise for accurate edits with minimal context consumption.

## Establish the baseline

I reviewed main at d694061e190667a6e6960b8fb3fbba571ebb2ce7 (plugin 2.5.2, Godot 4.8 console, PowerShell 7.5+). Start with git status, HEAD and the current CLAUDE.md. Adapt to newer local code. Preserve unrelated work. No commit, push, PR, branch switch or resetting files. Use disposable fixtures for experiments.

Read only relevant sections of README.md, .claude-plugin/{plugin,marketplace}.json, .claude/settings.json, templates/game-project/{CLAUDE.md,.claude/settings.json}, scripts/new-game.ps1 and tests/new-game.ps1. Inspect related helpers and tests as needed. Inventory the effective Claude CLI version, plugin sources, enabled scopes, LSP providers, executable paths, PowerShell modules, Blender and existing Python environments. Check for inherited or duplicate providers. Do not print secrets. Verify current Claude plugin syntax, lifecycle and Windows support against installed help and official docs. Check actual Godot flags and LSP capabilities.

There are two outcomes to deliver.

1. Reusable implementation and tests in GodotKit, including setup for new and existing games.
2. Working local tools on this PC. Run the setup yourself once tested. You may install missing user-local tools, approved upstream plugins and isolated dependencies needed below, respecting machine policies. Prefer local project scope. Preserve unrelated Claude settings, global defaults, existing plugin choices, connectors, MCP setup, permissions and other development stacks. Never enable gaming plugins outside game projects. No admin changes, arbitrary repo migrations, blanket upgrades, global Python packages or shell-profile edits.

## Evaluate the GDScript integration before adopting it

Use the installed Godot editor's own GDScript server. Check whether the installed Claude client actually supports a direct connection. A manifest accepting a transport field is insufficient. For stdio clients evaluate these bridges at identifiable revisions.

- https://github.com/twaananen/claude-code-gdscript
- https://github.com/Sods2/claude-code-gdscript-lsp

Consult https://code.claude.com/docs/en/plugins-reference and the linked code intelligence docs. Inspect source, manifest, dependencies, licence, install hooks, runtime requirements, process ownership, Windows paths, project discovery and reconnect logic before executing third-party code. Compare both on the same disposable project when viable, one provider at a time. Reject unsuitable candidates early with concrete evidence. Record reviewed revisions, test results and rationale briefly. If a source cannot be retrieved, mark it untested. Do not install both permanently.

Pick the smallest reliable solution. Prefer a maintained bridge if it passes isolation and lifecycle checks. Use a thin GodotKit launcher or adapter if gaps warrant it. If neither qualifies, implement the minimal local stdio-to-loopback bridge using a suitable available runtime. Do not build a second parser, symbol index, MCP server, or language server. Keep protocol stdout clean, respect byte-based Content-Length framing and partial reads, and bound retries and logs. Honour redistribution licences. Document the chosen version and update path.

### Project identity and lifecycle

- Reuse scripts/godot-path.ps1 and Find-Godot with the existing explicit path, GODOT and fallback rules. Keep scripts/godot-run.ps1 for finite checks. Study scripts/bounded-process.ps1 for bounded probes. A persistent editor needs a separate, explicit lifetime.
- Start on demand for .gd in a trusted game. Resolve the game from the actual workspace or requested file, never the plugin directory. Support an explicit project path. If no project exists, stay idle. If ambiguous, explain how to select one. Avoid eager editor starts in the kit, fixture folders or unrelated sessions.
- Key ownership by canonical absolute project directory including the physical worktree, with correct Windows casing, separators, junctions and file URI encoding. Handle spaces, Unicode and drive letters. A repository URL, shared Git directory, project name or branch alone is insufficient. On workspace changes, revalidate or require a clean reconnect. Never forward a foreign project document.
- Attach to a user editor only with evidence it serves this project and compatible engine. A reachable localhost:6005 or echoed initialization root proves nothing about identity. Where uncertain, use an isolated managed editor on a unique loopback port or degrade safely. Verify the launch flags and bound endpoint. Avoid duplicate imports, editor locks, and interference with Hi-Godot MCP or existing check, verify and capture runs.
- Prevent concurrent startup races, stale registry reuse, PID recycling and port collisions. Keep machine state outside tracked files. Reuse a backend only when safe for multiple clients. Closing one client must not break another. Bound startup, handshake, requests, reconnect and shutdown. Clean up owned children on exit or crash. Never kill by process name or terminate a user editor.
- Exercise diagnostics, hover, document symbols and definition across files. Probe references where supported. Distinguish server capabilities from operations exposed by Claude. Map only supported file types. Keep .tscn, .tres and shaders out of the GDScript mapping.

## Python and Blender

Use the official pyright-lsp@claude-plugins-official integration and a compatible pyright-langserver binary. Reuse an existing working provider. Ensure the binary resolves in Claude's actual environment including Windows launcher behaviour. Configure the kit's Python tooling and opt-in game asset workflow. Do not require Blender, Python or Node for ordinary game creation. Keep Python analysis narrow and exclude caches, generated exports, vendored code and virtual environments from workspace scanning.

Follow scripts/blender-path.ps1 and Find-Blender. Reuse discovery in scripts/blender-api.ps1, scripts/api-cache.ps1 and scripts/asset.ps1 where practical. Honour -Blender and BLENDER_EXE, including ambiguity and invalid explicit paths. Probe the selected Blender for bpy.app.version and its bundled Python version in background factory mode with a timeout.

Resolve compatible version-specific fake-bpy-module stubs from https://github.com/nutti/fake-bpy-module or another verified compatible stub distribution. Check actual package availability and metadata. Match Blender major.minor, record exact stub distribution/version and Python target. If no match, leave ordinary Pyright usable, report degraded Blender typing and retain local Blender API lookup. Never silently substitute latest or an adjacent version.

Use a separate, reproducible analysis environment or stub directory outside game resources, keyed by relevant versions. Use existing uv if appropriate. Point Pyright explicitly at the right environment through supported settings. Preserve existing pyrightconfig.json, pyproject.toml and user preferences. Avoid inherited PYTHONPATH, Blender Python modifications and stub shadowing at runtime. Verify valid bpy usage resolves, a known invalid typed access produces a diagnostic, and correcting it clears the error. Verify real Blender still imports real bpy and runs an existing background asset smoke test. Switching Blender versions must invalidate stale selection.

## PowerShell

Detect PSScriptAnalyzer with Get-Module -ListAvailable and verify Invoke-ScriptAnalyzer works in pwsh -NoProfile. Reuse a compatible installation. If absent, install a reviewed stable version for CurrentUser through the explicit setup path. Keep routine checks offline. Do not install PowerShell Editor Services.

Provide a focused changed-file check for tracked edits, staged changes and relevant untracked PowerShell files, plus an explicit full-kit mode. Handle spaces, deletions, renames and empty diffs. Respect existing settings. Report rule, severity, file and line concisely. Fail explicit lint on errors, surface warnings, distinguish unavailable tooling from clean output. Test a known violation and a clean file. Avoid global suppressions, mass formatting or forcing legacy warning cleanup.

## Provisioning, doctor and recovery

Expose a small consistent PowerShell interface, for example scripts/intelligence.ps1 with Setup, Doctor, Smoke, Lint and Remove modes or equivalent existing conventions. Keep helpers private where possible. Provide explicit feature selection for GDScript, Python, Blender typing and PowerShell. Document exact copyable commands and support an existing game via -Project. Setup must be idempotent and removable. Track ownership and avoid deleting pre-existing packages, plugins or config when reversing changes. Keep downloads and installs confined to explicit setup. Avoid machine paths in committed configuration.

Preserve scripts/new-game.ps1's offline default, staging and optional -Plugin and -Editor behaviour. If adding an opt-in switch, follow its existing post-creation extras and recovery pattern. Keep project setup independent of MCP. Reuse the shared starter and overlays for 2d-portrait, 2d-landscape and 3d-mobile. Keep kit and template settings aligned where shared, preserving the game's directory marketplace, path substitution and godotkit@godotkit enablement. Respect the disabled C# and Kotlin providers. Verify plugin discovery both from the local marketplace and when developing via --plugin-dir. Avoid duplicate providers from multiple scopes.

Doctor should be fast, read-only and offline. Report configured, running, idle, missing, degraded, wrong project and failed states as appropriate. Include resolved versions, provider scope, project identity, transport, endpoint ownership when known, Pyright environment, stub match and analyser availability. Never infer a healthy language server from a listening port. Put active launch and semantic probes in Smoke. Provide concise human output, scriptable JSON and documented exit semantics. Optional absent dependencies must not break unrelated commands. Explicit probes must distinguish skipped checks from passes.

For stale diagnostics, use document versions when available. Discard provably obsolete results, separate sessions and roots, and honour empty diagnostics. Verify current content before acting on unversioned messages. Bound any resync or reconnect to one attempt before targeted validation. Never suppress genuine new failures. Where Claude or a third-party client owns diagnostics, document and test the recovery procedure, and state what cannot be intercepted. Resolve discrepancies against saved content using the appropriate existing Godot check, Pyright CLI, Blender runtime or analyser. Never edit correct code merely to silence stale feedback.

## Integrate into daily work

Keep seven skills, short SKILL.md files and on-demand references. Update only relevant routing in game-build, game-verify, game-asset and shared instructions as needed. Prefer symbols, definitions and references before broad file reads when useful. Prefer typed GDScript for new code. Use scripts/api.ps1 and blender-api.ps1 for engine documentation, MCP for live editor state, and check.ps1, verify.ps1, runtime tests and capture/replay for behavioural evidence. No automatic full-project scans after each edit, additional always-on hooks or routine verbose diagnostic dumps.

Update README.md, relevant guide content and plugin version following repo conventions. Include first install, existing-game adoption, new-game opt-in, troubleshooting stale errors, worktree use, offline fallback and rollback. Keep the game export clean. Do not copy tooling into addons or change the runtime devtools addon for this feature.

## Acceptance tests and handover

Start on one scratch game before any batch as CLAUDE.md requires. Add deterministic regression tests following tests/*.ps1 conventions with offline fixtures for failure paths, and clearly separate real-tool integration checks.

1. Generate all three templates. Exercise default offline creation, opt-in installation, a second setup with no duplicate or destructive changes, and removal on a disposable copy. Test paths with spaces and Unicode.
2. In a disposable Git repo create two actual worktrees with the same project and script names but different sentinel symbols. Open both concurrently and prove each definition resolves to the correct path and content. Introduce an error in A only, verify B stays clean, correct A and verify clearance. Test another independent project and two clients sharing one root. No user branch changes.
3. Test occupied ports, wrong project, stale ownership, restart, disconnect, missing executables and bounded failure. Verify unrelated processes survive and owned processes are released. Run normal validation while the backend is active.
4. Test an error followed by a fix, rapid successive saves, stale messages and an error that genuinely persists. Include Pyright and Blender checks, missing or mismatched stubs, and analyser tests. Keep real-tool skips explicit.
5. Run claude plugin validate ., applicable existing tests/new-game.ps1, tests/verify.ps1, tests/api.ps1, tests/asset.ps1 and any other affected suite. Run new tests and inspect git diff --check, status and the final diff. Fix regressions. Verify the installed Claude plugin path with a real edit and navigation in a scratch session when possible. A raw LSP handshake is insufficient to claim end-to-end Claude success. Avoid recursive Claude sessions or approvals bypasses. If a fresh interactive session is necessary, give me a short exact verification prompt and mark that step pending.
6. Run setup on this PC for the kit's own tooling and prove game setup on a disposable project. Apply local game integration to an explicitly supplied game path if provided. Otherwise leave existing games untouched and give me one exact command to enable a selected game. No unrelated installations. If one feature is blocked, finish the others.

Finish with a compact table of requested features, chosen bridge and justification, repo changes versus machine changes, tests and observed results, remaining limitations, commands for everyday use and rollback. Include actual installed versions and any restart needed. Report measurable evidence only. Do not claim token savings without measurement.
