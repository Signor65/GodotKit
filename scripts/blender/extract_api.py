"""Writes what scripts/blender-api.ps1 reads. Started by it:  blender ... --python extract_api.py -- <empty folder>

Everything comes from this Blender: RNA for types, properties, functions and operators, docstrings for bmesh, mathutils and bpy.props,
and node sockets from nodes made in throwaway trees. No operator is run, no file opened, no add-on enabled and nothing saved.
"""
import inspect
import json
import os
import re
import sys
import warnings
from types import GetSetDescriptorType

import addon_utils
import bmesh
import bpy
import mathutils

OUT = sys.argv[sys.argv.index("--") + 1]
# Panels, menus and the like; operators are read through bpy.ops
UI = re.compile(r"_(OT|PT|MT|HT|UL|AST|FH|GGT|GT|KSI)_")
MODULES = ["bpy.props", "bpy.utils", "bpy.path", "bmesh", "bmesh.ops", "bmesh.types", "bmesh.utils", "bmesh.geometry", "mathutils",
           "mathutils.geometry", "mathutils.bvhtree", "mathutils.kdtree", "mathutils.noise", "mathutils.interpolate"]
MANY = 200  # an enum with more items (icons) is stored without their descriptions
warnings.simplefilter("ignore")
records = []


# --- Text ------------------------------------------------------------------------------------------------------------------

def plain(text):
    """reStructuredText to something readable: :class:`Mesh` becomes Mesh, ``x`` becomes `x`."""
    if not isinstance(text, str):  # some C types have a descriptor there
        return ""
    text = re.sub(r":[\w:]+:`~?([^`<]+?)(?: <[^`]*>)?`", r"\1", text)
    text = re.sub(r"\.\. (note|warning|deprecated|versionadded|versionchanged)::\s*", lambda m: m[1].capitalize() + ": ", text)
    text = re.sub(r"^\.\. (code-block|literalinclude|seealso|rubric|_).*$", "", text, flags=re.M)
    paragraphs = [p.split("\n") for p in re.split(r"\n\s*\n", text.replace("``", "`").strip())]
    # The lines of a paragraph are only wrapped; those of a list or an example aren't
    return "\n".join("\n".join(p) if any(re.match(r"\s*([-*]\s|>>>|\d+\.\s)", l) for l in p) else " ".join(l.strip() for l in p) for p in paragraphs).strip()


def shown(value):
    if isinstance(value, float):
        return float(f"{value:.6g}")
    if isinstance(value, set):
        return sorted(value)
    return [shown(v) for v in value] if isinstance(value, (list, tuple)) else value


def docstring(doc):
    """Signatures, text, parameters and return value of a docstring of Blender's C or Python code."""
    doc = inspect.cleandoc(doc) if isinstance(doc, str) else ""
    found = {"signatures": [], "arguments": [], "returns": None, "text": ""}
    text, field, fields = [], None, {}
    for line in doc.split("\n"):
        made = re.match(r"\.\. (?:class|method|function|classmethod|staticmethod)::\s*(.+)", line)
        if made and not field:
            found["signatures"].append(made[1].strip())
            continue
        named = re.match(r"\s*:(param|arg|type|return|returns|rtype)\s*([\w*, ]*):\s*(.*)", line)
        if named:
            kind = {"arg": "param", "returns": "return"}.get(named[1], named[1])
            field = (kind, named[2].strip())
            fields[field] = [named[3]]
        elif field and (line.startswith(" ") or not line.strip()):
            fields[field].append(line.strip())
        else:
            field = None
            text.append(line)
    indent = min((len(l) - len(l.lstrip()) for l in text if l.strip()), default=0)
    found["text"] = plain("\n".join(l[indent:] for l in text))
    clean = {k: re.sub(r"\s+", " ", plain(" ".join(v))) for k, v in fields.items()}
    for (kind, name), value in clean.items():
        if kind == "param":
            found["arguments"].append({"name": name, "type": clean.get(("type", name), ""), "description": value})
    found["type"] = clean.get(("type", ""), "")
    if ("rtype", "") in clean or ("return", "") in clean:
        found["returns"] = {"type": clean.get(("rtype", ""), ""), "description": clean.get(("return", ""), "")}
    return found


