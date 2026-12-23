extends "res://addons/gut/gut_cmdln.gd"
## Runs GUT unchanged, then writes down which engine errors its tests expected: GUT marks an error as handled when
## assert_push_error, assert_engine_error or get_errors() claimed it. verify.ps1 treats every other error as a failure,
## also those outside a test (autoloads, before_all, after_each), which GUT itself ignores.


func _finalize() -> void:
	var path := OS.get_environment("GODOTKIT_EXPECTED")
	var utils: Variant = load("res://addons/gut/utils.gd") if ResourceLoader.exists("res://addons/gut/utils.gd") else null
	if path == "" or utils == null:
		return
	var file := FileAccess.open(path, FileAccess.WRITE)
	for errors: Array in utils.get_error_tracker().errors.items.values():
		for error: Variant in errors:
			if error.handled:
				# The console shows the explanation, or the failed condition when there is none.
				file.store_line(str(error.rationale if error.rationale != "" else error.code).get_slice("\n", 0))
