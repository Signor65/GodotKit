"""Runs inside Blender, started by scripts/asset.ps1:  blender ... --python run_asset.py -- job.json

Loads one source, checks it, and writes into the run folder: model.blend, model.glb, sheet.png or sprite.png, and
report.json last. asset.ps1 trusts nothing without report.json, and is the only one that copies anything into a game.

Sources: a generator (.py with PARAMS and build(p) returning the objects to export), an artist's .blend (opened, and at once
saved as a working copy in the run folder; the original is never saved), or a finished .glb (looked at only).
Mode promote is the exception: it writes a new .blend next to the place that asset.ps1 then gives it.
"""
import hashlib
import importlib.util
import json
import math
import os
import re
import struct
import sys
import zlib
from typing import Any

import bmesh
import bpy
import numpy as np  # pyright: ignore[reportMissingImports]  # comes with Blender
from mathutils import Vector

sys.dont_write_bytecode = True  # no __pycache__ next to the user's generator
MESHLIKE = {"MESH", "CURVE", "SURFACE", "FONT", "META"}
# Nodes the glTF exporter can follow from a Principled BSDF input to a texture, colour or number.
EXPORTABLE = {"TEX_IMAGE", "NORMAL_MAP", "SEPARATE_COLOR", "SEPRGB", "COMBINE_COLOR", "UVMAP", "MAPPING", "TEX_COORD",
              "VERTEX_COLOR", "ATTRIBUTE", "MIX", "MIX_RGB", "MATH", "RGB", "VALUE", "REROUTE"}
BUILT_IN = bpy.utils.resource_path("LOCAL")  # Blender's own folder: brushes and the like
BLANK = "0" * 64  # where a file's fingerprint goes
CHANNELS = {"Base Color": True, "Emission Color": True, "Metallic": False, "Roughness": False, "Alpha": None, "Normal": False}
# Ends of node names that Godot's importer acts on, and then takes off the name
HINT = re.compile(r"[-_$](noimp|col|convcol|colonly|convcolonly|rigid|navmesh|occ|occonly|vehicle|wheel)(?=[_\d]*$)", re.IGNORECASE)
VIEW = {"pitch": 35.0, "yaw": 30.0, "fov": 40.0, "pixels": 160}

report: dict[str, Any] = {"problems": [], "warnings": [], "notes": []}


def problem(text): report["problems"].append(text)
def warn(text): report["warnings"].append(text)
def godot(v): return [round(c, 4) + 0.0 for c in (v.x, v.z, -v.y)]  # Blender's Z up to glTF's and Godot's Y up


def typed(text, like, name):
    """A value from the command line, read as the same type as the default it replaces."""
    try:
        if isinstance(like, bool):
            return {"true": True, "1": True, "false": False, "0": False}[text.lower()]
        value = type(like)(text)
        if isinstance(value, float) and not math.isfinite(value):
            raise ValueError
        return value
    except (KeyError, ValueError):
        raise SystemExit(f"ASSET ERROR: {name}={text} is not a {type(like).__name__}")


def override(defaults, given, what):
    unknown = [k for k in given if k not in defaults]
    if unknown:
        raise SystemExit(f"ASSET ERROR: no {what} called {', '.join(unknown)}. There is: {', '.join(defaults) or 'none'}")
    return {**defaults, **{k: typed(v, defaults[k], k) for k, v in given.items()}}


# --- Sources ---------------------------------------------------------------------------------------------------------

def load_generator(job):
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob)
    sys.path.insert(0, os.path.dirname(job["source"]))
    spec = importlib.util.spec_from_file_location("asset_source", job["source"])
    if not spec or not spec.loader:
        raise SystemExit("ASSET ERROR: Python can't load this file as a generator")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    if not callable(getattr(module, "build", None)):
        raise SystemExit("ASSET ERROR: the generator has no build(p) function that returns the objects to export")
    params = override(dict(getattr(module, "PARAMS", {})), job["set"], "parameter")
    objects = [ob for ob in (module.build(params) or []) if ob]
    if not objects:
        raise SystemExit("ASSET ERROR: build(p) returned no objects")
    report["params"] = params
    bpy.context.view_layer.update()
    left = [ob.name for ob in bpy.context.scene.objects if ob not in objects and ob.type in MESHLIKE]
    if left:
        report["notes"].append("built but not exported: " + ", ".join(left[:8]))
    return objects, dict(getattr(module, "VIEW", {})), dict(getattr(module, "LIMITS", {}))