# --- RNA -------------------------------------------------------------------------------------------------------------------

def bounds(lo, hi):
    """Limits worth showing: not those of the number type itself."""
    return [shown(v) if abs(v) < 2e9 and abs(v) < 1e30 else None for v in (lo, hi)]


def rna_property(p, kind="property"):
    kinds = {"INT": "int", "FLOAT": "float", "BOOLEAN": "bool", "STRING": "str", "ENUM": "enum"}
    out = {"kind": kind, "name": p.identifier, "type": kinds.get(p.type, p.type.lower())}
    default = None
    if p.type in {"INT", "FLOAT", "BOOLEAN"}:
        if p.is_array:
            out["array"] = [n for n in p.array_dimensions if n] or [p.array_length]
            default = shown(list(p.default_array))
        else:
            default = shown(p.default)
        if p.type != "BOOLEAN":
            hard, soft = bounds(p.hard_min, p.hard_max), bounds(p.soft_min, p.soft_max)
            if hard != [None, None]:
                out["range"] = hard
            if soft != hard and soft != [None, None]:
                out["soft_range"] = soft
    elif p.type == "STRING":
        default = p.default
    elif p.type == "ENUM":
        items = list(p.enum_items_static)
        if not items:
            # Its items come from a function that looks at the scene, so there is no list that is always true
            out["dynamic"] = True
        elif len(items) > MANY:
            out["items"] = [[i.identifier] for i in items]
        else:
            out["items"] = [[i.identifier, i.name if i.description in ("", i.name) else i.description] for i in items]
        if p.is_enum_flag:
            out["flag"] = True
            default = sorted(p.default_flag)
        else:
            default = p.default or None
    elif p.type in {"POINTER", "COLLECTION"}:
        fixed = p.fixed_type.identifier if p.fixed_type else "?"
        out["type"] = f"collection of {fixed}" if p.type == "COLLECTION" else fixed
        out["of"] = p.srna.identifier if p.type == "COLLECTION" and p.srna else fixed
    if default is not None:
        out["default"] = default
    for flag, name in ((p.subtype, "subtype"), (getattr(p, "unit", "NONE"), "unit")):
        if flag not in {"NONE", ""}:
            out[name] = flag
    if p.is_readonly:
        out["read_only"] = True
    if p.is_runtime:
        out["from_addon"] = True
    if p.is_deprecated:
        gone = ".".join(str(n) for n in p.deprecated_removal_version[:2])
        out["deprecated"] = f"{p.deprecated_note}{' ' if p.deprecated_note else ''}(to be removed in {gone})"
    out["description"] = p.description
    out["signature"] = signature(out)
    return out


def signature(p):
    of = p["type"] + ("[" + "][".join(str(n) for n in p["array"]) + "]" if "array" in p else "")
    if of == "enum" and "items" in p and len(p["items"]) <= 6:
        of = "enum " + "|".join(i[0] for i in p["items"])
    text = f"{p['name']}: {of}"
    if "default" in p and len(str(p["default"])) < 60:
        text += f" = {p['default']!r}"
    return text


def rna_function(f):
    arguments, returns = [], []
    for p in f.parameters:
        one = rna_property(p, "argument")
        if p.is_output:
            returns.append(one)
        else:
            one["required"] = p.is_required
            if p.is_required:
                one.pop("default", None)
                one["signature"] = signature(one)
            arguments.append(one)
    result = ", ".join(signature({k: v for k, v in r.items() if k != "default"}) for r in returns) or "None"
    return {"kind": "function", "name": f.identifier, "arguments": arguments, "returns": returns, "description": f.description,
            "signature": f"{f.identifier}({', '.join(a['signature'] for a in arguments)}) -> {result}", **({} if f.use_self else {"static": True})}


