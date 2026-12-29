# New Godot project

Ask only for what can't be defaulted: the name, **what it is made for** (Windows or Android; if both, which one first) and whether it is 2D or 3D. For Android also the package name and the orientation. The platform is never guessed: it decides controls, layout, renderer and builds. Then, for a new or empty folder:

```
pwsh -NoProfile -File "<kit>/scripts/new-game.ps1" -Project <dir> -Platform Windows -Dimension 3D
pwsh -NoProfile -File "<kit>/scripts/new-game.ps1" -Project <dir> -Platform Android -Dimension 2D -Orientation Portrait -PackageId <com.x.y>
pwsh -NoProfile -File "<kit>/scripts/new-game.ps1" -Project <dir> -Platform Windows -Targets Windows,Android -Dimension 2D -PackageId <com.x.y>
```
It refuses a folder with files in it. An existing game gets what is missing, and nothing overwritten, from `<kit>/scripts/adopt.ps1 -Project <dir>`, which first only shows it. Add `-Git`, `-Plugin` (Claude Code) or `-Codex` only if asked. `-Editor` is for the user
to run in a normal terminal.

What it sets, and why:
| | Windows | Android |
| :- | :- | :- |
| Base size | 1920x1080 in a window of 1280x720 | 720x1280 portrait, 1280x720 landscape |
| Renderer | 3D: Forward+. 2D: Compatibility, which runs on nearly any PC and starts fast | Mobile (Vulkan). Compatibility for older phones or the widest reach |
| Stretch | `canvas_items`, `expand` | the same |
| Textures | S3TC and BPTC | also `import_etc2_astc=true`, without which the Android export refuses to run |

- The platforms are written down in `.gamekit.json`, renderer, window and orientation only in `project.godot`, the package name only in `export_presets.cfg`. A setting has one place.
- Changing the renderer later is possible, but recheck shaders, lights and glow.
- `window/handheld/orientation=1` is portrait. The setting doesn't swap width and height, so set those too.
- **Extra screen area**: with `expand`, a screen of another shape shows more than the design size, added at the right or bottom of the 2D world. Decide what goes there. UI: Controls anchored in a full-rect
  Control under a `CanvasLayer`. World: a `Camera2D` at the centre of the design size splits the extra evenly on both sides. Check with `shot.ps1 -Size` in the shapes that `ui-desktop.md` or `ui-mobile.md` (skill `game-polish`) names.
- **3D**: the starter's `Camera3D` keeps its vertical angle, so wider screens show more at the sides. For Android, one directional light with a short shadow distance and opaque materials are a safe start.
- **Pixel art**: `rendering/textures/canvas_textures/default_texture_filter=0`, a low base resolution, and
  `window/stretch/scale_mode="integer"` if uneven pixels show.
- Trying a touch game on this PC: use the mouse. `emulate_mouse_from_touch` is on by default, so mouse code also works on the phone. It doesn't make a PC game's controls work on a phone.

Layout: keep each scene next to its script, grouped by feature (`player/`, `board/`, `ui/`). Add folders when there are files
for them, not before.

`.gitignore`: `.godot/`, `/android/`, `/builds/`, `*.keystore`, `*.jks`. Commit `*.import` and `*.uid` files. Commit `export_presets.cfg`
too: Godot 4 keeps passwords in `.godot/export_credentials.cfg`, which is ignored.

Finish with `verify.ps1 -Mode Full`; `NONE` for tests is right in a new game.
