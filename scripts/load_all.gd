extends SceneTree
## Loads every script, scene and resource in the project so parse errors surface even in files
## the main scene never touches. Used by check.ps1. Skips addons/ and folders with a .gdignore.

const EXTENSIONS: Array[String] = ["gd", "tscn", "tres", "gdshader"]

var _loaded := 0
var _shaders := false


func _initialize() -> void:
	# Autoloads are added after _initialize, so wait a frame before loading scripts that use them.
	await process_frame
	# With --shaders, in a window: only shaders, each on a material and drawn, so the renderer compiles them.
	_shaders = "--shaders" in OS.get_cmdline_user_args()
	_scan("res://")
	if _shaders:
		for i in 5:
			await process_frame
	print("Loaded %d files" % _loaded)
	quit()


func _scan(dir: String) -> void:
	if FileAccess.file_exists(dir.path_join(".gdignore")):
		return
	for file in DirAccess.get_files_at(dir):
		if file.get_extension() == "gdshader" if _shaders else file.get_extension() in EXTENSIONS:
			var path := dir.path_join(file)
			_loaded += 1
			var resource := ResourceLoader.load(path)
			if resource == null:
				print("CHECK FAIL: could not load ", path)
			elif _shaders:
				_draw(resource as Shader)
	for sub in DirAccess.get_directories_at(dir):
		if sub.begins_with(".") or (dir == "res://" and sub in ["addons", "android"]):
			continue
		_scan(dir.path_join(sub))


func _draw(shader: Shader) -> void:
	var material := ShaderMaterial.new()
	material.shader = shader
	if shader.get_mode() == Shader.MODE_CANVAS_ITEM:
		var rect := ColorRect.new()
		rect.size = Vector2(8, 8)
		rect.material = material
		root.add_child(rect)
	elif shader.get_mode() == Shader.MODE_SPATIAL:
		if root.get_camera_3d() == null:
			root.add_child(Camera3D.new())
		var mesh := MeshInstance3D.new()
		mesh.mesh = QuadMesh.new()
		mesh.material_override = material
		mesh.position.z = -2.0
		root.add_child(mesh)
	elif shader.get_mode() == Shader.MODE_PARTICLES:
		var particles := GPUParticles2D.new()
		particles.process_material = material
		root.add_child(particles)
	else:
		print("Not compiled (sky or fog shader): ", shader.resource_path)