def own(rna, group):
    above = {i.identifier for i in getattr(rna.base, group)} if rna.base else set()
    return [i for i in getattr(rna, group) if i.identifier not in above and i.identifier != "rna_type"]


def python_member(name, value, origin):
    """A method or property that Blender adds to a type in Python or C, such as Mesh.from_pydata."""
    is_property = isinstance(value, (property, GetSetDescriptorType))
    found = docstring(getattr(value, "__doc__", ""))
    out = {"kind": "swizzle" if re.fullmatch("[wxyz]{2,4}", name) else "property" if is_property else "function", "name": name, "defined_in": origin, "description": found["text"]}
    if is_property:
        out["type"] = found["type"]
        out["signature"] = f"{name}: {out['type']}" if out["type"] else name
        return out
    out["arguments"] = found["arguments"]
    if found["returns"]:
        out["returns"] = [found["returns"]]
    given = found["signatures"]
    if not given:
        try:
            given = [name + str(inspect.signature(value)).replace("(self, ", "(").replace("(self)", "()")]
        except (TypeError, ValueError):
            given = [f"{name}(...)"]
            out["partial"] = "no signature in this build"
    result = found["returns"]["type"] if found["returns"] else ""
    out["signature"] = " | ".join(given) + (f" -> {result}" if result and "->" not in given[-1] else "")
    return out


def python_members(cls):
    origin = "Blender's Python code" if cls.__module__ == "_bpy_types" else "Blender's C code"
    out = []
    for name, value in sorted(vars(cls).items()):
        inner = value.__func__ if isinstance(value, (staticmethod, classmethod)) else value
        if name.startswith("_") or name in {"bl_rna", "bl_rna_get_subclass", "bl_rna_get_subclass_py"}:
            continue
        if isinstance(inner, property) or inspect.isroutine(inner) or inspect.isgetsetdescriptor(inner):
            out.append(python_member(name, inner, origin))
    return out


def types():
    for name in dir(bpy.types):
        cls = getattr(bpy.types, name)
        rna = getattr(cls, "bl_rna", None)
        if UI.search(name) or not inspect.isclass(cls) or (rna and rna.identifier != name):
            continue
        if not rna:  # bpy_struct, bpy_prop_collection and the other bases
            base = next((c.__name__ for c in cls.__mro__[1:] if getattr(bpy.types, c.__name__, None) is c), None)
            yield {"kind": "type", "name": name, **({"base": base} if base else {}), "description": plain(cls.__doc__), "members": python_members(cls)}
            continue
        # Some types get methods from Blender's C code (BlendDataLibraries.load) or its own Python module, there also through a class that has no RNA (Bone)
        above = getattr(bpy.types, rna.base.identifier).__mro__ if rna.base else bpy.types.bpy_struct.__mro__
        extra = {m["name"]: m for c in reversed(cls.__mro__) if c not in above for m in python_members(c)}
        known = set(extra)
        members = [rna_property(p) for p in own(rna, "properties")] + [rna_function(f) for f in own(rna, "functions")]
        yield {"kind": "type", "name": name, "base": rna.base.identifier if rna.base else "bpy_struct", "description": rna.description,
               "members": [m for m in members if m["name"] not in known] + [extra[n] for n in sorted(extra)]}