def load_blend(job):
    bpy.ops.wm.open_mainfile(filepath=job["source"], load_ui=False, use_scripts=False)
    # From here on the open file is the copy. relative_remap keeps textures and libraries next to the original working.
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(job["run"], "model.blend"), relative_remap=True)
    scene = bpy.context.scene
    names = [c.name for c in scene.collection.children_recursive]
    wanted = job["collection"] or ("Asset" if "Asset" in names else "")
    if wanted and wanted not in names:
        raise SystemExit(f"ASSET ERROR: no collection '{wanted}' in the scene. There is: {', '.join(names) or 'none'}")
    if not wanted and job["target"]:
        raise SystemExit("ASSET ERROR: say what belongs to the asset: put it in a collection called Asset, or pass -Collection. "
                         f"There is: {', '.join(names) or 'none'}")
    pool = bpy.data.collections[wanted].all_objects if wanted else scene.objects
    objects = [ob for ob in pool if ob.type in MESHLIKE | {"EMPTY", "ARMATURE"} and not ob.hide_render]
    left = [ob.name for ob in pool if ob not in objects]
    if left:
        report["notes"].append("left out (camera, light or hidden in renders): " + ", ".join(left[:8]))
    for ob in objects:
        if ob.name not in bpy.context.view_layer.objects:
            raise SystemExit(f"ASSET ERROR: {ob.name} is in a collection that is switched off in the view layer")
        ob.hide_viewport = False
        ob.hide_set(False)
    if not math.isclose(scene.unit_settings.scale_length, 1.0):
        warn(f"the scene's unit scale is {scene.unit_settings.scale_length:g}; the exporter writes 1 Blender unit as 1 metre anyway")
    return objects, {}, {}


def promote(job):
    """An editable .blend outside the run folders. job["target"] is a new file in the folder where it is going to stay, because
    relative links are kept relative to that folder."""
    generated = report["kind"] == "generated"
    if generated:
        gather(load_generator(job)[0])
    else:
        bpy.ops.wm.open_mainfile(filepath=job["source"], load_ui=False, use_scripts=False)
        if job["temporary"] and "Asset" not in bpy.data.collections:
            report["notes"].append("there is no collection called Asset, so export needs -Collection")
    for image in bpy.data.images:
        # Painted or made by a script, or saved in a run folder: such a picture would be lost, so it goes into the .blend
        doomed = image.filepath and job["temporary"] and inside(bpy.path.abspath(image.filepath), job["temporary"])
        if not image.library and not image.packed_file and (image.is_dirty or doomed) and image.type not in {"RENDER_RESULT", "COMPOSITING"}:
            image.pack()
            report["notes"].append(f"the picture {image.name} is now inside the .blend")
    before = links()
    bpy.ops.wm.save_as_mainfile(filepath=job["target"], relative_remap=True)
    if generated and before:
        bpy.ops.file.make_paths_relative()  # an artist's absolute links stay as they are
        bpy.ops.wm.save_mainfile()
    if links() != before:
        problem("saving it in another folder changed where its links point")
    full = {os.path.basename(p) for p in bpy.utils.blend_paths(absolute=False, packed=True) if not p.startswith("//") and not inside(p, BUILT_IN)}
    if full:
        report["notes"].append(f"links with a full path, which break when that folder moves: {', '.join(sorted(full))}")
    for path in sorted(before):
        if not os.path.exists(path):
            warn(f"it links to {path}, which isn't there")
        elif job["temporary"] and inside(path, job["temporary"]):
            warn(f"it links to {path}, which is in a run folder and will be deleted. Save that file elsewhere")
    report["links"] = len(before)
    report["objects"] = sorted(ob.name for ob in (bpy.data.collections["Asset"].all_objects if "Asset" in bpy.data.collections else bpy.context.scene.objects))


def inside(path, folder):
    return (os.path.normcase(os.path.realpath(path)) + os.sep).startswith(os.path.normcase(os.path.realpath(folder)) + os.sep)


def links():
    """Every file that this .blend needs, apart from Blender's own."""
    return {os.path.normcase(os.path.normpath(p)) for p in bpy.utils.blend_paths(absolute=True, packed=True) if not inside(p, BUILT_IN)}


def gather(objects):
    """Puts what a generator returned into a collection called Asset, which is where export looks in a .blend."""
    asset = bpy.data.collections.get("Asset") or bpy.data.collections.new("Asset")
    root = bpy.context.scene.collection
    if asset not in root.children_recursive:
        root.children.link(asset)
    for ob in objects:
        if ob.name not in asset.all_objects:
            asset.objects.link(ob)
        if ob.name in root.objects:
            root.objects.unlink(ob)


def load_glb(job):
    for ob in list(bpy.data.objects):
        bpy.data.objects.remove(ob)
    bpy.ops.import_scene.gltf(filepath=job["source"])
    return [ob for ob in bpy.context.scene.objects if ob.type in MESHLIKE | {"EMPTY", "ARMATURE"}], {}, {}


def one_detail_level(objects, rendered):
    """Blender keeps two sets of modifier settings: the exporter and the measurements use the viewport's, pictures the render's.
    Use one for both, so that the contact sheet shows what is exported. A sprite is a picture, so there the render's count."""
    differ = []
    for ob in objects:
        for m in ob.modifiers:
            pairs = [("show_viewport", "show_render")] + ([("levels", "render_levels")] if hasattr(m, "render_levels") else [])
            for viewport, render in pairs:
                if getattr(m, viewport) != getattr(m, render):
                    differ.append(f"{ob.name} ({m.name})")
                    keep, change = (render, viewport) if rendered else (viewport, render)
                    setattr(m, change, getattr(m, keep))
    if differ and not rendered:
        warn(f"different modifier settings for viewport and render in {', '.join(dict.fromkeys(differ))}. The export and the pictures use the viewport's; set both the same")
    if bpy.context.scene.render.use_simplify:
        bpy.context.scene.render.use_simplify = False
        report["notes"].append("the scene's Simplify setting is ignored")


# --- Checks ----------------------------------------------------------------------------------------------------------

