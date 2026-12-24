"""Reads a Blender script without running it, and compares what is certain with the API data. Started by scripts/blender-api.ps1 with
Blender's own python.exe, so that the grammar is the right one:  python check_script.py <data folder> <file.py>

Certain are: syntax; bpy.ops and bmesh.ops calls written out in full, their keywords, and fixed values for enums; types named in nodes.new("...");
settings and sockets of a node that a variable holds and that is assigned once. Settings are followed from statement to statement; after
branches, loops and calls that may have changed one, it counts as unknown. Everything else is left alone or listed as not checked.
Prints one JSON object: {"findings": [{"line", "level": "error" | "warning" | "unchecked", "text"}], "checked": n}
"""
import ast
import builtins
import difflib
import json
import os
import re
import sys

DATA, FILE = sys.argv[1:3]
NODE = re.compile(r"(Shader|Geometry|Function|Compositor|Texture)Node\w+$")
UNKNOWN = object()  # the value of a setting that can't be told
# What a call can be without reaching a node that it isn't given: Python's own functions, libraries, and methods that lists and Blender's data have
FUNCTIONS = set(dir(builtins)) - {"__import__", "delattr", "eval", "exec", "filter", "map", "next", "setattr"}
LIBRARIES = {"bmesh", "bpy", "mathutils", *sys.stdlib_module_names}
METHODS = {"add", "append", "clear", "copy", "extend", "format", "get", "index", "insert", "items", "join", "keys", "link", "lower", "new", "new_socket", "normalized", "pop", "remove", "replace",
           "split", "startswith", "endswith", "strip", "to_mesh", "unlink", "update", "upper", "values"}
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


def check_call(node, path, mine):
    global checked
    operator = path.startswith("bpy.ops.")
    parts = path.split(".")
    if operator and len(parts) != 4 or not operator and len(parts) != 3:
        return
    checked += 1
    found = record(path)
    if not found:
        family = [n for n in index if n.startswith(path.rpartition(".")[0] + ".") and n.count(".") == path.count(".")] or [n for n in index if n.startswith("bpy.ops.") and n.endswith("." + parts[-1])]
        if ".".join(parts[2:]) in mine["operators"]:
            return
        if operator and mine["registers"]:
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


def own(body):
    """Every part of these statements, but not the insides of the functions and classes that they define."""
    todo = list(body)
    while todo:
        node = todo.pop()
        yield node
        if not isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef, ast.Lambda)):
            todo.extend(ast.iter_child_nodes(node))


def reaches(call, known, bound, quiet):
    """Could this call change the settings of any node?"""
    func = call.func
    path = dotted(func, known)
    if path:
        return path.startswith("bpy.ops.") or path.split(".")[0] not in LIBRARIES
    if isinstance(func, ast.Name):
        return func.id not in quiet and (func.id in bound or func.id not in FUNCTIONS)
    return not isinstance(func, ast.Attribute) or func.attr not in METHODS or getattr(func.value, "id", "") in {"self", "cls"}


def quiet_functions(tree, known, bound):
    """The functions of this file that can't: they set no attribute, and call nothing that could."""
    made = {n.name: n for n in ast.walk(tree) if isinstance(n, ast.FunctionDef) and bound.get(n.name) == 1 and not n.decorator_list}
    quiet = set(made)
    while loud := {name for name in quiet if any(isinstance(n, ast.Attribute) and not isinstance(n.ctx, ast.Load) or isinstance(n, ast.Call) and reaches(n, known, bound, quiet) for n in ast.walk(made[name]))}:
        quiet -= loud
    return quiet


def chain_members(name):
    members = {}
    while name and (one := record(name)):
        for member in one["members"]:
            members.setdefault(member["name"], member)
        name = one.get("base")
    return members


def check_nodes(tree, bound, known, mine):
    global checked
    for node in ast.walk(tree):
        kind = node_type(node)
        if kind and NODE.match(kind):
            checked += 1
            found = record(kind)
            if kind in mine["classes"]:
                continue
            if not found:
                say(node, "error", f"there is no node type {kind}{near(kind, [n for n in index if NODE.match(n)])}")
            elif "node" not in found:
                say(node, "warning", f"{kind} can't be added to a node tree of its usual kind")

    quiet = quiet_functions(tree, known, bound)
    for body in [tree.body, *(n.body for n in ast.walk(tree) if isinstance(n, (ast.FunctionDef, ast.AsyncFunctionDef)))]:
        held = {}
        for node in own(body):
            if isinstance(node, ast.Assign) and len(node.targets) == 1 and isinstance(node.targets[0], ast.Name) and bound.get(node.targets[0].id) == 1:
                kind = node_type(node.value)
                if kind and record(kind) and "node" in record(kind):
                    held[node.targets[0].id] = kind
        if held:
            Scope(body, held, lambda call: reaches(call, known, bound, quiet)).walk(body, {})