def operators():
    for module in dir(bpy.ops):
        for name in dir(getattr(bpy.ops, module)):
            rna = getattr(getattr(bpy.ops, module), name).get_rna_type()
            arguments = [rna_property(p, "argument") for p in rna.properties if p.identifier != "rna_type"]
            for argument in arguments:  # the default of a dynamic enum is only in the docstring
                default = re.search(rf"[(, ]{argument['name']}='([^']*)'", getattr(getattr(bpy.ops, module), name).__doc__ or "") if "dynamic" in argument else None
                if default and default[1]:
                    argument["default"] = default[1]
                    argument["signature"] = signature(argument)
            cls = getattr(bpy.types, rna.identifier, None)
            origin = getattr(cls, "__module__", "bpy.types").split(".")[0]
            yield {"kind": "operator", "name": f"bpy.ops.{module}.{name}", "idname": rna.identifier, "description": plain(rna.description),
                   "defined_in": "Blender" if origin in {"bpy", "bl_operators", "_bpy_types", "bl_ui", "startup"} else f"the add-on {origin}", "members": arguments}


def natives():
    """bmesh, mathutils and bpy.props have no RNA, only docstrings."""
    seen = set()
    for path in MODULES:
        module = sys.modules.get(path) or eval(path, {"bpy": bpy, "bmesh": bmesh, "mathutils": mathutils})
        names = []
        for name in dir(module):
            value = getattr(module, name)
            full = f"{path}.{name}"
            if name.startswith("_") or inspect.ismodule(value) or full in seen or full in MODULES:
                continue
            seen.add(full)
            if inspect.isclass(value):
                if value.__module__.startswith("bpy") and not path.startswith("bpy"):
                    continue
                found = docstring(value.__doc__)
                yield {"kind": "class", "name": full, "signature": " | ".join(found["signatures"]) or f"{name}(...)", "description": found["text"],
                       "arguments": found["arguments"], "members": python_members(value)}
            elif path == "bmesh.ops":
                yield bmesh_operator(full, name, value.__doc__ or "")
            elif callable(value):
                made = python_member(name, value, path)
                yield {**made, "name": full, "members": []}
            else:
                continue
            names.append(name)
        yield {"kind": "module", "name": path, "description": plain(module.__doc__) if inspect.ismodule(module) else "", "names": names, "members": []}


def bmesh_operator(full, name, doc):
    lines = doc.strip().split("\n")
    head = re.match(r"(?:BMeshOpFunc )?[\w.]+\((.*)\)$", lines[0])
    arguments = []
    if head:
        # The defaults are Python literals
        for part in re.findall(r"(\w+)(?:=((?:\([^)]*\)|\[[^\]]*\]|\{[^}]*\}|'[^']*'|[^,])+))?(?:, |$)", head[1]):
            one = {"kind": "argument", "name": part[0], "type": "", "description": ""}
            if part[1]:
                one["default"] = part[1]
            one["signature"] = part[0] + (f"={part[1]}" if part[1] else "")
            arguments.append(one)
    result = lines[1].strip().removeprefix("-> ") if len(lines) > 1 else ""
    return {"kind": "function", "name": full, "signature": f"{name}({head[1] if head else '...'})" + (f" -> {result}" if result else ""), "description": "", "members": arguments,
            "partial": "this build has the arguments and their defaults, but no descriptions and not the values that text arguments accept: see the link"}


# --- Nodes -----------------------------------------------------------------------------------------------------------------

def choices(error):
    """The values that Blender lists when it turns one down: enum "?" not found in ('A', 'B')"""
    return re.findall(r"'([^']*)'", str(error).rpartition(" not found in ")[2])


def socket(s, index):
    out = {"index": index, "id": s.identifier, "name": s.name, "type": s.bl_idname, "active": s.enabled and not s.is_unavailable}
    if s.is_multi_input:
        out["multi"] = True
    if hasattr(s, "default_value"):
        value = s.default_value
        if s.bl_idname == "NodeSocketMenu":
            # The items belong to this one socket. Blender names them when it turns down a value that isn't one.
            try:
                s.default_value = "?"
            except TypeError as error:
                out["items"] = choices(error)
        elif not isinstance(value, (bool, int, float, str, type(None))):
            value = [shown(v) for v in value] if hasattr(value, "__len__") else str(value) if not isinstance(value, bpy.types.ID) else value.name
        out["default"] = shown(value)
        rna = s.bl_rna.properties["default_value"]
        if rna.type in {"INT", "FLOAT"} and s.bl_idname.endswith("Factor"):
            out["range"] = [shown(rna.soft_min), shown(rna.soft_max)]
    if s.description:
        out["description"] = s.description
    return out