def check_geometry(ob, deps, pixels_per_metre):
    """Counts for one object, after modifiers. ob["closed"] = True says it is a solid: then holes and flipped faces are
    problems. Without it they are only mentioned, because planes, leaves and open shells are fine as they are."""
    evaluated = ob.evaluated_get(deps)
    mesh = evaluated.to_mesh()
    try:
        if mesh is None or not mesh.polygons:
            (problem if ob.type == "MESH" else warn)(f"{ob.name} has no faces")
            return None
        points = np.empty(len(mesh.vertices) * 3, dtype=np.float32)
        mesh.vertices.foreach_get("co", points)
        if not np.isfinite(points).all():
            problem(f"{ob.name} has vertices that are not finite numbers")
            return None
        matrix = evaluated.matrix_world.copy()
        world = points.reshape(-1, 3).astype(np.float64) @ np.array(matrix.to_3x3()).T + np.array(matrix.translation)
        low, high = Vector(world.min(axis=0)), Vector(world.max(axis=0))
        size = max((high - low).length, 1e-9)

        mesh.calc_loop_triangles()
        corners = np.empty(len(mesh.loop_triangles) * 3, dtype=np.int32)
        mesh.loop_triangles.foreach_get("vertices", corners)
        a, b, c = (world[corners.reshape(-1, 3)[:, i]] for i in range(3))
        areas = np.linalg.norm(np.cross(b - a, c - a), axis=1) / 2
        slots = {p.material_index for p in mesh.polygons}
        materials = [mesh.materials[i] if i < len(mesh.materials) else None for i in sorted(slots)]

        bm = bmesh.new()
        bm.from_mesh(mesh)
        vertices, faces = len(bm.verts), len(bm.faces)
        # Same place counts as same vertex, also where the mesh was never merged. Merging drops faces that become identical,
        # so those are counted first.
        same = bmesh.ops.find_doubles(bm, verts=bm.verts, dist=size * 1e-5)["targetmap"]
        distinct = len({frozenset(same.get(v, v) for v in f.verts) for f in bm.faces})
        bmesh.ops.weld_verts(bm, targetmap=same)
        counts = {
            "degenerate faces": int((areas < (size * 1e-5) ** 2).sum()),
            "duplicate faces": faces - distinct,
            "open edges": sum(len(e.link_faces) == 1 for e in bm.edges),
            "edges shared by 3 or more faces": sum(len(e.link_faces) > 2 for e in bm.edges),
            "edges between faces that point opposite ways": sum(len(e.link_faces) == 2 and not e.is_contiguous for e in bm.edges),
            "loose vertices": sum(not v.link_faces for v in bm.verts),
            "inside-out closed parts": inside_out(bm),
        }
        doubled = vertices - len(bm.verts)
        bm.free()
        closed = bool(ob.get("closed"))
        solid_only = {"open edges", "edges shared by 3 or more faces"}
        found = {k: v for k, v in counts.items() if v and (closed or k not in solid_only)}
        if found:
            text = f"{ob.name}: " + ", ".join(f"{v} {k}" for k, v in found.items())
            (problem if closed else warn)(text + (" (it is marked closed)" if closed else ""))
        if matrix.determinant() < 0:
            warn(f"{ob.name} has a negative scale, which mirrors it")
        scale = matrix.to_scale()
        if max(scale) - min(scale) > 1e-3 * max(map(abs, scale)):
            warn(f"{ob.name} has an uneven scale {tuple(round(s, 3) for s in scale)}. Normals and children inherit it; apply it unless something depends on it")
        textured = [m.name for m in materials if m and any(n.type == "TEX_IMAGE" for n in reachable(m))]
        if textured and not mesh.uv_layers:
            problem(f"{ob.name} uses the texture in {textured[0]} but has no UV map")
        if None in materials:
            warn(f"{ob.name} has faces without a material")
        return {"name": ob.name, "triangles": len(areas), "low": low, "high": high, "materials": [m.name for m in materials if m],
                "size": [round(high.x - low.x, 4), round(high.z - low.z, 4), round(high.y - low.y, 4)],
                "pivot": godot(matrix.translation), "closed": closed, "vertices at the same place": doubled, **counts,
                "tiny": int((areas * pixels_per_metre ** 2 < 0.5).sum()), "used": [m for m in materials if m], "points": world}
    finally:
        evaluated.to_mesh_clear()


def inside_out(bm):
    """Closed parts whose faces point inwards: their signed volume is negative."""
    seen, bad = set(), 0
    for first in bm.faces:
        if first in seen:
            continue
        part, queue, closed = [], [first], True
        seen.add(first)
        while queue:
            face = queue.pop()
            part.append(face)
            for edge in face.edges:
                closed = closed and len(edge.link_faces) == 2
                for other in edge.link_faces:
                    if other not in seen:
                        seen.add(other)
                        queue.append(other)
        if closed:
            base = part[0].verts[0].co
            volume = sum((f.verts[0].co - base).dot((f.verts[i].co - base).cross(f.verts[i + 1].co - base))
                         for f in part for i in range(1, len(f.verts) - 1))
            bad += volume < 0
    return bad


def reachable(material, socket_name=None):
    """Nodes that feed the material's Principled BSDF, or one of its inputs."""
    shader = principled(material)
    if not shader:
        return []
    sockets = [shader.inputs[socket_name]] if socket_name else list(shader.inputs)
    found = []
    while sockets:
        for link in sockets.pop().links:
            if link.from_node not in found:
                found.append(link.from_node)
                sockets.extend(link.from_node.inputs)
    return found


