extends SceneTree
## Writes what api.ps1 reads. Started by it, in a private folder:
##   godot --headless --path <dir> --script api_extract.gd -- --docs=<editor_doc_cache.res> --dump=<extension_api.json> --out=<dir>
## The docs cache is the engine's complete documentation, merged by the engine itself while it writes the dump. The dump has
## the native signatures, and is the fallback: it lacks property defaults, deprecations and what only GDScript has.
## (--doctool isn't used: on an empty folder it writes signatures without any description.)

const KINDS := {"methods": "method", "constructors": "constructor", "operators": "operator", "annotations": "annotation", "signals": "signal"}

var _class_names := {}
var _tags := RegEx.create_from_string("\\[(/?[bui]|/?kbd|/?center|/?url|br|lb|rb|/?code|code skip-lint|url=[^\\]]*|(?:method|member|signal|constant|enum|param|annotation|constructor|operator|theme_item) [^\\]]+|@?[A-Za-z]\\w*)\\]")
var _blocks := RegEx.create_from_string("(?s)\\[codeblocks\\].*?\\[/codeblocks\\]|\\[codeblock[^\\]]*\\].*?\\[/codeblock\\]")
var _gdscript := RegEx.create_from_string("(?s)\\[(?:gdscript|codeblock)(?: [^\\]]*)?\\](.*?)\\[/(?:gdscript|codeblock)\\]")
var _spaces := RegEx.create_from_string("\\s+")


func _initialize() -> void:
	var given := {}
	for arg: String in OS.get_cmdline_user_args():
		given[arg.get_slice("=", 0)] = arg.substr(arg.find("=") + 1)
	var dump: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(given["--dump"]))
	var classes := _from_docs(given["--docs"])
	var complete := classes.size() > 0
	if not complete:
		classes = _from_dump(dump)
	for entry: Dictionary in classes:
		_class_names[entry.name] = true
	classes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.name < b.name)

	var out: String = given["--out"]
	var records := FileAccess.open(out + "/scopes.jsonl", FileAccess.WRITE)
	var index := FileAccess.open(out + "/scopes.tsv", FileAccess.WRITE)
	var symbols := FileAccess.open(out + "/symbols.tsv", FileAccess.WRITE)
	var native := _native(dump)
	var count := 0
	for entry: Dictionary in classes:
		var record := _record(entry, native.get(entry.name, {}))
		var start := records.get_position()
		records.store_string(JSON.stringify(record, "", false) + "\n")
		index.store_string("%s\t%d\t%d\n" % [record.name, start, records.get_position() - start])
		_index(symbols, record.name, record.name, "class", ("inherits " + record.inherits) if record.has("inherits") else "", record)
		for member: Dictionary in record.members:
			_index(symbols, member.name, record.name, member.kind, member.signature, member)
		count += record.members.size()
	var version := Engine.get_version_info()
	var info := {
		"version": "%d.%d%s.%s.%s.%s" % [version.major, version.minor, ".%d" % version.patch if version.patch else "", version.status, version.build, str(version.hash).left(9)],
		"docs": "%d.%d" % [version.major, version.minor] if version.status == "stable" else "",
		"counts": {"classes": classes.size(), "members": count},
		"source": "the documentation that the engine itself holds" if complete else "the engine's API dump",
		"missing": [] if complete else ["GDScript's own functions, constants and annotations, and Variant", "operators", "theme items", "property defaults", "project, editor and import settings and other properties with a / in their name",
			"free() and the virtual methods of Object such as _init", "deprecated and experimental marks"],
		"not_covered": ["GDScript keywords", "the game's own classes and addons"],
	}
	FileAccess.open(out + "/info.json", FileAccess.WRITE).store_string(JSON.stringify(info))
	print("API DONE")
	quit()


func _from_docs(path: String) -> Array:
	if not FileAccess.file_exists(path):
		return []
	var cache := ResourceLoader.load(path)
	var found: Variant = cache.get_meta("classes", []) if cache else []
	# An editor-internal format: anything unexpected means the documented dump is used instead
	if not found is Array or found.size() < 500 or not found[0] is Dictionary or not found[0].has("name") or not found[0].has("description"):
		return []
	return found.filter(func(entry: Dictionary) -> bool: return entry.name and not entry.get("is_script_doc", false))


