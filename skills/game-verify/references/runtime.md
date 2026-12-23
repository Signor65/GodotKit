# Live editor and running game (godot-ai MCP)

For what files and headless runs can't show: the state of a running game, input, stepping, unsaved editor state, computed properties, the profiler.
Reading or editing code, tests and simple screenshots are cheaper without it. No connection is no blocker: say so once and use the scripts.

## Connect
The tools are deferred. Load only what you need, for example `select:mcp__godot-ai__session_manage,mcp__godot-ai__project_run,mcp__godot-ai__game_manage`. For grouped
tools, pass `op` and `params`; the loaded description lists every op.

1. `session_manage(op="list")`. Pick the session whose `project_path` is this project folder (in a worktree, that worktree's folder).
2. Pass its `session_id` on **every** call. Without it a call goes silently to whichever editor is the default, even with several open. Don't use `session_activate`: it changes the default
   for every other Claude session too.
3. No session, or none for this folder: the editor isn't open on it. Use the scripts, or ask the user to open it. Don't open or close editors unasked.

Tools missing altogether: `pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/mcp-setup.ps1" -Project <dir> -Status`.

## Unsaved work belongs to the user
- `project_run` saves every open scene by default. Pass `autosave=false`. The game then runs what is on disk.
- No tool reports unsaved changes, but the window title does: `(Get-Process -Id <editor_pid>).MainWindowTitle` starts with `(*)` when the open scene has some.
- One writer per scene. If it is open with unsaved changes, edit it through MCP and `scene_save`, or ask. Otherwise edit the file, then `scene_open(path, force_reload=true)` if it is the open scene.
- MCP scene edits stay in memory until `scene_save`. Afterwards check the file with `git diff`.
- `batch_execute` groups edits, not game input.

## Run and look
1. `project_run(autosave=false)`, or `mode="custom"` with a `scene`. Go on when `game_status.status` is `live`. `break` means a script error at start: read the error, stop, fix.
2. Runtime script errors don't appear in the run result or the `game` log. Read `logs_read(source="editor")`, and keep `next_cursor` for the next read, because errors from earlier runs stay in the list.
3. State: `game_manage` `get_node_info` for one node, `get_scene_tree` with a small `depth` and a `root_path`, `get_ui_elements` for the rectangles of controls. For a few exact values,
   `editor_manage(op="game_eval")` returning a small dictionary is the shortest: `return {"score": board.score, "grains": board.sim.count()}`.
   In a game with `addons/godotkit_devtools`, `game_eval` can also call its registered operations: settings, scenarios, runs and captures (`devtools.md`).
4. Input: `input_sequence` applies actions on exact frames in one call. Use it instead of several `input_action` calls. `input_mouse` for buttons and drags. A successful reply means the input was sent, so read the state
   afterwards to see what it did.
5. A precise moment: `suspend`, then `next_frame` (one process tick, `process_ticks` counts them), then `resume`. For more than a few frames, let the game run or use a scenario test.
6. Picture: `editor_screenshot(source="game")`. Keep the default size unless a detail needs more. `stale_frame: true` means an old picture.
7. `project_manage(op="stop")` when done.

A run from the editor isn't deterministic: real time decides how many physics ticks pass between two calls. Once you know the cause, write the reproduction as a test.

## Profiler
`profiler_start`, play the slow part for a few seconds, `profiler_stop`, `profiler_get(last_frames=120)`. It names the slowest functions, which `bench.gd` can't. Frame times are capped by vsync when `frame_cap.capped` is true;
read `script_ms`, `physics_ms` and the function list then. It is a debug build inside the editor, so use it to find the cause and `bench.gd` to measure the gain.