class Scope:
    """Follows the nodes that variables hold through the statements of one function, in the order in which they run.

    A state has, for each node made so far, the settings that switch its sockets: {"math": {"operation": "SINE"}}. It is right or UNKNOWN, never a guess:
    branches that differ, blocks that may run never or often, values that aren't literal, and calls that may reach a node all lead to UNKNOWN.
    """

    def __init__(self, body, held, reaches):
        self.held, self.reaches = held, reaches
        # Sockets that the script itself asks for ("X" in node.inputs), and places where it expects a failure or another version of Blender
        self.asked, self.expected = set(), set()
        for node in own(body):
            if isinstance(node, ast.Compare) and any(isinstance(o, (ast.In, ast.NotIn)) for o in node.ops):
                self.asked.add(constant(node.left))
            elif isinstance(node, ast.Try) and any(h.type is None or any(getattr(n, "id", "") in {"KeyError", "IndexError", "LookupError", "Exception", "BaseException"} for n in ast.walk(h.type)) for h in node.handlers) or isinstance(node, ast.If) and any(isinstance(n, ast.Attribute) and n.attr == "version" for n in ast.walk(node.test)):
                self.expected.update(id(n) for part in node.body + ([] if isinstance(node, ast.Try) else node.orelse) for n in ast.walk(part))

    # --- What is known

    def forget(self, state, attribute=None, name=None):
        for one in [name] if name else state:
            for key in state.get(one, ()):
                if attribute in (None, key):
                    state[one][key] = UNKNOWN

    def disturb(self, state, block):
        """These statements run never, once or often, and may stop halfway."""
        for node in own(block):
            self.effect(state, node)

    def effect(self, state, node):
        """What a part of a statement does to the nodes, apart from a plain  node.setting = value."""
        if isinstance(node, ast.Attribute) and not isinstance(node.ctx, ast.Load):
            # Through another name or expression it may be any of them
            self.forget(state, node.attr, node.value.id if isinstance(node.value, ast.Name) and node.value.id in self.held else None)
        elif isinstance(node, (ast.Yield, ast.YieldFrom, ast.Await, ast.ClassDef)) or isinstance(node, ast.Call) and self.reaches(node):
            self.forget(state)

    @staticmethod
    def copy(state):
        return {name: dict(settings) for name, settings in state.items()}

    @staticmethod
    def join(state, others):
        """Goes on with what all of them agree on. A node that only some have made can only be used after those."""
        for name in {n for o in others for n in o}:
            those = [o[name] for o in others if name in o]
            state[name] = {key: value if all(o[key] == value for o in those) else UNKNOWN for key, value in those[0].items()}

    # --- In the order in which it runs

    def walk(self, block, state):
        for node in block:
            if isinstance(node, (ast.FunctionDef, ast.AsyncFunctionDef)):
                continue
            if isinstance(node, ast.If):
                self.visit(node.test, state)
                yes, no = self.copy(state), self.copy(state)
                self.walk(node.body, yes)
                self.walk(node.orelse, no)
                self.join(state, [yes, no])
            elif isinstance(node, (ast.With, ast.AsyncWith)):
                for item in node.items:
                    self.visit(item, state)
                self.walk(node.body, state)
                self.disturb(state, [node])
            elif isinstance(node, (ast.For, ast.AsyncFor, ast.While, ast.Try, ast.TryStar, ast.Match)):
                if isinstance(node, (ast.For, ast.AsyncFor)):
                    self.visit(node.iter, state)
                elif isinstance(node, ast.Match):
                    self.visit(node.subject, state)
                ends = []
                if isinstance(node, (ast.Try, ast.TryStar)):
                    ends.append(self.copy(state))
                    self.walk(node.body, ends[0])
                self.disturb(state, [node])
                if isinstance(node, ast.While):
                    self.visit(node.test, state)
                blocks = [node.orelse, *(h.body for h in node.handlers), node.finalbody] if isinstance(node, (ast.Try, ast.TryStar)) else [c.body for c in node.cases] if isinstance(node, ast.Match) else [node.body, node.orelse]
                for one in blocks:
                    ends.append(self.copy(state))
                    self.walk(one, ends[-1])
                self.join(state, [state, *ends])
                self.disturb(state, [node])
            elif isinstance(node, (ast.Assign, ast.AnnAssign)) and node.value:
                self.visit(node.value, state)
                for target in node.targets if isinstance(node, ast.Assign) else [node.target]:
                    self.store(target, node.value, state)
            else:
                self.visit(node, state)

    def visit(self, node, state):
        if isinstance(node, (ast.Lambda, ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)):
            self.effect(state, node)
            return
        if isinstance(node, (ast.ListComp, ast.SetComp, ast.DictComp, ast.GeneratorExp)):
            self.disturb(state, [node])
        for child in ast.iter_child_nodes(node):
            self.visit(child, state)
        if isinstance(node, ast.Subscript):
            self.access(node, state)
        self.effect(state, node)

    def store(self, target, value, state):
        global checked
        if isinstance(target, ast.Name) and target.id in self.held and node_type(value):
            about = record(self.held[target.id])["node"]
            state[target.id] = {key: about["settings"][key] for key in about["changes"]}
            return
        if not (isinstance(target, ast.Attribute) and isinstance(target.value, ast.Name) and target.value.id in self.held):
            self.visit(target, state)
            return
        name, kind, key = target.value.id, self.held[target.value.id], target.attr
        checked += 1
        members = chain_members(kind)
        if key not in members:
            say(target, "warning", f"{kind} has no setting {key}{near(key, members)}")
            return
        check_value(target, value, members[key], f"{key} of {kind}")
        settings = state.get(name, {})
        if key not in settings:
            return
        changes = record(kind)["node"]["changes"]
        if settings[key] is UNKNOWN or str(settings[key]) in changes[key]:
            # A second change: the first may have moved other settings along (data_type of a Compare node does)
            for other in settings:
                settings[other] = UNKNOWN
        new = constant(value)
        fits = isinstance(new, bool) if members[key]["type"] == "bool" else isinstance(new, str) and new in {record(kind)["node"]["settings"][key], *changes[key], *(i[0] for i in members[key].get("items", []))}
        settings[key] = new if fits else UNKNOWN

    def access(self, node, state):
        """node.inputs["Name"], node.outputs[0]"""
        global checked
        if not (isinstance(node.value, ast.Attribute) and node.value.attr in {"inputs", "outputs"} and isinstance(node.value.value, ast.Name) and node.value.value.id in self.held):
            return
        name, side, wanted = node.value.value.id, node.value.attr, constant(node.slice)
        if isinstance(wanted, bool) or not isinstance(wanted, (str, int)):
            return
        checked += 1
        kind = self.held[name]
        about = record(kind)["node"]
        if about.get("dynamic"):
            say(node, "unchecked", f"{kind}: its {side} depend on a node group or on added items")
            return
        changes = about["changes"]
        everything = [about[side], *(c[side] for values in changes.values() for c in values.values())]
        expected = wanted in self.asked or id(node) in self.expected
        if isinstance(wanted, int):
            if wanted >= max(len(s) for s in everything) or wanted < -max(len(s) for s in everything):
                say(node, "unchecked" if expected else "error", f"{kind} has only {len(about[side])} {side}")
            return
        names = {s["name"] for sockets in everything for s in sockets} | {s["id"] for sockets in everything for s in sockets}
        if wanted not in names:
            say(node, "unchecked" if expected else "error", f"{kind} has no {side[:-1]} called '{wanted}'{', but the script allows for that' if expected else near(wanted, names)}")
            return
        settings = state.get(name)
        if settings is None or expected:  # not made yet, as far as this reading goes
            return
        # Blender finds only sockets that are switched on, by name and most also by id. The data has the sockets for one changed setting at a time.
        on = lambda sockets: any(s["active"] and (wanted == s["name"] or wanted == s["id"] and not s.get("no_id_lookup")) for s in sockets[side])
        unsure = [key for key, value in settings.items() if value is UNKNOWN]
        moved = [key for key, value in settings.items() if value is not UNKNOWN and str(value) in changes[key]]
        shown = ", ".join(f"{key} = {settings[key]}" for key in moved)
        if not unsure and len(moved) < 2:
            if not on(changes[moved[0]][str(settings[moved[0]])] if moved else about):
                say(node, "warning", f"{kind} with {shown or 'its default settings'}: looking up the {side[:-1]} '{wanted}' fails here: it is switched off{' or can only be found by its name' if any(s['id'] == wanted and s.get('no_id_lookup') for s in everything[0] + sum(everything[1:], [])) else ''}")
        elif not all(on(s) for s in [about, *(changes[key][str(settings[key])] for key in moved), *(s for key in unsure for s in changes[key].values())]):
            say(node, "unchecked", f"{kind}: whether the {side[:-1]} '{wanted}' is switched on depends on {' and '.join(unsure)}, which can't be told here" if unsure else
                f"{kind} with {shown}: whether the {side[:-1]} '{wanted}' is switched on isn't in the data, which has one changed setting at a time")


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
    mine = {"operators": {constant(n.value) for n in texts}, "classes": {constant(n.value) for n in texts} | {n.name for n in ast.walk(tree) if isinstance(n, ast.ClassDef)},
           "registers": any(isinstance(n, ast.Attribute) and n.attr in {"addon_enable", "enable", "register_class", "register_classes_factory"} for n in ast.walk(tree))}
    for node in ast.walk(tree):
        if isinstance(node, ast.Call):
            path = dotted(node.func, known)
            if path and path.startswith(("bpy.ops.", "bmesh.ops.")):
                check_call(node, path, mine)
        elif isinstance(node, ast.Attribute):
            path = dotted(node, known) or ""
            if re.fullmatch(r"bpy\.props\.\w+", path) and path not in index:
                say(node, "error", f"there is no {path}{near(path, [n for n in index if n.startswith('bpy.props.')])}")
    check_nodes(tree, bound, known, mine)


main()
findings.sort(key=lambda f: f["line"])
print(json.dumps({"findings": [f for i, f in enumerate(findings) if f not in findings[:i]], "checked": checked}))
