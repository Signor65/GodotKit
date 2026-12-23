extends SceneTree
## Compares an imported .glb with what the file itself holds: nodes, sizes, pivots, surfaces, materials and textures.
## With --scene, also checks that a wrapper scene still contains it. Used by asset.ps1 -Mode verify.
##
##   godot --headless --path <project> --script <abs path>/asset_check.gd -- --asset=res://a.glb [--scene=res://b.tscn]

const TEXTURES := {"baseColorTexture": BaseMaterial3D.TEXTURE_ALBEDO, "metallicRoughnessTexture": BaseMaterial3D.TEXTURE_ROUGHNESS, "normalTexture": BaseMaterial3D.TEXTURE_NORMAL, "emissiveTexture": BaseMaterial3D.TEXTURE_EMISSION}

var _doc := {}


func _initialize() -> void:
	await process_frame
	var asset := ""
	var scene := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--asset="):
			asset = arg.trim_prefix("--asset=")
		elif arg.begins_with("--scene="):
			scene = arg.trim_prefix("--scene=")
	_doc = _read_glb(asset)
	var packed := load(asset) as PackedScene
	if _doc.is_empty() or packed == null:
		_fail("%s could not be loaded" % asset)
		quit(1)
		return
	var imported := packed.instantiate()
	root.add_child(imported)
	_compare(imported)
	if scene != "":
		_check_wrapper(scene, asset, imported)
	quit()


func _compare(imported: Node) -> void:
	var total := AABB()
	var count := 0
	var triangles := 0
	for node: Dictionary in _doc.get("nodes", []):
		if not node.has("mesh"):
			continue
		var title: String = str(node.get("name", "")).validate_node_name()
		var hint := RegEx.create_from_string("(?i)[-_$](noimp|col|convcol|colonly|convcolonly|rigid|navmesh|occ|occonly|vehicle|wheel)$")
		if hint.search(title):
			print("NOTE %s: Godot reads the end of this name as an import instruction, so it isn't compared" % title)
			continue
		var found := imported.find_children(title, "MeshInstance3D", true, false)
		if imported is MeshInstance3D and imported.name == title:
			found.append(imported)
		if found.is_empty():
			_fail("mesh %s is in the file but not in the imported scene" % title)
			continue
		var made := found[0] as MeshInstance3D
		var mesh := made.mesh
		var primitives: Array = _doc.meshes[int(node.mesh)].primitives
		if mesh == null or mesh.get_surface_count() != primitives.size():
			_fail("%s has %d surfaces, the file has %d" % [title, mesh.get_surface_count() if mesh else 0, primitives.size()])
			continue
		var box := _box(primitives)
		var got := mesh.get_aabb()
		if got.size.length() <= 0.0 or not _near(got.size, box.size, box) or not _near(got.position, box.position, box):
			_fail("%s is %s in Godot and %s in the file. Is Root Scale in the import settings 1?" % [title, got, box])
		if node.has("translation") and not _near(made.position, _vector(node.translation), box):
			_fail("%s has its pivot at %s in Godot and at %s in the file" % [title, made.position, _vector(node.translation)])
		var drawn := 0
		for i in primitives.size():
			drawn += _triangles(mesh as ArrayMesh, i)
			_check_material(title, made.get_active_material(i), primitives[i])
		var place: Transform3D = made.transform
		var up := made.get_parent() as Node3D
		while up and up != imported:
			place = up.transform * place
			up = up.get_parent() as Node3D
		var world := place * got
		total = world if count == 0 else total.merge(world)
		count += 1
		triangles += drawn
		print("ASSET %s: %s m, pivot %s, %d surface(s), %d triangles" % [title, got.size.snappedf(0.001), made.position.snappedf(0.001), primitives.size(), drawn])
	if count == 0:
		_fail("there is no mesh in the file")
		return
	print("ASSET whole: %s m from %s, %d mesh(es), %d triangles" % [total.size.snappedf(0.001), total.position.snappedf(0.001), count, triangles])


func _check_material(title: String, material: Material, primitive: Dictionary) -> void:
	if not primitive.has("material"):
		return
	var wanted: Dictionary = _doc.materials[int(primitive.material)]
	var got := material as BaseMaterial3D
	if material is ShaderMaterial:
		print("NOTE %s uses a shader of the game instead of %s" % [title, wanted.get("name", "")])
		return
	if got == null:
		_fail("%s has no material, the file says %s" % [title, wanted.get("name", "")])
		return
	var slots: Dictionary = wanted.get("pbrMetallicRoughness", {}).merged(wanted)
	for key: String in TEXTURES:
		if slots.has(key):
			var texture := got.get_texture(TEXTURES[key])
			if texture == null or texture.get_width() <= 0:
				_fail("%s lost the %s of %s" % [title, key, wanted.get("name", "")])
			else:
				print("ASSET %s, %s: %dx%d %s" % [wanted.get("name", ""), key, texture.get_width(), texture.get_height(), texture.get_class()])


func _check_wrapper(scene: String, asset: String, imported: Node) -> void:
	var packed := load(scene) as PackedScene
	var wrapper := packed.instantiate() if packed else null
	if wrapper == null:
		_fail("%s could not be loaded" % scene)
		return
	root.add_child(wrapper)
	# A scene inherited from the import has it as its root. Otherwise it is one of the nodes inside.
	var base := packed.get_state().get_node_instance(0)
	var inside: Node = wrapper if base and base.resource_path == asset else null
	for node in wrapper.find_children("*", "", true, false):
		if inside == null and node.scene_file_path == asset:
			inside = node
	if inside == null:
		_fail("%s contains no instance of %s" % [scene, asset])
		return
	for node in imported.find_children("*", "Node3D", true, false):
		if not inside.has_node(imported.get_path_to(node)):
			_fail("%s has no %s" % [scene, imported.get_path_to(node)])
	print("ASSET %s still holds it, at %s" % [scene, wrapper.get_path_to(inside)])


func _triangles(mesh: ArrayMesh, surface: int) -> int:
	if mesh == null:
		return 0
	var indices := mesh.surface_get_array_index_len(surface)
	return (indices if indices > 0 else mesh.surface_get_array_len(surface)) / 3


func _box(primitives: Array) -> AABB:
	var box := AABB()
	for i in primitives.size():
		var points: Dictionary = _doc.accessors[int(primitives[i].attributes.POSITION)]
		var part := AABB(_vector(points.min), _vector(points.max) - _vector(points.min))
		box = part if i == 0 else box.merge(part)
	return box


func _near(a: Vector3, b: Vector3, box: AABB) -> bool:
	return a.distance_to(b) <= maxf(box.size.length() * 0.002, 0.00001)


func _vector(list: Array) -> Vector3:
	return Vector3(list[0], list[1], list[2])


func _read_glb(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() < 20 or file.get_32() != 0x46546C67:
		return {}
	file.seek(12)
	var length := file.get_32()
	file.seek(20)
	var doc: Variant = JSON.parse_string(file.get_buffer(length).get_string_from_utf8())
	return doc if doc is Dictionary else {}


func _fail(message: String) -> void:
	print("CHECK FAIL: ", message)
