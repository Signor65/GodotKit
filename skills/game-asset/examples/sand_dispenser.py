"""Stylised sand dispenser: an enamel hopper on a foot, an angled outlet in front and a brass gate that swings on a hinge.

A worked example of a generator for scripts/asset.ps1, and the source of its demo. This file is the source; the GLB is not.
Convention: 1 unit = 1 metre, Z up, front is -Y (Godot +Z), origin on the ground in the middle.
In Godot, open the gate with  gate.rotation_degrees.x = -angle  : it is closed at 0 and turns on the hinge's axis.
"""
import math

import bmesh
import bpy
from mathutils import Matrix, Vector

PARAMS = {
    "width": 0.72,          # hopper, left to right
    "depth": 0.60,
    "height": 1.05,
    "outlet_width": 0.30,
    "outlet_tilt": 26.0,    # degrees below horizontal
    "bevel": 0.014,         # one width everywhere, so that every edge catches the same highlight
    "enamel": "2F8F8B",
    "brass": "D9A441",
}
LIMITS = {"triangles": 3000, "materials": 2, "texture": 1024}
VIEW = {"yaw": 28.0, "pitch": 48.0, "fov": 35.0, "pixels": 180}  # the puzzle camera: from above, a little from the right

ENAMEL, BRASS = 0, 1


def build(p):
    for name, low, high in (("width", 0.4, 1.4), ("depth", 0.4, 1.4), ("height", 0.7, 2.0), ("outlet_width", 0.12, 0.34), ("outlet_tilt", 5, 40), ("bevel", 0.004, 0.02)):
        if not low <= p[name] <= high:
            raise ValueError(f"{name} must be {low} to {high}, got {p[name]}")
    w, d, h, bevel = p["width"], p["depth"], p["height"], p["bevel"]
    neck_w, neck_d, neck_top = p["outlet_width"] + 0.10, 0.30, h * 0.40
    wide = neck_top + h * 0.20  # where the funnel reaches its full width

    body = bmesh.new()
    # One solid from the foot up over the lip and down into the bowl, instead of boxes pushed into each other
    loft(body, [
        (0.0, neck_w + 0.16, neck_d + 0.18, 0.06), (0.055, neck_w + 0.16, neck_d + 0.18, 0.06),
        (0.085, neck_w, neck_d, 0.06), (neck_top, neck_w, neck_d, 0.06),
        (wide, w, d, 0.09), (h, w, d, 0.09),
        (h, w - 0.10, d - 0.10, 0.075), (wide + 0.02, w - 0.12, d - 0.12, 0.075), (neck_top + 0.06, neck_w - 0.10, neck_d - 0.08, 0.06),
    ], Matrix(), bevel, ENAMEL)
    # Brass band around the top: the brightest line, and it says where the sand goes in
    loft(body, [(h - 0.085, w + 0.035, d + 0.035, 0.1), (h - 0.02, w + 0.035, d + 0.035, 0.1), (h - 0.02, w - 0.02, d - 0.02, 0.085), (h - 0.085, w - 0.02, d - 0.02, 0.085)],
         Matrix(), bevel * 0.7, BRASS, ring=True)

    # The outlet: a hollow spout, forwards and downwards, that ends in front of the hopper. Its mouth is cut upright: seen
    # from above, a mouth square to the spout would face the ground and the gate would only show its edge.
    tilt, out_w, out_h = math.radians(p["outlet_tilt"]), p["outlet_width"], 0.19
    start, reach = Vector((0, -neck_d / 2 + 0.05, neck_top - 0.05)), d / 2 + 0.13 - neck_d / 2 + 0.05
    spout = Matrix(((1, 0, 0, start.x), (0, 0, -1, start.y), (0, 1, -math.tan(tilt), start.z), (0, 0, 0, 1)))
    loft(body, [(0.0, out_w, out_h, 0.035), (reach, out_w, out_h, 0.035), (reach, out_w - 0.05, out_h - 0.05, 0.035), (0.12, out_w - 0.05, out_h - 0.05, 0.035)], spout, min(bevel * 0.7, 0.01), ENAMEL)

    # Four large bolts, two on each side of the front, big enough to read on a phone
    for x in (-1, 1):
        for z in (wide + (h - wide) * 0.22, wide + (h - wide) * 0.58):
            bolt(body, Matrix.Translation((x * (w / 2 - 0.13), -d / 2 + 0.004, z)) @ Matrix.Rotation(math.pi / 2, 4, "X"), 0.032, 0.024)

    # The gate hangs from a hinge along the upper edge of the mouth. Its origin is the hinge, so a game only has to rotate it.
    hinge = spout @ Vector((0, out_h / 2 + 0.012, reach + 0.018))
    gate = bmesh.new()
    upright = Matrix(((1, 0, 0, 0), (0, 0, -1, 0), (0, 1, 0, -out_h / 2 - 0.012), (0, 0, 0, 1)))
    loft(gate, [(-0.010, out_w + 0.03, out_h + 0.02, 0.03), (0.012, out_w + 0.03, out_h + 0.02, 0.03)], upright, bevel * 0.5, 0)  # the gate has one material
    rod(gate, Vector((-out_w / 2 - 0.035, 0, 0)), Vector((out_w / 2 + 0.035, 0, 0)), 0.022, 10)
    grip = Vector((0, -0.028, -out_h + 0.012))
    rod(gate, grip - Vector((out_w * 0.24, 0, 0)), grip + Vector((out_w * 0.24, 0, 0)), 0.019, 8)

    materials = [paint("Enamel", p["enamel"], 0.0, 0.32), paint("Brass", p["brass"], 0.85, 0.34)]
    return [finish("Body", body, materials, Vector()), finish("Gate", gate, materials[1:], hinge)]


