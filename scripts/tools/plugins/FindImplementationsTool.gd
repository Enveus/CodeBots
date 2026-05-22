class_name FindImplementationsTool
extends ToolPlugin

## find_implementations(class_pattern) — find all .gd scripts whose class_name
## or extends matches the given pattern. Supports plain substring (case-insensitive)
## or regex when the pattern is wrapped with /.../. Reads from the code index when
## available, falls back to a fresh scan if the index is empty.

var _code_index: CodeIndex

func _init(code_index: CodeIndex) -> void:
	_code_index = code_index

func plugin_name() -> String:
	return "find_implementations"

func schema() -> Dictionary:
	return {
		"name": "find_implementations",
		"description": "Find all GDScript files whose class_name or extends-base matches a pattern. Use plain substring (e.g. 'ToolPlugin') or wrap with slashes for regex (e.g. '/.*Workflow$/'). Returns rel-path, class_name, and extends-base for each hit. Critical for understanding inheritance hierarchies and locating plugin/subclass candidates.",
		"parameters": {
			"type": "object",
			"properties": {
				"class_pattern": {"type": "string", "description": "Substring or /regex/ to match against class_name and extends."},
				"match_field": {"type": "string", "description": "Where to search: 'class' | 'extends' | 'both' (default 'both')."},
			},
			"required": ["class_pattern"],
		},
	}

func allowed_modes() -> Array:
	return ["inspect", "plan", "propose", "apply", "autonomous"]

func validate(args: Dictionary, _ctx: ToolContext) -> Dictionary:
	var pat: String = args.get("class_pattern", "") as String
	if pat.is_empty():
		return {"valid": false, "reason": "class_pattern is required"}
	return {"valid": true}

func execute(args: Dictionary, folder_path: String, _bot_id: String, _ctx: ToolContext) -> Dictionary:
	var pat: String = args.get("class_pattern", "") as String
	var match_field: String = (args.get("match_field", "both") as String).to_lower()
	if not match_field in ["class", "extends", "both"]:
		match_field = "both"

	var use_regex := pat.length() >= 2 and pat.begins_with("/") and pat.ends_with("/")
	var regex: RegEx = null
	var literal := ""
	if use_regex:
		regex = RegEx.new()
		var pattern_body := pat.substr(1, pat.length() - 2)
		var err := regex.compile(pattern_body)
		if err != OK:
			return {"result": "Error: invalid regex /" + pattern_body + "/ (err " + str(err) + ")",
				"chat_icon": "🧬", "chat_msg": "find_implementations: bad regex"}
	else:
		literal = pat.to_lower()

	# Ensure index has data; if cache empty try disk; if disk empty rebuild
	var syms: Dictionary = _code_index._load_or_cache(folder_path, CodeIndex.SYMBOLS_FILE, _code_index._sym_cache)
	if syms.is_empty():
		_code_index.handle_refresh_code_index(folder_path)
		syms = _code_index._sym_cache

	var hits: Array = []
	for file_path: String in syms:
		var entry: Dictionary = syms[file_path] as Dictionary
		var cls: String = entry.get("class_name", "") as String
		var ext: String = entry.get("extends", "") as String

		var class_match := false
		var ext_match := false
		if not cls.is_empty():
			class_match = _matches(cls, literal, regex, use_regex)
		if not ext.is_empty():
			ext_match = _matches(ext, literal, regex, use_regex)

		var include := false
		match match_field:
			"class":   include = class_match
			"extends": include = ext_match
			"both":    include = class_match or ext_match

		if include:
			var why := ""
			if class_match and ext_match: why = "class+extends"
			elif class_match: why = "class"
			elif ext_match: why = "extends"
			hits.append({
				"path": file_path,
				"class_name": cls,
				"extends": ext,
				"match": why,
			})

	if hits.is_empty():
		return {"result": "No implementations match '" + pat + "' (searched " + str(syms.size()) + " files, field=" + match_field + ").",
			"chat_icon": "🧬", "chat_msg": "find_implementations: 0 matches"}

	hits.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return (a.get("path", "") as String) < (b.get("path", "") as String))

	var lines: PackedStringArray = []
	lines.append("Implementations matching '" + pat + "' (" + str(hits.size()) + "):")
	for h: Dictionary in hits:
		var cls: String = h.get("class_name", "") as String
		var ext: String = h.get("extends", "") as String
		var detail := cls if not cls.is_empty() else "(anonymous)"
		if not ext.is_empty():
			detail += " extends " + ext
		lines.append("  " + (h.get("path", "?") as String) + " — " + detail + " [" + (h.get("match", "") as String) + "]")
	return {"result": "\n".join(lines), "chat_icon": "🧬",
		"chat_msg": "find_implementations: " + str(hits.size()) + " match(es)"}

func _matches(value: String, literal: String, regex: RegEx, use_regex: bool) -> bool:
	if use_regex and regex != null:
		return regex.search(value) != null
	return literal in value.to_lower()