def sockets(node):
    found = {side: [socket(s, i) for i, s in enumerate(getattr(node, side))] for side in ("inputs", "outputs")}
    for side, those in found.items():
        for s in those:  # node.inputs["Value_001"] works for a Math node, node.inputs["A_Color"] doesn't for a Mix node
            if s["active"] and s["id"] != s["name"] and getattr(node, side).get(s["id"]) is None:
                s["no_id_lookup"] = True
    return found


def is_dynamic(node):
    """Its sockets follow a node group, or items that a script adds, so a new node doesn't show them."""
    if node.bl_idname in {"NodeGroupInput", "NodeGroupOutput"} or any(s.bl_idname == "NodeSocketVirtual" for side in (node.inputs, node.outputs) for s in side):
        return True
    return any(p.identifier == "node_tree" or p.type == "COLLECTION" and p.identifier.endswith("items") for p in node.bl_rna.properties)


def same(a, b):
    key = lambda side: [(s["id"], s["name"], s["type"], s["active"]) for s in side]
    return all(key(a[side]) == key(b[side]) for side in a)


def nodes(by_name):
    """The sockets of every node that is part of Blender, as it is when new, and with each single setting that changes them."""
    trees = [bpy.data.materials.new("API").node_tree, bpy.data.node_groups.new("API", "GeometryNodeTree"), bpy.data.node_groups.new("API", "CompositorNodeTree")]
    plain_node = {p.identifier for p in bpy.types.Node.bl_rna.properties}
    count = 0
    for name, record in by_name.items():
        rna = getattr(getattr(bpy.types, name, None), "bl_rna", None)
        chain = []
        while rna and rna.base:
            rna = rna.base
            chain.append(rna.identifier)
        if "NodeInternal" not in chain:
            continue
        for tree in trees:
            try:
                node = tree.nodes.new(name)
            except RuntimeError:  # a base type, or one for another kind of tree
                continue
            new = sockets(node)
            record["node"] = {"label": node.bl_label, "tree": tree.bl_idname, "settings": {}, **new, "changes": {}}
            if is_dynamic(node):
                record["node"]["dynamic"] = True
            for p in node.bl_rna.properties:
                if p.identifier in plain_node or p.is_readonly or p.type not in {"ENUM", "BOOLEAN"} or getattr(p, "is_array", False) or getattr(p, "is_enum_flag", False):
                    continue
                was = getattr(node, p.identifier)
                record["node"]["settings"][p.identifier] = was
                for value in [i.identifier for i in p.enum_items] if p.type == "ENUM" else [not was]:
                    if value == was:
                        continue
                    other = tree.nodes.new(name)  # a fresh one: setting it back doesn't always restore the sockets
                    try:
                        setattr(other, p.identifier, value)
                        now = sockets(other)
                        if not same(now, new):
                            record["node"]["changes"].setdefault(p.identifier, {})[str(value)] = now
                    except TypeError:
                        pass
                    tree.nodes.remove(other)
            tree.nodes.remove(node)
            count += 1
            break
    return count


# --- This Blender ----------------------------------------------------------------------------------------------------------

