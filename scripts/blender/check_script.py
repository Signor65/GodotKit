"""Reads a Blender script without running it, and compares what is certain with the API data. Started by scripts/blender-api.ps1 with
Blender's own python.exe, so that the grammar is the right one:  python check_script.py <data folder> <file.py>

Certain are: syntax; bpy.ops and bmesh.ops calls written out in full, their keywords, and fixed values for enums; types named in nodes.new("...");
settings and sockets of a node that a variable holds and that is assigned once. Everything else is left alone or listed as not checked.
Prints one JSON object: {"findings": [{"line", "level": "error" | "warning" | "unchecked", "text"}], "checked": n}
"""
import ast
import difflib
import json
import os
import re
import sys

DATA, FILE = sys.argv[1:3]
NODE = re.compile(r"(Shader|Geometry|Function|Compositor|Texture)Node\w+$")
findings, checked = [], 0

with open(os.path.join(DATA, "scopes.tsv"), encoding="utf-8") as file:
    index = {name: (int(at), int(size)) for name, at, size in (line.rstrip("\n").split("\t") for line in file)}
records = open(os.path.join(DATA, "scopes.jsonl"), "rb")
loaded = {}


def record(name):
    if name not in loaded:
        if name in index:
            records.seek(index[name][0])
            loaded[name] = json.loads(records.read(index[name][1]))
        else:
            loaded[name] = None
    return loaded[name]


def say(node, level, text):
    findings.append({"line": node.lineno, "level": level, "text": text})


def near(name, names, prefix=""):
    found = difflib.get_close_matches(name, list(names), 1, 0.6)
    return f"; did you mean {prefix}{found[0]}?" if found else ""


def constant(node):
    return node.value if isinstance(node, ast.Constant) else None


def bindings(tree):
    """How often each name gets a value anywhere in the file, imports aside."""
    count = {}
    for node in ast.walk(tree):
        names = []
        if isinstance(node, ast.Name) and isinstance(node.ctx, (ast.Store, ast.Del)):
            names = [node.id]
        elif isinstance(node, ast.arg):
            names = [node.arg]
        elif isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            names = [node.name]
        elif isinstance(node, (ast.Global, ast.Nonlocal)):
            names = node.names * 2
        elif isinstance(node, ast.ExceptHandler) and node.name:
            names = [node.name]
        elif isinstance(node, (ast.MatchAs, ast.MatchStar)) and node.name:
            names = [node.name]
        for name in names:
            count[name] = count.get(name, 0) + 1
    return count


def aliases(tree, bound):
    """Local names of modules, and x = bpy.ops style shortcuts. A name that is also something else isn't certain."""
    found = {}
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            for one in node.names:
                found.setdefault(one.asname or one.name.split(".")[0], set()).add(one.name if one.asname else one.name.split(".")[0])
        elif isinstance(node, ast.ImportFrom) and node.module and not node.level:
            for one in node.names:
                found.setdefault(one.asname or one.name, set()).add(f"{node.module}.{one.name}")
    known = {name: paths.pop() for name, paths in found.items() if len(paths) == 1 and name not in bound}
    for node in ast.walk(tree):
        if isinstance(node, ast.Assign) and len(node.targets) == 1 and isinstance(node.targets[0], ast.Name) and bound.get(node.targets[0].id) == 1:
            path = dotted(node.value, known)
            if path and path.startswith(("bpy.ops", "bmesh.ops", "bpy.types")):
                known[node.targets[0].id] = path
    return known


def dotted(node, known):
    parts = []
    while isinstance(node, ast.Attribute):
        parts.append(node.attr)
        node = node.value
    return ".".join([known[node.id], *reversed(parts)]) if isinstance(node, ast.Name) and node.id in known else None


def check_value(node, value, argument, where):
    """A literal for an enum whose values are fixed."""
    if argument["type"] != "enum":
        return
    values = [value]
    if argument.get("flag") and isinstance(value, ast.Set):
        values = value.elts
    for one in values:
        text = constant(one)
        if "items" not in argument:
            say(node, "unchecked", f"{where}: its values depend on the scene or an add-on")
            return
        if isinstance(text, str) and text not in (names := [i[0] for i in argument["items"]]):
            listed = ", ".join(names) if len(names) <= 12 else f"{len(names)} values"
            say(node, "error", f"{where} can't be '{text}'{near(text, names)} ({listed})")