def principled(material):
    tree = material.node_tree
    output = tree.get_output_node("ALL") if tree else None
    links = output.inputs["Surface"].links if output else []
    return links[0].from_node if links and links[0].from_node.type == "BSDF_PRINCIPLED" else None


def check_material(material):
    if not principled(material):
        warn(f"material {material.name} isn't a plain Principled BSDF, so the game may show something else")
        return
    if not material.use_backface_culling:
        report["notes"].append(f"material {material.name} draws both sides; turn on Backface Culling unless it is meant to")
    for channel, colour in CHANNELS.items():
        for node in reachable(material, channel):
            if node.type not in EXPORTABLE:
                warn(f"material {material.name}: {node.bl_label} feeds {channel} and doesn't export. Bake it to a texture or use a plain value")
            elif node.type == "TEX_IMAGE":
                image = node.image
                if not image or not (image.packed_file or image.source == "GENERATED" or image.has_data or image.size[0]):
                    problem(f"material {material.name}: the {channel} texture {image.name if image else ''} is missing")
                elif colour is not None and (image.colorspace_settings.name == "sRGB") != colour:
                    warn(f"material {material.name}: {image.name} feeds {channel} and should be {'sRGB' if colour else 'Non-Color'}, not {image.colorspace_settings.name}")


# --- glTF ------------------------------------------------------------------------------------------------------------

def export_glb(objects, path):
    meshes = [ob for ob in objects if ob.type in MESHLIKE]
    shaped = [ob.name for ob in meshes if getattr(ob.data, "shape_keys", None)]
    if shaped and any(m.type != "ARMATURE" for ob in meshes for m in ob.modifiers):
        warn(f"modifiers are not applied, because applying them would drop the shape keys of {', '.join(shaped)}")
    animated = any(x and x.animation_data for ob in objects for x in (ob, getattr(ob.data, "shape_keys", None) if ob.data else None))
    options: dict[str, Any] = dict(
        export_format="GLB", check_existing=False, use_selection=True, export_apply=not shaped, export_yup=True,
        export_cameras=False, export_lights=False, export_extras=False, export_animations=animated, export_materials="EXPORT",
        export_tangents=False,  # Godot makes them, in the same way, when it imports
        export_draco_mesh_compression_enable=False, export_meshopt_compression_enable=False)  # Godot can't read Draco
    known = {p.identifier for p in bpy.ops.export_scene.gltf.get_rna_type().properties}
    unknown = [name for name in options if name not in known]
    if unknown:
        raise SystemExit(f"ASSET ERROR: this Blender's glTF exporter has no option {', '.join(unknown)}")
    for ob in bpy.context.view_layer.objects:
        ob.select_set(ob in objects)
    bpy.context.view_layer.objects.active = objects[0]
    if bpy.ops.export_scene.gltf(filepath=path, **options) != {"FINISHED"}:
        raise SystemExit("ASSET ERROR: the glTF export failed")


def read_glb(path):
    with open(path, "rb") as file:
        data = file.read()
    if len(data) < 20 or data[:4] != b"glTF" or struct.unpack_from("<I", data, 8)[0] != len(data):
        raise SystemExit(f"ASSET ERROR: {os.path.basename(path)} is not a complete GLB file")
    length = struct.unpack_from("<I", data, 12)[0]
    return json.loads(data[20:20 + length]), data[20 + length:]


def seal(blank):
    """The fingerprint of a published file: of all its bytes, with zeros where the fingerprint itself goes."""
    return hashlib.sha256(blank).hexdigest()


def mark_glb(path, marker):
    """Notes in the file what made it, and a fingerprint, so that a later export can tell whether anyone changed it since."""
    doc, rest = read_glb(path)
    doc["asset"].setdefault("extras", {})["godotkit"] = {**marker, "content": BLANK}
    text = json.dumps(doc, separators=(",", ":"), ensure_ascii=False).encode()
    text += b" " * (-len(text) % 4)
    data = b"glTF" + struct.pack("<II", 2, 20 + len(text) + len(rest)) + struct.pack("<I4s", len(text), b"JSON") + text + rest
    with open(path, "wb") as file:
        file.write(data.replace(BLANK.encode(), seal(data).encode(), 1))


def contract(doc):
    """What scenes and scripts can refer to: the path of every node, as Godot will name it, with its role, and the materials."""
    nodes, taken, names = doc.get("nodes", []), set(), []
    joints = {j for skin in doc.get("skins", []) for j in skin["joints"]}
    for i, node in enumerate(nodes):
        name = plain = re.sub(r'[.:@/"%]', "_", node.get("name") or ("Mesh" if "mesh" in node else "Node"))
        if i not in joints:
            count = 1
            while name in taken:  # Godot numbers equal names, in the whole file and in this order
                count += 1
                name = f"{plain}{count}"
            taken.add(name)
        names.append(name)
    paths = {}

    def walk(i, above):
        hint = HINT.search(names[i])
        if hint and hint[1].lower() == "noimp":
            return
        path = above + (names[i][:hint.start()] + names[i][hint.end():] if hint else names[i])
        node = nodes[i]
        paths[path] = (("bone" if i in joints else "skinned mesh" if "skin" in node else "mesh" if "mesh" in node else "empty")
                       + (f" -{hint[1].lower()}" if hint else ""))
        for child in node.get("children", []):
            walk(child, path + "/")
    scenes = doc.get("scenes", [])
    for i in scenes[doc.get("scene", 0)].get("nodes", []) if scenes else []:
        walk(i, "")
    return paths, {m["name"] for m in doc.get("materials", []) if m.get("name")}


