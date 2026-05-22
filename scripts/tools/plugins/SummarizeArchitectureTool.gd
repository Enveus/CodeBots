class_name SummarizeArchitectureTool
extends ToolPlugin

## summarize_architecture() — lightweight JSON summary of:
##   - autoloads (parsed from project.godot)
##   - class graph: every class_name + its extends, grouped by base
##   - file sizes top-N
##   - tool registry stats (plugin vs legacy)
## Output is compact JSON so the model can introspect without reading dozens of files.

var _code_index: CodeIndex
var _registry: ToolRegistry

func _init(code_index: CodeIndex, registry: ToolRegistry) -> void:
	_code_index = code_index
	_registry = registry

func plugin_name() -> String:
	return "summarize_architecture"

func schema() -> Dictionary:
	return {
		"name": "summarize_architecture",
		"description": "Emit a compact JSON snapshot of the project: autoloads, class inheritance graph (grouped by base class), top-N largest files, and tool-registry stats. Replaces the manual sequence read_project_manifest → analyze_project → list_directory in one call.",
		"parameters": {
			"type": "object",
			"properties": {
				"top_n_files": {"type": "integer", "description": "How many of the largest files to include (default 15, max 50)."},
			},
			"required": [],
		},
	}

func allowed_modes() -> Array:
	return ["inspect", "plan", "propose", "apply", "autonomous"]

func execute(args: Dictionary, folder_path: String, _bot_id: String, _ctx: ToolContext) -> Dictionary:
	var top_n_raw: Variant = args.get("top_n_files", 15)
	var top_n: int = top_n_raw if top_n_raw is int else 15
	top_n = clampi(top_n, 1, 50)

	# Ensure index has data
	var syms: Dictionary = _code_index._load_or_cache(folder_path, CodeIndex.SYMBOLS_FILE, _code_index._sym_cache)
	var summaries: Dictionary = _code_index._load_or_cache(folder_path, CodeIndex.SUMMARIES_FILE, _code_index._sum_cache)
	var tool_reg: Dictionary = _code_index._load_or_cache(folder_path, CodeIndex.TOOL_REGISTRY_FILE, _code_index._tool_cache)
	if syms.is_empty() or summaries.is_empty():
		_code_index.handle_refresh_code_index(folder_path)
		syms = _code_index._sym_cache
		summaries = _code_index._sum_cache
		tool_reg = _code_index._tool_cache

	var snapshot: Dictionary = {
		"project": folder_path.get_file(),
		"autoloads": _parse_autoloads(folder_path),
		"class_graph": _build_class_graph(syms),
		"top_files": _largest_files(folder_path, syms, top_n),
		"tool_stats": _tool_stats(tool_reg),
	}

	return {
		"result": JSON.stringify(snapshot, "  "),
		"chat_icon": "🏛️",
		"chat_msg": "summarize_architecture: " + str(syms.size()) + " files, " +
			str((snapshot.get("class_graph", {}) as Dictionary).size()) + " base-classes",
	}

func _parse_autoloads(folder_path: String) -> Array:
	var out: Array = []
	var project_file := folder_path.path_join("project.godot")
	if not FileAccess.file_exists(project_file):
		return out
	var f := FileAccess.open(project_file, FileAccess.READ)
	if not f:
		return out
	var in_section := false
	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line.begins_with("["):
			in_section = (line == "[autoload]")
			continue
		if in_section and "=" in line:
			var parts := line.split("=", false, 1)
			if parts.size() == 2:
				var key: String = parts[0].strip_edges()
				var val: String = parts[1].strip_edges().trim_prefix("\"").trim_suffix("\"")
				if val.begins_with("*"):
					val = val.substr(1).trim_prefix("\"").trim_suffix("\"")
				out.append({"name": key, "path": val})
	f.close()
	return out

func _build_class_graph(syms: Dictionary) -> Dictionary:
	# base_class -> [{class, path}]
	var graph: Dictionary = {}
	for file_path: String in syms:
		var entry: Dictionary = syms[file_path] as Dictionary
		var cls: String = entry.get("class_name", "") as String
		var ext: String = entry.get("extends", "") as String
		if cls.is_empty() and ext.is_empty():
			continue
		var base := ext if not ext.is_empty() else "(none)"
		if not graph.has(base):
			graph[base] = []
		(graph[base] as Array).append({
			"class": cls if not cls.is_empty() else "(anon)",
			"path": file_path,
		})
	for k: String in graph:
		(graph[k] as Array).sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return (a.get("class", "") as String) < (b.get("class", "") as String))
	return graph

func _largest_files(folder_path: String, syms: Dictionary, top_n: int) -> Array:
	var rows: Array = []
	for rel: String in syms:
		var full := folder_path.path_join(rel)
		var size := 0
		var lines := 0
		if FileAccess.file_exists(full):
			var f := FileAccess.open(full, FileAccess.READ)
			if f:
				size = f.get_length()
				if size < 500_000:
					lines = f.get_as_text().count("\n") + 1
				f.close()
		var entry: Dictionary = syms[rel] as Dictionary
		var cls: String = entry.get("class_name", "") as String
		rows.append({"path": rel, "lines": lines, "bytes": size, "class": cls})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return (a.get("lines", 0) as int) > (b.get("lines", 0) as int))
	return rows.slice(0, top_n)

func _tool_stats(tool_reg: Dictionary) -> Dictionary:
	var stats: Dictionary = {
		"total": tool_reg.size(),
		"plugin_registered": 0,
		"legacy_dispatch": 0,
		"by_risk": {"critical": 0, "high": 0, "medium": 0, "low": 0},
	}
	if _registry != null:
		stats["plugin_registered"] = _registry.tool_count()
		stats["legacy_dispatch"] = max(0, tool_reg.size() - _registry.tool_count())
	for tname: String in tool_reg:
		var entry: Dictionary = tool_reg[tname] as Dictionary
		var risk: String = entry.get("risk", "low") as String
		if (stats["by_risk"] as Dictionary).has(risk):
			(stats["by_risk"] as Dictionary)[risk] = ((stats["by_risk"] as Dictionary)[risk] as int) + 1
	return stats
