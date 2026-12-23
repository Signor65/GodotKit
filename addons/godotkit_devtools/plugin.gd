@tool
extends EditorPlugin
## Only adds the export filter. The tools themselves are an autoload in project.godot, written by devtools.ps1.

const DevExportFilter := preload("export_filter.gd")

var _filter: EditorExportPlugin


func _enter_tree() -> void:
	_filter = DevExportFilter.new()
	add_export_plugin(_filter)


func _exit_tree() -> void:
	remove_export_plugin(_filter)
