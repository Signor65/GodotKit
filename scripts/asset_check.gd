extends SceneTree
## Compares an imported .glb with what the file itself holds: every node's place in the tree, position, rotation and scale, and
## every mesh's size, surfaces, triangles, materials and textures. With --scene, also checks that a wrapper scene still fits it.
## Used by asset.ps1 -Mode verify. By itself it needs an imported project, and exits 0 only if everything agrees.
##
##   godot --headless --path <project> --script <abs path>/asset_check.gd -- --asset=res://a.glb [--scene=res://b.tscn]
##
## Settings from the Import dock that it accounts for: Root Scale, skipped nodes, external or extracted materials, name suffixes.

const TEXTURES := {"baseColorTexture": BaseMaterial3D.TEXTURE_ALBEDO, "metallicRoughnessTexture": BaseMaterial3D.TEXTURE_ROUGHNESS, "normalTexture": BaseMaterial3D.TEXTURE_NORMAL, "emissiveTexture": BaseMaterial3D.TEXTURE_EMISSION}

var _doc := {}
var _state := GLTFState.new()
var _settings := ConfigFile.new()
var _scale := 1.0
var _imported: Node
var _by_name := {}
var _hint := RegEx.create_from_string("(?i)[-_$](noimp|col|convcol|colonly|convcolonly|rigid|navmesh|occ|occonly|vehicle|wheel)(?=[_\\d]*$)")
var _material_hint := RegEx.create_from_string("(?i)[-_$](alpha|vcol)(?=[_\\d]*$)")
var _total := AABB()
var _meshes := 0
var _triangles := 0
var _notes := {}
var _failed := false