# The dump, in the shape of the docs cache
func _from_dump(dump: Dictionary) -> Array:
	var convert_method := func(from: Dictionary) -> Dictionary:
		var words: PackedStringArray = []
		for word: String in ["virtual", "const", "vararg", "static"]:
			if from.get("is_" + word, false):
				words.append(word)
		var arguments: Array = from.get("arguments", []).map(func(a: Dictionary) -> Dictionary: return {"name": a.name, "type": _plain(a.type), "default_value": a.get("default_value", "")}.merged({"enumeration": _enum_of(a.type)}))
		var result: String = from.get("return_type", from.get("return_value", {}).get("type", "void"))
		return {"name": from.name, "return_type": _plain(result), "return_enum": _enum_of(result), "arguments": arguments, "qualifiers": " ".join(words), "description": from.get("description", "")}
	var constants := func(from: Dictionary) -> Array:
		var all: Array = from.get("constants", from.get("global_constants", [])).map(func(c: Dictionary) -> Dictionary: return {"name": c.name, "value": str(c.value), "description": c.get("description", "")})
		for group: Dictionary in from.get("enums", from.get("global_enums", [])):
			for c: Dictionary in group.values:
				all.append({"name": c.name, "value": str(int(c.value)), "enumeration": group.name, "is_bitfield": group.get("is_bitfield", false), "description": c.get("description", "")})
		return all
	var classes := [{"name": "@GlobalScope", "description": "", "methods": dump.utility_functions.map(convert_method), "constants": constants.call(dump),
		"properties": dump.singletons.map(func(s: Dictionary) -> Dictionary: return {"name": s.name, "type": s.type, "description": ""})}]
	for from: Dictionary in dump.classes + dump.builtin_classes:
		classes.append({
			"name": from.name, "inherits": from.get("inherits", ""), "api_type": from.get("api_type", ""), "brief_description": from.get("brief_description", ""), "description": from.get("description", ""),
			"methods": from.get("methods", []).map(convert_method), "signals": from.get("signals", []).map(convert_method), "constants": constants.call(from),
			"properties": from.get("properties", from.get("members", [])).map(func(p: Dictionary) -> Dictionary: return {"name": p.name, "type": _plain(p.type), "setter": p.get("setter", ""), "getter": p.get("getter", ""), "description": p.get("description", "")}),
			"constructors": from.get("constructors", []).map(func(c: Dictionary) -> Dictionary: return convert_method.call(c.merged({"name": from.name, "return_type": from.name}))),
		})
	return classes


func _plain(type: String) -> String:
	if type.begins_with("typedarray::"):
		return type.get_slice("::", 1).get_slice(":", type.get_slice("::", 1).get_slice_count(":") - 1) + "[]"
	return "int" if _enum_of(type) else type


func _enum_of(type: String) -> String:
	return type.get_slice("::", 1) if type.begins_with("enum::") or type.begins_with("bitfield::") else ""


# What a GDExtension calls: the method's hash, and the argument types where they differ from GDScript's
func _native(dump: Dictionary) -> Dictionary:
	var all := {}
	for from: Dictionary in dump.classes + dump.builtin_classes + [{"name": "@GlobalScope", "methods": dump.utility_functions}]:
		var methods := {}
		for method: Dictionary in from.get("methods", []):
			var parts: PackedStringArray = []
			for argument: Dictionary in method.get("arguments", []):
				if argument.get("meta", ""):
					parts.append("%s: %s" % [argument.name, argument.meta])
			if method.get("return_value", {}).get("meta", ""):
				parts.append("returns " + method.return_value.meta)
			methods[method.name] = ("hash %d" % method.hash if method.has("hash") else "no hash") + ("; " + ", ".join(parts) if parts else "")
		all[from.name] = methods
	return all


func _record(entry: Dictionary, native: Dictionary) -> Dictionary:
	var record := {"kind": "class", "name": entry.name}
	if entry.get("inherits", ""):
		record.inherits = entry.inherits
	if entry.get("api_type", "") == "editor":
		record.editor_only = true
	record.brief = _clean(entry.get("brief_description", ""))
	record.description = _clean(entry.get("description", ""))
	_marks(entry, record)
	var own_enums := {}
	for constant: Dictionary in entry.get("constants", []):
		if constant.get("enumeration", ""):
			own_enums[constant.enumeration] = true

	var members: Array[Dictionary] = []
	for group: String in KINDS:
		for from: Dictionary in entry.get(group, []):
			var arguments: Array[Dictionary] = []
			var shown: PackedStringArray = []
			for a: Dictionary in from.get("arguments", []):
				var argument := {"name": a.name, "type": _type(a, entry.name, own_enums)}
				if a.get("default_value", ""):
					argument.default = a.default_value
				arguments.append(argument)
				shown.append("%s: %s%s" % [argument.name, argument.type, " = " + argument.default if argument.has("default") else ""])
			var words: PackedStringArray = from.get("qualifiers", "").split(" ", false)
			if words.has("vararg"):
				shown.append("...")
			var member := {"kind": KINDS[group], "name": from.name}
			var result := _type({"type": from.get("return_type", ""), "enumeration": from.get("return_enum", "")}, entry.name, own_enums)
			var head := ""
			for word: String in ["static", "virtual", "required"]:
				if words.has(word):
					head += word + " "
			if group == "operators":
				var right: String = arguments[0].type if arguments else ""
				member.signature = ("%s %s %s" % [entry.name, from.name.trim_prefix("operator "), right]).strip_edges() + " -> " + result
			else:
				member.signature = "%s%s(%s)" % [head, from.name, ", ".join(shown)]
				if group == "methods" or group == "constructors":
					member.signature += " -> " + result
					member.returns = result
			member.arguments = arguments
			if words:
				member.qualifiers = " ".join(words)
			if group == "methods" and native.has(from.name):
				member.native = native[from.name]
			_finish(from, member, members)

	for from: Dictionary in entry.get("properties", []):
		var member := {"kind": "singleton" if entry.name == "@GlobalScope" else "property", "name": from.name, "type": _type(from, entry.name, own_enums)}
		if from.get("default_value", ""):
			member.default = from.default_value
		member.signature = "%s: %s%s" % [member.name, member.type, " = " + member.default if member.has("default") else ""]
		if from.get("setter", ""):
			member.setter = from.setter
		if from.get("getter", ""):
			member.getter = from.getter
		if not from.get("setter", "") and from.get("getter", ""):
			member.read_only = true
		if from.get("overridden", false):
			member.overrides = from.get("overrides", "")
		_finish(from, member, members)

	for from: Dictionary in entry.get("theme_properties", []):
		var member := {"kind": "theme " + from.get("data_type", "item"), "name": from.name, "type": from.type}
		if from.get("default_value", ""):
			member.default = from.default_value
		member.signature = "%s: %s%s" % [member.name, member.type, " = " + member.default if member.has("default") else ""]
		_finish(from, member, members)

	var enums := {}
	for from: Dictionary in entry.get("constants", []):
		var member := {"kind": "constant", "name": from.name, "value": from.get("value", "")}
		member.signature = "%s = %s" % [from.name, member.value]
		var group: String = from.get("enumeration", "")
		if group:
			member.enum = group
			if not enums.has(group):
				enums[group] = {"kind": "enum", "name": group, "bitfield": from.get("is_bitfield", false), "values": []}
			enums[group].values.append([from.name, member.value])
		_finish(from, member, members)
	for group: String in enums:
		enums[group].signature = "%s (%s%d values)" % [group, "bit field, " if enums[group].bitfield else "", enums[group].values.size()]
		_finish(entry.get("enums", {}).get(group, {}), enums[group], members)
	record.members = members
	return record