def broken(old, new):
    """What scenes that use the old file would lose with the new one. More nodes and materials, collision added to a mesh,
    or a mesh in place of an empty are fine."""
    (paths, materials), (now, still) = contract(old), contract(new)
    lost = []
    for path, role in paths.items():
        name = path.rsplit("/", 1)[-1]
        if path not in now:
            other = [p for p in now if p.rsplit("/", 1)[-1] == name and p not in paths]
            lost.append(f"node {path} disappears{f' (there is a new {other[0]})' if other else ''}")
        elif now[path] != role and not (role == "empty" and now[path].startswith("mesh") or role == "mesh" and now[path] in ("mesh -col", "mesh -convcol", "mesh -occ")):
            lost.append(f"node {path} changes from {role} to {now[path]}")
    lost += [f"material {name} disappears" for name in sorted(materials - still)]
    return lost[:10] + ([f"... and {len(lost) - 10} more"] if len(lost) > 10 else [])


def measure_glb(path, run):
    doc, rest = read_glb(path)
    accessors = doc.get("accessors", [])
    meshes = []
    for mesh in doc.get("meshes", []):
        parts = mesh["primitives"]
        vertices = sum(accessors[p["attributes"]["POSITION"]]["count"] for p in parts)
        corners = sum(accessors[p["indices"]]["count"] if "indices" in p else accessors[p["attributes"]["POSITION"]]["count"] for p in parts)
        meshes.append((vertices, corners // 3, len(parts)))
    drawn = [meshes[n["mesh"]] for n in doc.get("nodes", []) if "mesh" in n]
    textures = []
    for i, image in enumerate(doc.get("images", [])):
        view = doc["bufferViews"][image["bufferView"]]
        start = 8 + view.get("byteOffset", 0)  # 8: the header of the binary part
        file = os.path.join(run, f"texture_{i}.{image['mimeType'].split('/')[-1]}")
        with open(file, "wb") as out:
            out.write(rest[start:start + view["byteLength"]])
        loaded = bpy.data.images.load(file)
        textures.append({"name": image.get("name", str(i)), "width": loaded.size[0], "height": loaded.size[1], "file_bytes": view["byteLength"]})
        bpy.data.images.remove(loaded)
    texels = sum(t["width"] * t["height"] for t in textures) * 4 / 3
    transparent = [m.get("name", "?") for m in doc.get("materials", []) if m.get("alphaMode", "OPAQUE") != "OPAQUE"]
    if transparent:
        report["notes"].append("transparent materials, dear on phones where they cover much of the screen: " + ", ".join(transparent))
    return {"file_bytes": os.path.getsize(path), "vertices": sum(m[0] for m in meshes), "triangles": sum(m[1] for m in drawn),
            "surfaces": sum(m[2] for m in drawn), "materials": len(doc.get("materials", [])), "textures": textures,
            "texture_mb_uncompressed": round(texels * 4 / 2 ** 20, 2), "texture_mb_etc2_astc": round(texels / 2 ** 20, 2),
            "nodes": contract(doc)[0]}


# --- Pictures --------------------------------------------------------------------------------------------------------

def preview_scene(objects, transparent=False):
    """A scene of its own with neutral light, so nothing from the artist's scene shows and nothing of this is exported."""
    scene = bpy.data.scenes.new("GodotKit preview")
    for ob in objects:
        scene.collection.objects.link(ob)
    # Key from the upper left, a weak fill from the right, even ambient light: close to a phone game's one light with shadows
    for name, energy, rotation, shadow in (("Key", 3.2, (50, 0, -35), True), ("Fill", 0.8, (60, 0, 70), False)):
        light = bpy.data.lights.new(name, "SUN")
        light.energy, light.angle, light.use_shadow = energy, math.radians(3), shadow
        ob = bpy.data.objects.new(name, light)
        ob.rotation_euler = [math.radians(a) for a in rotation]
        scene.collection.objects.link(ob)
    world = scene.world = bpy.data.worlds.new("GodotKit preview")
    world.use_nodes = True
    background = next(n for n in world.node_tree.nodes if n.type == "BACKGROUND")
    background.inputs["Color"].default_value = (0.33, 0.35, 0.38, 1)
    camera = bpy.data.objects.new("Camera", bpy.data.cameras.new("Camera"))
    scene.collection.objects.link(camera)
    scene.camera = camera
    scene.render.engine = "BLENDER_EEVEE"
    scene.eevee.taa_render_samples = 32
    scene.view_settings.view_transform = "Standard"  # AgX would show other colours than the game
    scene.render.film_transparent = transparent
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.resolution_percentage = 100
    return scene


def aim(scene, points, yaw, pitch, fov=0.0, margin=0.08):
    """Points the camera so that all points just fit. yaw 0 looks at the front (from -Y), 90 at the right side (+X)."""
    yaw, pitch, camera = math.radians(yaw), math.radians(pitch), scene.camera
    back = Vector((math.sin(yaw) * math.cos(pitch), -math.cos(yaw) * math.cos(pitch), math.sin(pitch)))
    turn = (-back).to_track_quat("-Z", "Y")
    if pitch > math.radians(89.9):  # straight down: keep yaw 0 as "front at the bottom"
        turn = Vector((0, 0, -1)).to_track_quat("-Z", "Y")
    seen = points @ np.array(turn.inverted().to_matrix()).T  # as the camera sees them: x right, y up, z towards it
    middle = (seen.min(axis=0) + seen.max(axis=0)) / 2
    seen = seen - middle
    centre = turn @ Vector(middle)
    camera.rotation_mode, camera.rotation_quaternion = "QUATERNION", turn
    size = float(np.linalg.norm(seen.max(axis=0) - seen.min(axis=0)))
    if fov:
        half = math.tan(math.radians(fov) / 2) * (1 - 2 * margin)
        distance = float((seen[:, 2] + np.abs(seen[:, :2]).max(axis=1) / half).max())
        camera.data.type, camera.data.angle = "PERSP", math.radians(fov)
    else:
        distance = size * 2
        camera.data.type = "ORTHO"
        camera.data.ortho_scale = 2 * float(np.abs(seen[:, :2]).max()) / (1 - 2 * margin)
    camera.location = centre + back * distance
    camera.data.clip_start, camera.data.clip_end = distance / 1000, distance + size * 4


def shoot(scene, pixels, path):
    scene.render.resolution_x = scene.render.resolution_y = pixels
    scene.render.filepath = path
    bpy.ops.render.render(write_still=True, scene=scene.name)
    return load_pixels(path)


def load_pixels(path):
    image = bpy.data.images.load(path)
    width, height = image.size
    pixels = np.empty(width * height * 4, dtype=np.float32)
    image.pixels.foreach_get(pixels)
    bpy.data.images.remove(image)
    return pixels.reshape(height, width, 4)[::-1]  # top row first


def save_pixels(pixels, path):
    height, width = pixels.shape[:2]
    image = bpy.data.images.new("out", width, height, alpha=True)
    image.pixels.foreach_set(np.ascontiguousarray(pixels[::-1], dtype=np.float32).ravel())
    image.filepath_raw, image.file_format = path, "PNG"
    image.save()
    bpy.data.images.remove(image)


def contact_sheet(objects, points, view, run):
    """Front | right side, then three-quarter | the game's camera, and below them the game's camera at the size it has there."""
    scene, tile = preview_scene(objects), 400
    path = os.path.join(run, "view.png")
    pictures = []
    for yaw, pitch, fov in ((0, 0, 0), (90, 0, 0), (35, 25, 40), (view["yaw"], view["pitch"], view["fov"])):
        aim(scene, points, yaw, pitch, fov)
        pictures.append(shoot(scene, tile, path))
    for picture in pictures:
        picture[0, :] = picture[:, 0] = (0, 0, 0, 1)
    actual = max(8, min(int(view["pixels"]), tile))
    aim(scene, points, view["yaw"], view["pitch"], view["fov"], margin=0.0)
    strip = np.full((actual + 8, 2 * tile, 4), (*pictures[3][5, 5, :3], 1), np.float32)
    strip[4:4 + actual, tile - actual // 2:tile - actual // 2 + actual] = shoot(scene, actual, path)
    os.remove(path)
    save_pixels(np.vstack([np.hstack(pictures[:2]), np.hstack(pictures[2:]), strip]), os.path.join(run, "sheet.png"))


def sprite(objects, points, view, job, marker):
    size, display = job["size"], job["display"]
    scene = preview_scene(objects, transparent=True)
    aim(scene, points, view["yaw"], view["pitch"], margin=job["margin"])
    path = os.path.join(job["run"], "sprite.png")
    pixels = shoot(scene, size, path)
    solid = pixels[..., 3] > 1 / 255
    if not solid.any():
        problem("the sprite is empty")
        return
    rows, columns = np.flatnonzero(solid.any(axis=1)), np.flatnonzero(solid.any(axis=0))
    padding = {"left": int(columns[0]), "right": int(size - 1 - columns[-1]), "top": int(rows[0]), "bottom": int(size - 1 - rows[-1])}
    if min(padding.values()) < 1:
        problem(f"the sprite touches the edge of the picture: {padding}")
    camera = scene.camera
    local = camera.rotation_quaternion.inverted() @ -camera.location  # the asset's origin as the camera sees it
    scale = size / camera.data.ortho_scale
    pivot = [round(size / 2 + local.x * scale, 1), round(size / 2 - local.y * scale, 1)]
    report["sprite"] = {"size": size, "display": display, "padding": padding, "pivot_px": pivot,
                        "offset": [round(size / 2 - pivot[0], 1), round(size / 2 - pivot[1], 1)],
                        "covers": round(float(solid.mean()), 3), "half_transparent": round(float((solid & (pixels[..., 3] < 0.99)).mean()), 3)}
    # On light and on dark: the whole picture, and below it the size it will be shown at
    halves = []
    for shade in (0.93, 0.09):
        colour = pixels[..., :3] * pixels[..., 3:] + shade * (1 - pixels[..., 3:])
        full = np.dstack([colour, np.ones((size, size, 1), np.float32)])
        shown = np.full((display + 16, size, 4), (shade, shade, shade, 1), np.float32)
        shown[8:8 + display, 8:8 + display] = shrink(full, display)
        halves.append(np.vstack([full, shown]))
    save_pixels(np.hstack(halves), os.path.join(job["run"], "sprite_preview.png"))
    mark_png(path, marker)


def text_chunk(text):
    return struct.pack(">I", len(text)) + b"tEXt" + text + struct.pack(">I", zlib.crc32(b"tEXt" + text))


def mark_png(path, marker):
    """The same note and fingerprint as in a GLB, and drops what Blender adds: file names, dates, resolution and colour profiles."""
    with open(path, "rb") as file:
        data = file.read()
    text = b"godotkit\0" + json.dumps({**marker, "content": BLANK}, separators=(",", ":")).encode("ascii")
    kept, at = data[:8], 8
    while at < len(data):
        size = struct.unpack_from(">I", data, at)[0]
        kind = data[at + 4:at + 8]
        if kind in (b"IHDR", b"sRGB", b"IDAT", b"IEND"):
            kept += data[at:at + 12 + size]
        if kind == b"IHDR":
            kept += text_chunk(text)
        at += 12 + size
    with open(path, "wb") as file:
        file.write(kept.replace(text_chunk(text), text_chunk(text.replace(BLANK.encode(), seal(kept).encode())), 1))


def shrink(pixels, to):
    """Averages whole areas, as mipmaps do."""
    edges = np.linspace(0, pixels.shape[0], to + 1)
    weights = np.clip(np.minimum(edges[1:, None], np.arange(pixels.shape[0]) + 1) - np.maximum(edges[:-1, None], np.arange(pixels.shape[0])), 0, 1)
    weights /= weights.sum(axis=1, keepdims=True)
    return np.einsum("ay,yxc,bx->abc", weights, pixels, weights, optimize=True).astype(np.float32)


# --- What is at the target now ---------------------------------------------------------------------------------------

def read_mark(path):
    """The note in a published file, whether the file is still as it was published, and a GLB's contents."""
    with open(path, "rb") as file:
        data = file.read()
    if path.lower().endswith(".glb"):
        doc, _ = read_glb(path)
        mark = doc["asset"].get("extras", {}).get("godotkit")
        blank = data.replace(str((mark or {}).get("content")).encode(), BLANK.encode(), 1)
    else:
        doc, mark, blank = {}, None, b""
        at = data.find(b"tEXtgodotkit\0")
        if at > 0:
            text = data[at + 4:at + 4 + struct.unpack_from(">I", data, at - 4)[0]]
            mark = json.loads(text[9:])
            blank = data.replace(text_chunk(text), text_chunk(text.replace(str(mark.get("content")).encode(), BLANK.encode())), 1)
    return mark, bool(mark) and seal(blank) == mark.get("content"), doc


def compare_target(old, marker, new):
    """Every reason not to replace the published file, of which old is a copy. -Replace overrules them."""
    if not old:
        return []
    try:
        mark, intact, doc = read_mark(old)
        reasons = []
        if not mark:
            reasons.append("the file there wasn't made by asset.ps1, or another program saved it since")
        elif "content" not in mark:
            reasons.append(f"GodotKit 2.2.0 made the file there, from {mark.get('source')}, and kept no fingerprint: edits since then can't be ruled out. "
                           "If there were none, use -Replace this once. Later exports can tell")
        elif not intact:
            reasons.append("the file there was changed after asset.ps1 published it")
        if mark and "id" in mark and mark["id"] != marker["id"]:
            reasons.append(f"the file there comes from another source, {mark.get('source')}{' in another folder' if mark.get('source') == marker['source'] else ''}")
        return reasons + (broken(doc, new) if new else [])
    except (SystemExit, ValueError, KeyError, IndexError, TypeError, AttributeError, struct.error):
        return ["the file there can't be read"]


def doctor(job):
    import addon_utils
    known = {p.identifier for p in bpy.ops.export_scene.gltf.get_rna_type().properties}
    addon = next(m for m in addon_utils.modules() if m.__name__ == "io_scene_gltf2")
    report.update(blender=bpy.app.version_string, python=sys.version.split()[0], gltf=".".join(map(str, addon.bl_info["version"])), options=len(known))
    mesh = bpy.data.meshes.new("Probe")
    mesh.from_pydata([(-1, 0, 0), (1, 0, 0), (0, 0, 1)], [], [(0, 1, 2)])
    ob = bpy.data.objects.new("Probe", mesh)
    bpy.context.scene.collection.objects.link(ob)
    export_glb([ob], os.path.join(job["run"], "probe.glb"))
    report["glb"] = measure_glb(os.path.join(job["run"], "probe.glb"), job["run"])
    scene = preview_scene([ob], transparent=True)
    aim(scene, np.array([(-1, 0, 0), (1, 0, 0), (0, 0, 1)]), 0, 0)
    if not shoot(scene, 32, os.path.join(job["run"], "probe.png"))[..., 3].any():
        problem("a test picture came out empty")


def main(job):
    if job["mode"] in ("doctor", "promote"):
        return doctor(job) if job["mode"] == "doctor" else promote(job)
    kind = os.path.splitext(job["source"])[1].lower()
    objects, view, limits = {".py": load_generator, ".blend": load_blend, ".glb": load_glb}[kind](job)
    if not any(ob.type in MESHLIKE for ob in objects):
        raise SystemExit("ASSET ERROR: there is no mesh among " + (", ".join(ob.name for ob in objects) or "nothing"))
    one_detail_level(objects, rendered=job["mode"] == "sprite")
    report["view_given"] = bool(view or job["view"])
    view = override({**VIEW, **view}, job["view"], "view setting")
    limits = override({"triangles": 0.0, "materials": 0.0, "texture": 0.0, **limits}, job["limit"], "limit")

    bpy.context.view_layer.update()
    deps = bpy.context.evaluated_depsgraph_get()
    boxes = [ob.evaluated_get(deps).matrix_world @ Vector(c) for ob in objects if ob.type in MESHLIKE for c in ob.evaluated_get(deps).bound_box]
    longest = max(max(p[i] for p in boxes) - min(p[i] for p in boxes) for i in range(3)) or 1.0
    parts = [p for p in (check_geometry(ob, deps, view["pixels"] / longest) for ob in objects if ob.type in MESHLIKE) if p]
    if not parts:
        problem("there is nothing to export")
        return
    # Curves show up as an instance of their own mesh, so only look where something can make instances
    makers = [ob for ob in objects if ob.instance_type in {"VERTS", "FACES"} or any(m.type == "NODES" for m in ob.modifiers)]
    scattered = {i.parent.original.name for i in deps.object_instances if i.is_instance and i.parent and i.parent.original in makers}
    for name in sorted(scattered):
        warn(f"{name} makes instances (geometry nodes or duplication) that don't export. Add a Realize Instances node or make them real")
    copies = {}
    for part in parts:
        copies.setdefault((tuple(round(x, 5) for x in (*part["low"], *part["high"])), part["triangles"]), []).append(part["name"])
    for names in copies.values():
        if len(names) > 1:
            warn(f"in the same place and of the same size, perhaps copies: {', '.join(names)}")
    low = Vector(min(p["low"][i] for p in parts) for i in range(3))
    high = Vector(max(p["high"][i] for p in parts) for i in range(3))
    used = {m.name: m for p in parts for m in p.pop("used")}
    for material in used.values():
        check_material(material)
    points = np.vstack([p.pop("points") for p in parts])
    for part in parts:
        del part["low"], part["high"]
    middle = (low + high) / 2
    report.update(
        parts=parts, triangles=sum(p["triangles"] for p in parts), tiny=sum(p["tiny"] for p in parts), materials=sorted(used),
        size=[round(high.x - low.x, 4), round(high.z - low.z, 4), round(high.y - low.y, 4)], low=godot(Vector((low.x, high.y, low.z))),
        high=godot(Vector((high.x, low.y, high.z))), view=view, limits=limits,
        origin=godot(-Vector((middle.x, middle.y, low.z))))

    # Goes into the published file, so it says nothing about where things are on this PC
    marker = {"source": os.path.basename(job["source"]), "id": job["id"], "kind": report["kind"], "blender": bpy.app.version_string}
    shown = {k: v for k, v in job["set"].items() if not re.search(r"[\\/]", v)}
    if shown:
        marker["set"] = shown
    if job["mode"] == "sprite":
        sprite(objects, points, view, job, marker)
        report["refusals"] = compare_target(job["previous"], marker, None)
        return
    if kind == ".glb":
        path = job["source"]
        report["glb"] = measure_glb(path, job["run"])
    else:
        path = os.path.join(job["run"], "model.glb")
        export_glb(objects, path)
        mark_glb(path, marker)
        report["glb"] = measure_glb(path, job["run"])
        if kind == ".py":
            gather(objects)
            bpy.ops.wm.save_as_mainfile(filepath=os.path.join(job["run"], "model.blend"))
        if report["glb"]["triangles"] != report["triangles"] and not any(ob.instance_type == "COLLECTION" for ob in objects):
            warn(f"the file holds {report['glb']['triangles']} triangles, but the model has {report['triangles']}")
    biggest = max([max(t["width"], t["height"]) for t in report["glb"]["textures"]], default=0)
    for name, value in {"triangles": report["glb"]["triangles"], "materials": report["glb"]["materials"], "texture": biggest}.items():
        if limits[name] and value > limits[name]:
            problem(f"{value} {'px texture' if name == 'texture' else name}, over this asset's limit of {limits[name]:g}")
    if job["previous"]:
        report["refusals"] = compare_target(job["previous"], marker, read_glb(path)[0])
    contact_sheet(objects, points, view, job["run"])


with open(sys.argv[sys.argv.index("--") + 1], encoding="utf-8") as file:
    task = json.load(file)
report["kind"] = {"py": "generated", "blend": "artist", "glb": "runtime"}.get(task.get("source", "").rsplit(".", 1)[-1].lower(), "")
bpy.context.preferences.filepaths.save_version = 0
try:
    main(task)
except SystemExit as stop:
    if not str(stop).startswith("ASSET ERROR"):
        raise RuntimeError(f"the source called sys.exit({stop})") from None
    print(stop)
    raise RuntimeError(str(stop)) from None
with open(os.path.join(task["run"], "report.json"), "w", encoding="utf-8") as file:
    json.dump(report, file, indent=1)
print("ASSET DONE")
