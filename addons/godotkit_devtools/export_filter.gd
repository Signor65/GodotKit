@tool
extends EditorExportPlugin
## Keeps the tools out of release exports: their files, everything in res://devtools/, the autoload and the plugin entry.
## A debug export keeps them, unless its preset has the custom feature "no_devtools". Settings change in memory only, while exporting.

const DevFiles := preload("files.gd")
const AUTOLOAD := "autoload/GodotKitDevtools"
const PLUGINS := "editor_plugins/enabled"
const PLUGIN := "res://addons/godotkit_devtools/plugin.cfg"
const FOLDERS: Array[String] = ["res://addons/godotkit_devtools/", "res://devtools/"]

var _strip := false
var _kept := {}


## Plugins run in the order of their names, and once Godot's own "GDScript" has handled a script, skip() comes too late.
func _get_name() -> String:
	return "AAGodotKitDevtools"


func _export_begin(features: PackedStringArray, is_debug: bool, _path: String, _flags: int) -> void:
	_restore()  # an export that broke off may have left them out
	_strip = not is_debug or "no_devtools" in features
	if not _strip:
		add_file(DevFiles.BUILD, JSON.stringify(DevFiles.identify_code(), "\t").to_utf8_buffer(), false)
		return
	for key: String in [AUTOLOAD, PLUGINS]:
		if ProjectSettings.has_setting(key):
			_kept[key] = ProjectSettings.get_setting(key)
	ProjectSettings.set_setting(AUTOLOAD, null)
	var plugins := PackedStringArray(_kept.get(PLUGINS, []))
	while PLUGIN in plugins:
		plugins.remove_at(plugins.find(PLUGIN))
	ProjectSettings.set_setting(PLUGINS, plugins if plugins else null)
	print("GodotKit devtools: left out of this export")


func _export_file(path: String, _type: String, _features: PackedStringArray) -> void:
	if _strip and FOLDERS.any(func(folder: String) -> bool: return path.begins_with(folder)):
		skip()
	elif path == DevFiles.BUILD:  # an old one on disk; the fresh one was added above
		skip()


func _export_end() -> void:
	_restore()


func _restore() -> void:
	for key: String in _kept:
		ProjectSettings.set_setting(key, _kept[key])
	_kept.clear()
