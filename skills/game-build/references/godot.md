# Godot 4.8 practice

## Structure
- One owner per piece of state. Others read it or ask the owner to change it.
- Call down, signal up: a parent calls its children; a child emits a signal and doesn't reach for its parent.
- Scenes for things that have a place or a look. `RefCounted` classes for rules and simulation. `Resource` classes for data
  that is edited in the inspector.
- Keep rules free of nodes when they need tests, seeds or speed; presentation reads the result. For a simple object, one
  scene with one script is better than a split.
- An autoload is justified for what truly outlives scenes, such as settings, saves or music. Not as a way to reach things.
- Prefer composition with a child scene to a second level of inheritance.

## GDScript
- Type everything, including arrays (`Array[Vector2i]`) and loop variables (`for i: int in ...`). It catches errors at load and typed code runs faster.
- `@export_range(0, 2, 0.05) var x := 1.0` for tuning values. A saved scene overrides the script default, so when a changed default
  has no effect, look in the `.tscn`.
- `Resource`s are shared between instances. Use `resource_local_to_scene` or `duplicate()` before changing one at runtime.
- Arrays, dictionaries and packed arrays are passed by reference; `duplicate()` when a copy is meant.
- Nodes: `queue_free()`, and `is_instance_valid()` before using a stored reference that may be gone. After `await`, the node may have left the tree.
- Tweens: `create_tween()` on the node, so it dies with the node. Keep a reference and `kill()` the old one before starting another on the same property.
- `_process` for visuals, `_physics_process` for movement and rules. Multiply by `delta` once: `velocity` in `move_and_slide()` is already per second.
- Connect signals in code or in the scene, not both; double connections cause double effects.

## Finding your way in the game's code
If the LSP tool serves `.gd` files here, ask it for definitions, references and the symbols of a file before reading whole files; otherwise search. It knows the game's own code, `api.ps1` below knows the engine, and only the check script shows that it runs.
- It has no symbol search for the whole project: find the first place with a text search, then go on from there.
- Errors that arrive after an edit can be about older text. Compare with the saved file, and let `verify.ps1 -Mode Quick` decide. Don't change right code to silence one.
- No error doesn't mean right: it misses unknown methods on typed objects of your own. Classes of native extensions look unknown to it.
- It isn't there, or fails: work without it. `scripts/intelligence.ps1 -Mode Doctor -Project <dir>` says why; run Setup only when asked.

## Looking up the API
`pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/api.ps1"` answers from the installed Godot in about half a second. Use it for a signature you don't know well, for what may differ between
versions, and after an error that names a member. Not for calls you know. It is a reference: whether the code works, the check script shows.

| Question | Arguments |
| :- | :- |
| A method, property, enum or constant, also an inherited one | `-Class CharacterBody2D -Member move_and_slide` |
| A signal | `-Class Area2D -Signal body_entered` |
| What is the name? | `-Class RenderingServer -Search texture -Limit 5`, or `-Search` alone |
| A global function or annotation | `-Member lerp`, `-Member "@export_range"` |
| A whole class, notes and examples | `-Class Tween`, `-Detail` |

Exit code 3 means that there is no data that fits this Godot: run the command that the answer gives (once, a few seconds).
`UNKNOWN` means that Godot's class reference doesn't have the name. `UNKNOWN (inconclusive)`, in JSON `conclusive: false`, means that the data can't tell: don't conclude that the name doesn't exist and don't
write around it, but look in the official docs or try it in a small script. A property's default is that of the class you asked for. If the answer isn't enough, open the official page it links to, which is of the same version.

## Traps
- `godot --headless` exits 0 after parse and runtime errors. Read the output, or use the check script.
- A new `class_name` isn't visible to a headless run until `--import` has run.
- A `--script` run that hits an error before `quit()` never exits. Add `--quit-after <frames>` and a command timeout.
- With `--script`, autoload nodes aren't ready in `_initialize()`. `await process_frame` first.
- Headless input events have no effect. Test input by calling the handler, or in a window.
- `change_scene_to_file()` happens at the end of the frame. Await `scene_changed` before using the new scene.
- Physics bodies: don't set `position` each frame. Use velocity, or `reset_physics_interpolation()` after a teleport.
- `load()` on a `.tres` or `.tscn` can run embedded scripts, so never load one from `user://` or a download that isn't trusted.
- Moving or renaming files outside the editor: move the `.uid` and `.import` files with them.

## Upgrading from 4.7
Few breaks for 2D games. Check the page "Upgrading from Godot 4.7 to Godot 4.8" in the docs before upgrading a project, and commit first.