def loft(bm, sections, matrix, bevel, material, ring=False, corner=3):
    """Skins rounded rectangles (height, width, depth, corner radius) stacked along the matrix's Z. Closed at both ends, or a ring."""
    loops = []
    for z, w, d, r in sections:
        points = []
        for cx, cy, start in ((1, 1, 0), (-1, 1, 90), (-1, -1, 180), (1, -1, 270)):
            for i in range(corner + 1):
                a = math.radians(start + 90 * i / corner)
                points.append((cx * (w / 2 - r) + r * math.cos(a), cy * (d / 2 - r) + r * math.sin(a), z))
        loops.append([bm.verts.new(matrix @ Vector(q)) for q in points])
    pairs = list(zip(loops, loops[1:] + loops[:1])) if ring else list(zip(loops, loops[1:]))
    faces = []
    for low, high in pairs:
        for i in range(len(low)):
            j = (i + 1) % len(low)
            faces.append(bm.faces.new((low[i], low[j], high[j], high[i])))
    if not ring:
        faces += [bm.faces.new(loops[0][::-1]), bm.faces.new(loops[-1])]
    soften(bm, faces, bevel, material)


def soften(bm, faces, bevel, material):
    for face in faces:
        face.material_index = material
    bm.normal_update()
    edges = {e for f in faces for e in f.edges if len(e.link_faces) == 2 and e.calc_face_angle() > math.radians(31)}
    bmesh.ops.bevel(bm, geom=list(edges), offset=bevel, segments=2, profile=0.5, affect="EDGES", clamp_overlap=True, material=-1)


def rod(bm, start, end, radius, sides):
    axis = end - start
    bmesh.ops.create_cone(bm, cap_ends=True, segments=sides, radius1=radius, radius2=radius, depth=axis.length,
                          matrix=Matrix.Translation((start + end) / 2) @ axis.to_track_quat("Z", "Y").to_matrix().to_4x4())


def bolt(bm, matrix, radius, height):
    """A domed head, sunk a little into the wall. Closed at the back too, so that it stays a solid."""
    rings = [(0.0, 1.0), (0.55, 1.0), (1.0, 0.62)]
    loops = [[bm.verts.new(matrix @ Vector((radius * s * math.cos(a), radius * s * math.sin(a), height * z))) for a in (math.tau * i / 10 for i in range(10))] for z, s in rings]
    faces = [bm.faces.new((low[i], low[(i + 1) % 10], high[(i + 1) % 10], high[i])) for low, high in zip(loops, loops[1:]) for i in range(10)]
    for face in faces + [bm.faces.new(loops[0][::-1]), bm.faces.new(loops[-1])]:
        face.material_index = BRASS


def paint(name, colour, metallic, roughness):
    material = bpy.data.materials.new(name)
    material.use_backface_culling = True
    shader = next(n for n in material.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    srgb = [int(colour[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    shader.inputs["Base Color"].default_value = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in srgb] + [1]
    shader.inputs["Metallic"].default_value = metallic
    shader.inputs["Roughness"].default_value = roughness
    return material


def finish(name, bm, materials, origin):
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-4)  # a wide bevel can shrink an edge to nothing
    mesh = bpy.data.meshes.new(name)
    bm.to_mesh(mesh)
    bm.free()
    for material in materials:
        mesh.materials.append(material)
    mesh.shade_smooth()
    ob = bpy.data.objects.new(name, mesh)
    ob.location = origin
    ob["closed"] = True  # every part is a solid: asset.ps1 then refuses holes and flipped faces
    # Large faces keep their own direction and the bevels take the whole turn, so flat areas look flat
    ob.modifiers.new("Shading", "WEIGHTED_NORMAL").weight = 80
    bpy.context.scene.collection.objects.link(ob)
    return ob