## A script error only ends the function it happens in, and the rest would go on as if all were well. So any error counts.
class Errors extends Logger:
	var seen := false

	func _log_error(_function: String, _file: String, _line: int, _code: String, _rationale: String, _editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		seen = seen or error_type != ERROR_TYPE_WARNING


func _initialize() -> void:
	var errors := Errors.new()
	OS.add_logger(errors)
	await process_frame
	var asset := ""
	var scene := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--asset="):
			asset = arg.trim_prefix("--asset=")
		elif arg.begins_with("--scene="):
			scene = arg.trim_prefix("--scene=")
	_check(asset, scene)
	quit(1 if _failed or errors.seen else 0)


func _check(asset: String, scene: String) -> void:
	var packed := load(asset) as PackedScene if asset != "" else null
	# Godot's own reader, for the names: it cleans them and numbers equal ones, in the whole file
	_state.set_handle_binary_image(GLTFState.HANDLE_BINARY_DISCARD_TEXTURES)
	_doc = _read_glb(asset)
	if packed == null or _doc.is_empty() or GLTFDocument.new().append_from_file(asset, _state) != OK:
		_fail("%s could not be loaded" % asset)
		return
	_settings.load(asset + ".import")
	_scale = _setting("nodes/root_scale", 1.0)
	if _scale != 1.0:
		_note("Root Scale is %s in the import settings, so everything is %s times the file's size" % [_scale, _scale])
	if _setting("import_script/path", "") != "":
		_note("the import script %s can change anything: a difference below may be its work" % _setting("import_script/path", ""))
	_imported = packed.instantiate()
	root.add_child(_imported)
	for node in _imported.find_children("*", "", true, false):
		if not _by_name.has(node.name):
			_by_name[node.name] = node
	for index in _state.root_nodes:
		_visit(index, _imported, "", false)
	if _meshes > 0:
		print("ASSET whole: %s m from %s, %d mesh(es), %d triangles" % [_total.size.snappedf(0.001), _total.position.snappedf(0.001), _meshes, _triangles])
	elif not _doc.has("meshes"):
		_fail("there is no mesh in the file")
	if scene != "":
		_check_wrapper(scene, asset)


## One node of the file and everything below it. In a rig Godot adds nodes of its own, so there it only looks for the name.
func _visit(index: int, above: Node, folder: String, in_rig: bool) -> void:
	var node: Dictionary = _doc.nodes[index]
	var info: GLTFNode = _state.get_nodes()[index]
	var title := info.resource_name
	var path := folder + title
	var rigged := in_rig or info.skeleton >= 0 or node.has("skin")
	var found: Node = _by_name.get(StringName(title)) if rigged else above.get_node_or_null(NodePath(title))
	if folder == "" and "GODOT_single_root" in _doc.get("extensionsUsed", []):
		found = _imported
	var hint := _hint.search(title)
	if found == null and hint:
		_note("%s: Godot reads the end of this name as an import instruction, so it isn't compared" % path)
		title = _hint.sub(title, "")
		found = above.get_node_or_null(NodePath(title))
		if hint.get_string(1).to_lower() == "noimp" or found == null:
			return
	elif found == null and info.skeleton >= 0:
		var skeletons := _imported.find_children("*", "Skeleton3D", true, false)
		if not skeletons.any(func(s: Skeleton3D) -> bool: return s.find_bone(title) >= 0):
			_fail("bone %s is in the file but in no imported skeleton" % path)
	elif found == null:
		if _setting("_subresources", {}).get("nodes", {}).get("PATH:" + path, {}).get("import/skip_import", false):
			_note("%s is skipped by the import settings" % path)
		else:
			_fail("%s is in the file but not in the imported scene%s" % [path, ", where %s is" % _imported.get_path_to(_by_name[StringName(title)]) if _by_name.has(StringName(title)) else ""])
		return
	else:
		if rigged:
			_note("%s belongs to a rig, so where it is isn't compared" % path)
		elif found is Node3D and (found != _imported or _scale == 1.0):
			_check_place(path, (found as Node3D).transform, _local(node))
		if node.has("mesh"):
			_check_mesh(path, found as MeshInstance3D, _doc.meshes[int(node.mesh)].primitives)
	for child: int in node.get("children", []):
		_visit(child, found, folder + title + "/", rigged)


func _check_place(path: String, got: Transform3D, wanted: Transform3D) -> void:
	if _setting("nodes/apply_root_scale", true):
		wanted.origin *= _scale
	if got.origin.distance_to(wanted.origin) > 0.000001 + wanted.origin.length() * 0.0001:
		_fail("%s has its pivot at %s in Godot and at %s in the file" % [path, got.origin, wanted.origin])
	for axis in 3:
		if got.basis[axis].distance_to(wanted.basis[axis]) > 0.000001 + wanted.basis[axis].length() * 0.001:
			_fail("%s is turned %s and scaled %s in Godot, and turned %s and scaled %s in the file" % [path, _degrees(got.basis), got.basis.get_scale().snappedf(0.001), _degrees(wanted.basis), wanted.basis.get_scale().snappedf(0.001)])
			return


func _check_mesh(path: String, made: MeshInstance3D, primitives: Array) -> void:
	_meshes += 1
	var mesh := made.mesh as ArrayMesh if made else null
	if mesh == null or mesh.get_surface_count() != primitives.size():
		_fail("%s has %d surfaces, the file has %d" % [path, mesh.get_surface_count() if mesh else 0, primitives.size()])
		return
	var box := AABB()
	var drawn := 0
	for i in primitives.size():
		var points: Dictionary = _doc.accessors[int(primitives[i].attributes.POSITION)]
		var part := AABB(_vector(points.min), _vector(points.max) - _vector(points.min))
		box = part if i == 0 else box.merge(part)
		var corners := int(_doc.accessors[int(primitives[i].indices)].count if primitives[i].has("indices") else points.count)
		var wanted := _to_triangles(int(primitives[i].get("mode", 4)), corners)
		var length := mesh.surface_get_array_index_len(i)
		var got := _to_triangles(mesh.surface_get_primitive_type(i) + (1 if mesh.surface_get_primitive_type(i) >= Mesh.PRIMITIVE_TRIANGLES else 0), length if length > 0 else mesh.surface_get_array_len(i))
		if got != wanted:
			_fail("%s, surface %d has %d triangles in Godot and %d in the file" % [path, i, got, wanted])
		drawn += got
		_check_material(path, i, made.get_active_material(i), primitives[i])
	if _setting("nodes/apply_root_scale", true):
		box = AABB(box.position * _scale, box.size * _scale)
	var seen := mesh.get_aabb()
	var slack := maxf(box.size.length() * 0.002, 0.00001)
	if seen.size.length() <= 0.0 or seen.size.distance_to(box.size) > slack or seen.position.distance_to(box.position) > slack:
		_fail("%s is %s in Godot and %s in the file" % [path, seen, box])
	var world := made.global_transform * seen
	_total = world if _meshes == 1 else _total.merge(world)
	_triangles += drawn
	var turned := "" if made.basis.is_equal_approx(Basis.IDENTITY) else ", turned %s and scaled %s" % [_degrees(made.basis), made.basis.get_scale().snappedf(0.001)]
	print("ASSET %s: %s m, pivot %s%s, %d surface(s), %d triangles" % [path, seen.size.snappedf(0.001), made.position.snappedf(0.001), turned, primitives.size(), drawn])


func _check_material(path: String, surface: int, material: Material, primitive: Dictionary) -> void:
	if not primitive.has("material"):
		return
	var wanted: Dictionary = _doc.materials[int(primitive.material)]
	var title: String = wanted.get("name", "")
	if material and (material is ShaderMaterial or material.resource_path.get_extension() in ["tres", "res", "material"]):
		_note("%s uses the game's own %s instead of %s" % [path, material.resource_path if material.resource_path else "shader", title])
		return
	var got := material as BaseMaterial3D
	if got == null:
		_fail("%s, surface %d has no material, the file says %s" % [path, surface, title])
		return
	if title != "" and got.resource_name not in [title, _material_hint.sub(title, "")]:
		_fail("%s, surface %d has the material %s, the file says %s" % [path, surface, got.resource_name if got.resource_name else "without a name", title])
		return
	var slots: Dictionary = wanted.get("pbrMetallicRoughness", {}).merged(wanted)
	for key: String in TEXTURES:
		if slots.has(key):
			var texture := got.get_texture(TEXTURES[key])
			if texture == null or texture.get_width() <= 0:
				_fail("%s lost the %s of %s" % [path, key, title])
			else:
				print("ASSET %s, %s: %dx%d %s" % [title, key, texture.get_width(), texture.get_height(), texture.get_class()])


func _check_wrapper(scene: String, asset: String) -> void:
	var packed := load(scene) as PackedScene
	var wrapper := packed.instantiate() if packed else null
	if wrapper == null:
		_fail("%s could not be loaded" % scene)
		return
	root.add_child(wrapper)
	# What the scene file changes, and Godot could not find any more
	var saved := packed.get_state()
	for i in saved.get_node_count():
		if not wrapper.has_node(saved.get_node_path(i)):
			_fail("%s refers to %s, which is gone" % [scene, saved.get_node_path(i)])
	# A scene inherited from the import has it as its root. Otherwise it is one of the nodes inside.
	var base := saved.get_node_instance(0)
	var inside: Node = wrapper if base and base.resource_path == asset else null
	for node in wrapper.find_children("*", "", true, false):
		if inside == null and node.scene_file_path == asset:
			inside = node
	if inside == null:
		_fail("%s contains no instance of %s" % [scene, asset])
		return
	for node in _imported.find_children("*", "Node3D", true, false):
		if not inside.has_node(_imported.get_path_to(node)):
			_fail("%s has no %s" % [scene, _imported.get_path_to(node)])
	print("ASSET %s still holds it, at %s" % [scene, wrapper.get_path_to(inside)])


func _setting(key: String, otherwise: Variant) -> Variant:
	return _settings.get_value("params", key, otherwise)


func _local(node: Dictionary) -> Transform3D:
	if node.has("matrix"):
		var m: Array = node.matrix
		return Transform3D(Vector3(m[0], m[1], m[2]), Vector3(m[4], m[5], m[6]), Vector3(m[8], m[9], m[10]), Vector3(m[12], m[13], m[14]))
	var q: Array = node.get("rotation", [0.0, 0.0, 0.0, 1.0])
	var turn := Basis(Quaternion(q[0], q[1], q[2], q[3]).normalized())
	return Transform3D(turn * Basis.from_scale(_vector(node.get("scale", [1.0, 1.0, 1.0]))), _vector(node.get("translation", [0.0, 0.0, 0.0])))


## Modes as in glTF: 4 is triangles, 5 a strip. Points and lines have none.
func _to_triangles(mode: int, corners: int) -> int:
	return corners / 3 if mode == 4 else maxi(corners - 2, 0) if mode == 5 else 0


func _degrees(basis: Basis) -> Vector3:
	return (basis.get_euler() * 180.0 / PI).snappedf(0.1)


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


func _note(message: String) -> void:
	if not _notes.has(message):
		_notes[message] = true
		print("NOTE ", message)


func _fail(message: String) -> void:
	_failed = true
	print("CHECK FAIL: ", message)