def check_call(node, path, own):
    global checked
    operator = path.startswith("bpy.ops.")
    parts = path.split(".")
    if operator and len(parts) != 4 or not operator and len(parts) != 3:
        return
    checked += 1
    found = record(path)
    if not found:
        family = [n for n in index if n.startswith(path.rpartition(".")[0] + ".") and n.count(".") == path.count(".")] or [n for n in index if n.startswith("bpy.ops.") and n.endswith("." + parts[-1])]
        if ".".join(parts[2:]) in own["operators"]:
            return
        if operator and own["registers"]:
            say(node, "unchecked", f"{path} isn't part of Blender; this script registers classes or enables an add-on, which may provide it")
        else:
            say(node, "error", f"there is no {path} with factory settings{near(path, family)}")
        return
    known = {m["name"]: m for m in found["members"]}
    for keyword in node.keywords:
        if keyword.arg is None:
            say(node, "unchecked", f"{path}: arguments passed with **")
        elif keyword.arg not in known:
            say(keyword.value, "error", f"{path} has no argument {keyword.arg}{near(keyword.arg, known)}")
        elif operator:
            check_value(keyword.value, keyword.value, known[keyword.arg], f"{keyword.arg} of {path}")


def node_type(call):
    """The literal in something.nodes.new("...")"""
    if not (isinstance(call, ast.Call) and isinstance(call.func, ast.Attribute) and call.func.attr == "new"):
        return None
    owner = call.func.value
    if (owner.attr if isinstance(owner, ast.Attribute) else getattr(owner, "id", "")) != "nodes":
        return None
    given = call.args[0] if call.args else next((k.value for k in call.keywords if k.arg == "type"), None)
    text = constant(given) if given is not None else None
    return text if isinstance(text, str) else None


def functions(tree):
    """The module and every function, each with the statements that are its own."""
    def own(body):
        todo = list(body)
        while todo:
            node = todo.pop()
            if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef, ast.Lambda)):
                continue
            yield node
            todo.extend(ast.iter_child_nodes(node))
    yield list(own(tree.body))
    for node in ast.walk(tree):
        if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)):
            yield list(own(node.body))


def chain_members(name):
    members = {}
    while name and (one := record(name)):
        for member in one["members"]:
            members.setdefault(member["name"], member)
        name = one.get("base")
    return members


def check_nodes(tree, bound, own):
    global checked
    for node in ast.walk(tree):
        kind = node_type(node)
        if kind and NODE.match(kind):
            checked += 1
            found = record(kind)
            if kind in own["classes"]:
                continue
            if not found:
                say(node, "error", f"there is no node type {kind}{near(kind, [n for n in index if NODE.match(n)])}")
            elif "node" not in found:
                say(node, "warning", f"{kind} can't be added to a node tree of its usual kind")

    for statements in functions(tree):
        held = {}
        for node in statements:
            if isinstance(node, ast.Assign) and len(node.targets) == 1 and isinstance(node.targets[0], ast.Name) and bound.get(node.targets[0].id) == 1:
                kind = node_type(node.value)
                if kind and record(kind) and "node" in record(kind):
                    held[node.targets[0].id] = kind
        if held:
            check_held(statements, held)


