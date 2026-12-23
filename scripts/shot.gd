extends SceneTree
## Renders a scene in a real window and saves PNGs at the chosen frames. Unlike --write-movie,
## the image follows --resolution, so it can check other aspect ratios.
##
##   godot --path <project> --resolution 540x1200 --fixed-fps 60 --script <abs path>/shot.gd -- \
##       --scene=res://main.tscn --frames=30,120 --out=C:/tmp/shot
##
## Writes C:/tmp/shot_30.png and C:/tmp/shot_120.png. Does not work with --headless.

var _scene := ""
var _frames: Array[int] = [30]
var _out := ""


func _initialize() -> void:
	_scene = ProjectSettings.get_setting("application/run/main_scene", "")
	for arg in OS.get_cmdline_user_args():
		var parts := arg.trim_prefix("--").split("=", true, 1)
		var value := parts[1] if parts.size() > 1 else ""
		match parts[0]:
			"scene": _scene = value
			"out": _out = value
			"frames":
				_frames.clear()
				for n in value.split(",", false):
					_frames.append(maxi(n.to_int(), 1))
				_frames.sort()
			_:
				_fail("Unknown argument: " + arg)
				return
	if DisplayServer.get_name() == "headless":
		_fail("Screenshots need a window. Remove --headless.")
		return
	if _out == "" or _frames.is_empty():
		_fail("Pass --out=<path prefix> and at least one frame.")
		return
	# Remove earlier images first, so a failed run can't leave an old one that looks new.
	DirAccess.make_dir_recursive_absolute(_out.get_base_dir())
	for target in _frames:
		DirAccess.remove_absolute("%s_%d.png" % [_out, target])
	await process_frame
	if change_scene_to_file(_scene) != OK:
		_fail("Could not load scene: " + _scene)
		return
	await scene_changed
	var frame := 0
	for target in _frames:
		while frame < target:
			await RenderingServer.frame_post_draw
			frame += 1
		var path := "%s_%d.png" % [_out, target]
		var image := root.get_texture().get_image()
		if image.save_png(path) != OK:
			_fail("Could not write " + path)
			return
		print("Saved %s (%dx%d)" % [path, image.get_width(), image.get_height()])
	quit()


func _fail(message: String) -> void:
	printerr("ERROR: ", message)
	quit(1)
