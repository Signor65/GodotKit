extends SceneTree
## Loads every script, scene and resource in the project so parse errors surface even in files
## the main scene never touches. Used by check.ps1. Skips addons/ and folders with a .gdignore.

const EXTENSIONS: Array[String] = ["gd", "tscn", "tres", "gdshader"]

var _loaded := 0


func _initialize() -> void:
	# Autoloads are added after _initialize, so wait a frame before loading scripts that use them.
	await process_frame
	_scan("res://")
	print("Loaded %d files" % _loaded)
	quit()


func _scan(dir: String) -> void:
	if FileAccess.file_exists(dir.path_join(".gdignore")):
		return
	for file in DirAccess.get_files_at(dir):
		if file.get_extension() in EXTENSIONS:
			var path := dir.path_join(file)
			_loaded += 1
			if ResourceLoader.load(path) == null:
				print("CHECK FAIL: could not load ", path)
	for sub in DirAccess.get_directories_at(dir):
		if sub.begins_with(".") or (dir == "res://" and sub in ["addons", "android"]):
			continue
		_scan(dir.path_join(sub))
