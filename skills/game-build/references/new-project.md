# New Godot project

Ask only for what can't be defaulted: name, Android package name, orientation, and whether it needs 3D. Then, for a new or empty folder:
```
pwsh -NoProfile -File "${CLAUDE_PLUGIN_ROOT}/scripts/new-game.ps1" -Project <dir> -Name "<Name>" -PackageId <com.x.y> -Template 2d-portrait|2d-landscape|3d-mobile
```
It refuses a folder with files in it. There, add only what is missing from `${CLAUDE_PLUGIN_ROOT}/templates/game-project` and never overwrite. Add `-Git` or `-Plugin` only if asked. `-Editor` is for the user
to run in a normal terminal. The settings that matter (portrait shown; landscape is 1280x720 with `orientation=0`):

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
- **Extra screen area**: with `expand`, a longer phone or a tablet shows more than the design size, added at the right or bottom of the 2D world. Decide what goes there. UI: Controls anchored in a full-rect
  Control under a `CanvasLayer`. World: a `Camera2D` at the centre of the design size splits the extra evenly on both sides. Check with `shot.gd` at 9:16, 9:20 and 3:4. Desktop pictures don't show camera cutouts.
- **3D**: the starter's `Camera3D` keeps its vertical angle, so wider screens show more at the sides. One directional light with a short shadow distance and opaque materials are a safe start on phones.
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

Finish with `verify.ps1 -Mode Full`; `NONE` for tests is right in a new game.