def check_held(statements, held):
    global checked
    settings, unsure = {name: {} for name in held}, set()
    for node in statements:
        if isinstance(node, ast.Assign):
            for target in node.targets:
                if isinstance(target, ast.Attribute) and isinstance(target.value, ast.Name) and target.value.id in held:
                    name, kind = target.value.id, held[target.value.id]
                    checked += 1
                    member = chain_members(kind).get(target.attr)
                    if not member:
                        say(target, "warning", f"{kind} has no setting {target.attr}{near(target.attr, chain_members(kind))}")
                        continue
                    check_value(target, node.value, member, f"{target.attr} of {kind}")
                    if target.attr in record(kind)["node"]["settings"]:
                        if isinstance(node.value, ast.Constant) and target.attr not in settings[name]:
                            settings[name][target.attr] = node.value.value
                        else:
                            unsure.add(name)
        elif isinstance(node, ast.Call):  # setattr, or a function that may change the node
            for argument in [*node.args, *(k.value for k in node.keywords)]:
                if isinstance(argument, ast.Name) and argument.id in held:
                    unsure.add(argument.id)
    for node in statements:
        if not (isinstance(node, ast.Subscript) and isinstance(node.value, ast.Attribute) and node.value.attr in {"inputs", "outputs"} and isinstance(node.value.value, ast.Name) and node.value.value.id in held):
            continue
        name, side, wanted = node.value.value.id, node.value.attr, constant(node.slice)
        if wanted is None or isinstance(wanted, bool) or not isinstance(wanted, (str, int)):
            continue
        checked += 1
        kind = held[name]
        about = record(kind)["node"]
        if about.get("dynamic"):
            say(node, "unchecked", f"{kind}: its {side} depend on a node group or on added items")
            continue
        # Only the settings that switch sockets, and what the data has for one of them at a time
        changed = {k: v for k, v in settings[name].items() if str(v) in about["changes"].get(k, {})}
        now = about if not changed else None if len(changed) > 1 else next(about["changes"][k][str(v)] for k, v in changed.items())
        everything = [about[side], *(c[side] for values in about["changes"].values() for c in values.values())]
        if isinstance(wanted, int):
            if wanted >= max(len(s) for s in everything) or wanted < -max(len(s) for s in everything):
                say(node, "error", f"{kind} has only {len(about[side])} {side}")
            continue
        names = {s[key] for sockets in everything for s in sockets for key in ("name", "id")}
        if wanted not in names:
            say(node, "error", f"{kind} has no {side[:-1]} called '{wanted}'{near(wanted, names)}")
            continue
        if name in unsure or now is None:
            continue
        # Blender finds only sockets that are switched on: by name the first one, else by id
        if not any(s["active"] and wanted in (s["name"], s["id"]) for s in now[side]):
            setting = ", ".join(f"{k} = {v}" for k, v in changed.items()) or "its default settings"
            say(node, "warning", f"{kind} with {setting}: the {side[:-1]} '{wanted}' is switched off, so looking it up fails")


def main():
    with open(FILE, "rb") as file:
        source = file.read()
    try:
        tree = ast.parse(source, os.path.basename(FILE))
    except (SyntaxError, ValueError) as error:
        findings.append({"line": getattr(error, "lineno", None) or 1, "level": "error", "text": f"syntax: {getattr(error, 'msg', None) or error}"})
        return
    bound = bindings(tree)
    known = aliases(tree, bound)
    texts = [n for n in ast.walk(tree) if isinstance(n, ast.Assign) and any(getattr(t, "id", "") == "bl_idname" for t in n.targets) and isinstance(constant(n.value), str)]
    own = {"operators": {constant(n.value) for n in texts}, "classes": {constant(n.value) for n in texts} | {n.name for n in ast.walk(tree) if isinstance(n, ast.ClassDef)},
           "registers": any(isinstance(n, ast.Attribute) and n.attr in {"addon_enable", "enable", "register_class", "register_classes_factory"} for n in ast.walk(tree))}
    for node in ast.walk(tree):
        if isinstance(node, ast.Call):
            path = dotted(node.func, known)
            if path and path.startswith(("bpy.ops.", "bmesh.ops.")):
                check_call(node, path, own)
        elif isinstance(node, ast.Attribute):
            path = dotted(node, known) or ""
            if re.fullmatch(r"bpy\.props\.\w+", path) and path not in index:
                say(node, "error", f"there is no {path}{near(path, [n for n in index if n.startswith('bpy.props.')])}")
    check_nodes(tree, bound, own)


main()
findings.sort(key=lambda f: f["line"])
print(json.dumps({"findings": [f for i, f in enumerate(findings) if f not in findings[:i]], "checked": checked}))