def capabilities():
    on = {m.__name__: ".".join(str(v) for v in m.bl_info.get("version", ())) for m in addon_utils.modules() if addon_utils.check(m.__name__)[1]}
    engines = []
    try:
        setattr(bpy.context.scene.render, "engine", "?")  # wrong on purpose: the error lists the right ones
    except TypeError as error:
        engines = choices(error)
    files = {side: sorted(f"{m}.{o}" for m in dir(bpy.ops) for o in dir(getattr(bpy.ops, m)) if (m == f"{side}_scene" or m == f"{side}_mesh" or re.fullmatch(rf"\w+_{side}", o) and m == "wm")) for side in ("import", "export")}
    out = {"blender": bpy.app.version_string, "build": bpy.app.build_hash.decode(), "python": sys.version.split()[0], "cycle": bpy.app.version_cycle, "addons": on, "engines": engines,
           "import": files["import"], "export": files["export"], "build_options": sorted(k for k in dir(bpy.app.build_options) if not k.startswith("_") and getattr(bpy.app.build_options, k) is True)}
    try:
        import _cycles  # pyright: ignore[reportMissingImports]  # only inside Blender
        made = {name: known for name, known in zip(("CUDA", "OPTIX", "HIP", "METAL", "ONEAPI", "HIPRT"), _cycles.get_device_types())}
        chosen = bpy.context.preferences.addons["cycles"].preferences.compute_device_type
        out["cycles"] = {"compiled": [n for n, known in made.items() if known], "chosen": chosen,
                         "found": {n: sorted({d[0] for d in _cycles.available_devices(n) if d[1] != "CPU"}) for n, known in made.items() if known and n != "HIPRT"}}
    except (ImportError, KeyError, AttributeError, TypeError, ValueError) as error:
        out["cycles"] = {"unknown": str(error)}
    return out


def write(counts, about):
    records.sort(key=lambda r: r["name"])
    at = 0
    with open(os.path.join(OUT, "scopes.jsonl"), "wb") as lines, open(os.path.join(OUT, "scopes.tsv"), "wb") as index, open(os.path.join(OUT, "symbols.tsv"), "wb") as symbols:
        def symbol(name, scope, kind, text, of):
            brief = re.sub(r"\s+", " ", of.get("description") or "")[:140]
            symbols.write(("\t".join([name, scope, kind, re.sub(r"\s+", " ", text)[:200], ("(deprecated) " if "deprecated" in of else "") + brief, of.get("search", "")]) + "\n").encode())
        for record in records:
            line = (json.dumps(record, ensure_ascii=False, separators=(",", ":")) + "\n").encode()
            lines.write(line)
            index.write(f"{record['name']}\t{at}\t{len(line)}\n".encode())
            at += len(line)
            node = record.get("node")
            text = f"{node['label']} node" if node else f"base {record['base']}" if "base" in record else f"{len(record['members'])} arguments" if record["kind"] == "operator" else record.get("signature", "")
            symbol(record["name"], record["name"], "node" if node else record["kind"], text, record)
            for member in record["members"]:
                if member["kind"] == "swizzle":
                    continue
                symbol(member["name"], record["name"], member["kind"], member["signature"], member)
    info = {"version": f"{bpy.app.version_string.replace(' ', '-')}-{bpy.app.build_hash.decode()}", "docs": "%d.%d" % bpy.app.version[:2] if bpy.app.version_cycle == "release" else "",
            "counts": counts, "source": "RNA, docstrings and throwaway node trees of this Blender, with factory settings", "missing": [],
            "not_covered": ["panels, menus and other interface classes", "other Python modules, such as bpy.app, gpu or bpy_extras", "add-ons that aren't on by default"], "python_exe": os.path.join(sys.base_prefix, "bin", "python.exe"),
            "modules": MODULES, "profile": sys.argv[1:sys.argv.index("--python")], "capabilities": about}
    with open(os.path.join(OUT, "info.json"), "w", encoding="utf-8") as file:
        json.dump(info, file)


def main():
    about = capabilities()
    records.extend(types())
    kinds = {"types": len(records)}
    by_name = {r["name"]: r for r in records}
    kinds["node_types"] = nodes(by_name)
    made = list(operators())
    kinds["operators"] = len(made)
    records.extend(made)
    made = [n for n in natives() if n["name"] not in by_name]
    kinds["functions_and_classes"] = len(made)
    records.extend(made)
    kinds["members"] = sum(len(r["members"]) for r in records)
    write(kinds, about)
    print("API DONE")


main()