func _finish(from: Dictionary, member: Dictionary, members: Array[Dictionary]) -> void:
	member.description = _clean(from.get("description", ""))
	_marks(from, member)
	members.append(member)


# The engine leaves "deprecated" and "experimental" out unless they are set, and then the text may still be empty
func _marks(from: Dictionary, to: Dictionary) -> void:
	for mark: String in ["deprecated", "experimental"]:
		if from.has(mark) or from.get("is_" + mark, false):
			to[mark] = _clean(str(from.get(mark, "")))
	if from.get("keywords", ""):
		to.keywords = from.keywords


# An enum is named as code would: Control.FocusMode, or Key for a global one
func _type(from: Dictionary, owner: String, own_enums: Dictionary) -> String:
	var named: String = from.get("enumeration", "")
	if not named:
		return from.get("type", "")
	return owner + "." + named if own_enums.has(named) and not owner.begins_with("@") else named


func _index(file: FileAccess, name: String, scope: String, kind: String, signature: String, of: Dictionary) -> void:
	var brief: String = of.get("brief", "")
	if not brief:
		brief = of.description.get_slice("\n", 0).get_slice(". ", 0)
	if of.has("deprecated"):
		brief = "(deprecated) " + brief
	var line: Array[String] = [name, scope, kind, signature.left(200), brief.left(140), of.get("keywords", "")]
	file.store_string("\t".join(line.map(func(part: String) -> String: return _spaces.sub(part, " ", true))) + "\n")


# BBCode to plain text. Code examples become ``` blocks, GDScript only.
func _clean(text: String) -> String:
	text = text.strip_edges()
	if not text:
		return ""
	# The indentation of the source file, which every line but the first still has
	var indent := ""
	for line: String in text.split("\n").slice(1):
		if line.strip_edges():
			indent = line.left(line.length() - line.lstrip("\t").length())
			break
	if indent:
		text = text.replace("\n" + indent, "\n")
	if not text.contains("["):
		return text
	var result := ""
	var at := 0
	for block: RegExMatch in _blocks.search_all(text):
		result += _untag(text.substr(at, block.get_start() - at))
		var code := _gdscript.search(block.get_string())
		if code:
			result += "```\n" + code.get_string(1).strip_edges(false, true).trim_prefix("\n").replace("[lb]", "[").replace("[rb]", "]") + "\n```"
		at = block.get_end()
	return (result + _untag(text.substr(at))).strip_edges()


func _untag(text: String) -> String:
	var result := ""
	var at := 0
	var code := false
	for found: RegExMatch in _tags.search_all(text):
		var tag := found.get_string(1)
		var instead := ""
		if tag == "/code":
			code = false
			instead = "`"
		elif code:
			continue
		elif tag == "code" or tag == "code skip-lint":
			code = true
			instead = "`"
		elif tag == "lb" or tag == "rb":
			instead = "[" if tag == "lb" else "]"
		elif tag == "br":
			instead = "\n"
		elif tag.contains(" "):
			instead = tag.get_slice(" ", 1) + ("()" if tag.begins_with("method ") else "")
		elif not tag.begins_with("/") and not tag.begins_with("url") and not tag in ["b", "u", "i", "kbd", "center"]:
			if not _class_names.has(tag):
				continue
			instead = tag
		result += text.substr(at, found.get_start() - at) + instead
		at = found.get_end()
	return result + text.substr(at)
