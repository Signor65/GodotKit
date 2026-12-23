# New Godot project

Ask only for what can't be defaulted: name, orientation, and whether it needs 3D. Then copy `${CLAUDE_PLUGIN_ROOT}/templates/game-project` (a complete portrait starter: rename `gitignore.txt` to
`.gitignore`, replace `<Game name>` and `com.example.game`) and `templates/tests/harness.gd` into `test/`. Never overwrite existing files. The settings that matter:

```ini
config_version=5

[application]

config/name="<Name>"
run/main_scene="res://main.tscn"
config/features=PackedStringArray("4.8", "Mobile")

[display]

window/size/viewport_width=720
window/size/viewport_height=1280
window/stretch/mode="canvas_items"
window/stretch/aspect="expand"
window/handheld/orientation=1

[rendering]

renderer/rendering_method="mobile"
textures/vram_compression/import_etc2_astc=true
```

- `orientation=1` is portrait. The setting doesn't swap width and height, so set those too.
- Android export refuses to run without `import_etc2_astc`, and logs an error until `config/icon` points to an image.
- **Renderer**: Mobile (Vulkan) for current phones, Compatibility (OpenGL) for older phones or the widest reach.
  Simple 2D runs well on either. Changing later is possible, but recheck shaders and glow.
- **Pixel art**: `rendering/textures/canvas_textures/default_texture_filter=0`, a low base resolution, and
  `window/stretch/scale_mode="integer"` if uneven pixels show.
- Desktop testing with a finger-style game: use the mouse. `emulate_mouse_from_touch` is on by default, so mouse code
  also works on the phone.

Layout: keep each scene next to its script, grouped by feature (`player/`, `board/`, `ui/`). Add folders when there are files
for them, not before.

`.gitignore`: `.godot/`, `/android/`, `/builds/`, `*.keystore`, `*.jks`. Commit `*.import` and `*.uid` files. Commit `export_presets.cfg`
too: Godot 4 keeps passwords in `.godot/export_credentials.cfg`, which is ignored.

The rest of the setup (plugin, editor connection) is in `${CLAUDE_PLUGIN_ROOT}/README.md`, "Start a new game". Finish by running the check. `git init` only if asked.
