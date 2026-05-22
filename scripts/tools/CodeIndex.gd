class_name CodeIndex
extends RefCounted

## Persistent project code index stored in .codebots/index/.
## Caches symbol maps, file summaries, and dependency info so bots don't
## re-scan files they've already analyzed.

const INDEX_DIR := ".codebots/index"
const SYMBOLS_FILE := "symbols.json"
const SUMMARIES_FILE := "file_summaries.json"
const DEPS_FILE := "dependencies.json"
const TOOL_REGISTRY_FILE := "tool_registry.json"
const CALL_GRAPH_FILE := "call_graph.json"

# ── In-memory cache (populated by handle_refresh_code_index) ─────────────────
# Bypasses any disk-read timing / path-normalization issues on Windows.
# The cache is tied to a specific folder_path so it auto-invalidates on project switch.
var _cache_folder: String = ""
var _sym_cache: Dictionary = {}
var _sum_cache: Dictionary = {}
var _tool_cache: Dictionary = {}
var _graph_cache: Dictionary = {}
var _last_refresh_ts: float = 0.0

func _is_cache_valid(folder_path: String) -> bool:
	return not _sym_cache.is_empty() and _cache_folder == folder_path

func get_cache_age_seconds() -> float:
	if _last_refresh_ts == 0.0:
		return -1.0
	return Time.get_unix_time_from_system() - _last_refresh_ts

func _load_or_cache(folder_path: String, filename: String, cache: Dictionary) -> Dictionary:
	if not cache.is_empty() and _cache_folder == folder_path:
		return cache
	return _load_json(_index_path(folder_path, filename))

## Resolve a loosely-specified path (bare filename, backslashes, ./ or res://
## prefix) to a real index key. Returns "" when nothing matches, or when a
## bare filename is ambiguous across multiple files.
func _resolve_path_key(path: String, index: Dictionary) -> String:
	if index.has(path):
		return path
	var norm := path.replace("\\", "/").trim_prefix("./").trim_prefix("res://")
	if index.has(norm):
		return norm
	var base := norm.get_file()
	if base.is_empty():
		return ""
	var hit := ""
	for k_v: Variant in index.keys():
		var k: String = k_v as String
		if k.get_file() == base:
			if hit.is_empty():
				hit = k
			else:
				return ""  # ambiguous — same filename in multiple folders
	return hit

# ── Index access ──────────────────────────────────────────────────────────────

func _index_path(folder_path: String, filename: String) -> String:
	return folder_path.path_join(INDEX_DIR).path_join(filename)

func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if not f:
		return {}
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		return parsed as Dictionary
	return {}

func _save_json(path: String, data: Dictionary) -> void:
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(data, "\t"))
		f.close()

# ── Query tools ───────────────────────────────────────────────────────────────

func handle_query_code_index(args: Dictionary, folder_path: String) -> Dictionary:
	var query: String = args.get("query", "") as String
	var index_type: String = args.get("type", "all") as String
	# mode: "fuzzy" (default — tokenized substring), "literal" (raw exact substring), "regex"
	var mode: String = (args.get("mode", "fuzzy") as String).to_lower()
	if query.is_empty():
		return {"result": "Error: query is required.", "chat_icon": "🔍", "chat_msg": "query_code_index: (no query)"}

	# Build matcher: regex / literal / fuzzy-token
	var regex: RegEx = null
	var literal_q := query.to_lower()
	var tokens: PackedStringArray = []
	if mode == "regex":
		regex = RegEx.new()
		var err := regex.compile(query)
		if err != OK:
			return {"result": "Error: invalid regex '" + query + "' (err " + str(err) + ").",
				"chat_icon": "🔍", "chat_msg": "query_code_index: bad regex"}
	elif mode == "literal":
		# tokens = single literal lowercased query
		tokens.append(literal_q)
	else:  # fuzzy — split on whitespace, underscore, dot; AND-match all tokens
		var raw := query.to_lower()
		for sep: String in [".", "/", "\\", ":"]:
			raw = raw.replace(sep, " ")
		for tk: String in raw.split(" ", false):
			var s := tk.strip_edges()
			if not s.is_empty():
				tokens.append(s)
		if tokens.is_empty():
			tokens.append(literal_q)

	var match_fn := func(text: String) -> bool:
		if text.is_empty():
			return false
		if regex != null:
			return regex.search(text) != null
		var t := text.to_lower()
		for tok: String in tokens:
			if not tok in t:
				return false
		return true

	# Ensure index has data — if both cache and disk are empty, auto-rebuild once.
	var syms: Dictionary = _load_or_cache(folder_path, SYMBOLS_FILE, _sym_cache)
	var summaries: Dictionary = _load_or_cache(folder_path, SUMMARIES_FILE, _sum_cache)
	var tools_reg: Dictionary = _load_or_cache(folder_path, TOOL_REGISTRY_FILE, _tool_cache)
	var auto_rebuilt := false
	if syms.is_empty() and summaries.is_empty():
		handle_refresh_code_index(folder_path)
		syms = _sym_cache
		summaries = _sum_cache
		tools_reg = _tool_cache
		auto_rebuilt = true

	var results: Array = []

	if index_type in ["all", "symbol"]:
		for file_path: String in syms:
			var entry: Dictionary = syms[file_path] as Dictionary
			var fns: Dictionary = entry.get("functions", {}) as Dictionary
			for fn_name: String in fns:
				if match_fn.call(fn_name):
					results.append("[symbol] " + fn_name + " in " + file_path)
			var class_nm: String = entry.get("class_name", "") as String
			if not class_nm.is_empty() and match_fn.call(class_nm):
				results.append("[class] " + class_nm + " in " + file_path)
			var ext_nm: String = entry.get("extends", "") as String
			if not ext_nm.is_empty() and match_fn.call(ext_nm):
				results.append("[extends] " + class_nm + " extends " + ext_nm + " in " + file_path)

	if index_type in ["all", "file"]:
		for file_path: String in summaries:
			var entry: Dictionary = summaries[file_path] as Dictionary
			var role: String = entry.get("role", "") as String
			if match_fn.call(file_path) or match_fn.call(role):
				var risk: String = entry.get("risk", "low") as String
				results.append("[file] " + file_path + " — " + role + " (risk: " + risk + ")")

	if index_type in ["all", "tool"]:
		for tool_name: String in tools_reg:
			if match_fn.call(tool_name):
				var entry: Dictionary = tools_reg[tool_name] as Dictionary
				var file: String = entry.get("file", "?") as String
				results.append("[tool] " + tool_name + " → " + file)

	# Fallback: if fuzzy returned nothing, retry once as a single literal substring.
	# This catches cases where token-splitting over-fragmented the query.
	var fallback_used := false
	if results.is_empty() and mode == "fuzzy" and tokens.size() > 1:
		fallback_used = true
		var literal_match := func(text: String) -> bool: return literal_q in text.to_lower()
		if index_type in ["all", "symbol"]:
			for file_path: String in syms:
				var entry: Dictionary = syms[file_path] as Dictionary
				var fns: Dictionary = entry.get("functions", {}) as Dictionary
				for fn_name: String in fns:
					if literal_match.call(fn_name):
						results.append("[symbol] " + fn_name + " in " + file_path)
				var class_nm: String = entry.get("class_name", "") as String
				if not class_nm.is_empty() and literal_match.call(class_nm):
					results.append("[class] " + class_nm + " in " + file_path)
		if index_type in ["all", "file"]:
			for file_path: String in summaries:
				var entry: Dictionary = summaries[file_path] as Dictionary
				if literal_match.call(file_path) or literal_match.call(entry.get("role", "") as String):
					results.append("[file] " + file_path + " — " + (entry.get("role", "") as String))
		if index_type in ["all", "tool"]:
			for tool_name: String in tools_reg:
				if literal_match.call(tool_name):
					results.append("[tool] " + tool_name)

	if results.is_empty():
		var sym_count := syms.size()
		var cached_note := " [in-memory]" if _is_cache_valid(folder_path) else " [disk]"
		var hint := " Try mode='literal' or mode='regex' for finer control."
		if auto_rebuilt:
			hint += " (Index was empty; auto-rebuilt with " + str(sym_count) + " files.)"
		return {"result": "No index results for '" + query + "' (index has " + str(sym_count) + " files" + cached_note + ", mode=" + mode + ")." + hint,
			"chat_icon": "🔍", "chat_msg": "query_code_index: (no results)"}

	# De-duplicate while preserving order
	var seen: Dictionary = {}
	var unique: Array = []
	for r: String in results:
		if not seen.has(r):
			seen[r] = true
			unique.append(r)
	var note_suffix := ""
	if fallback_used:
		note_suffix = " (literal fallback)"
	if auto_rebuilt:
		note_suffix += " [index auto-rebuilt]"
	return {"result": "\n".join(unique) + note_suffix, "chat_icon": "🔍",
		"chat_msg": "query_code_index: " + str(unique.size()) + " results" + note_suffix}

func handle_get_file_summary(args: Dictionary, folder_path: String) -> Dictionary:
	var path: String = args.get("path", "") as String
	if path.is_empty():
		return {"result": "Error: path is required.", "chat_icon": "📄", "chat_msg": "get_file_summary: (no path)"}
	var summaries: Dictionary = _load_or_cache(folder_path, SUMMARIES_FILE, _sum_cache)
	if summaries.is_empty():
		return {"result": "The code index is not built yet — call refresh_code_index first.",
			"chat_icon": "📄", "chat_msg": "get_file_summary: index not built"}
	var key := _resolve_path_key(path, summaries)
	if key.is_empty():
		return {"result": "'" + path + "' is not a known .gd file in the index (" +
			str(summaries.size()) + " files indexed). Check the path, or use list_directory.",
			"chat_icon": "📄", "chat_msg": "get_file_summary: not found"}
	var entry: Dictionary = summaries[key] as Dictionary
	var lines: PackedStringArray = []
	lines.append("File: " + key)
	lines.append("Role: " + (entry.get("role", "unknown") as String))
	lines.append("Class: " + (entry.get("class", "") as String))
	lines.append("Risk: " + (entry.get("risk", "low") as String))
	var fns: Dictionary = entry.get("functions", {}) as Dictionary
	if not fns.is_empty():
		lines.append("Functions:")
		for fn_name: String in fns:
			lines.append("  " + fn_name + ": " + (fns[fn_name] as String))
	return {"result": "\n".join(lines), "chat_icon": "📄", "chat_msg": "get_file_summary: " + key}

func handle_find_symbol(args: Dictionary, folder_path: String) -> Dictionary:
	var symbol: String = args.get("name", "") as String
	if symbol.is_empty():
		return {"result": "Error: name is required.", "chat_icon": "🔎", "chat_msg": "find_symbol: (no name)"}
	var syms: Dictionary = _load_or_cache(folder_path, SYMBOLS_FILE, _sym_cache)
	var results: Array = []
	var s_lower := symbol.to_lower()
	for file_path: String in syms:
		var entry: Dictionary = syms[file_path] as Dictionary
		var fns: Dictionary = entry.get("functions", {}) as Dictionary
		for fn_name: String in fns:
			if fn_name.to_lower() == s_lower or s_lower in fn_name.to_lower():
				results.append(fn_name + " → " + file_path)
		var class_name_val: String = entry.get("class_name", "") as String
		if not class_name_val.is_empty() and s_lower in class_name_val.to_lower():
			results.append("class " + class_name_val + " → " + file_path)
	if results.is_empty():
		if syms.is_empty():
			return {"result": "The code index is not built yet — call refresh_code_index first.",
				"chat_icon": "🔎", "chat_msg": "find_symbol: index not built"}
		return {"result": "Symbol '" + symbol + "' not found (searched " + str(syms.size()) + " files).",
			"chat_icon": "🔎", "chat_msg": "find_symbol: not found"}
	return {"result": "\n".join(results), "chat_icon": "🔎",
		"chat_msg": "find_symbol: " + str(results.size()) + " match(es)"}

func handle_find_callers(args: Dictionary, folder_path: String) -> Dictionary:
	var symbol: String = args.get("symbol", "") as String
	if symbol.is_empty():
		return {"result": "Error: symbol is required.", "chat_icon": "🔗", "chat_msg": "find_callers: (no symbol)"}
	var graph: Dictionary = _load_or_cache(folder_path, CALL_GRAPH_FILE, _graph_cache)
	if graph.has(symbol):
		var callers: Array = graph[symbol] as Array
		if callers.is_empty():
			return {"result": "'" + symbol + "' has no recorded callers.",
				"chat_icon": "🔗", "chat_msg": "find_callers: (none)"}
		return {"result": "Callers of '" + symbol + "':\n" + "\n".join(callers),
			"chat_icon": "🔗", "chat_msg": "find_callers: " + str(callers.size())}
	if graph.is_empty():
		return {"result": "The call graph is not built yet — call refresh_code_index first.",
			"chat_icon": "🔗", "chat_msg": "find_callers: index not built"}
	# The call graph only records obj.method() call sites — a miss is normal,
	# not a stale index. Point the bot at the reliable fallback.
	return {"result": "No callers of '" + symbol + "' recorded. The call graph only " +
		"tracks obj.method() sites — use search_files with query '" + symbol + "(' for all call sites.",
		"chat_icon": "🔗", "chat_msg": "find_callers: no callers recorded"}

func handle_find_tool_owner(args: Dictionary, folder_path: String) -> Dictionary:
	var tool_name: String = args.get("tool_name", "") as String
	if tool_name.is_empty():
		return {"result": "Error: tool_name is required.", "chat_icon": "🔧", "chat_msg": "find_tool_owner: (no name)"}
	var tools: Dictionary = _load_or_cache(folder_path, TOOL_REGISTRY_FILE, _tool_cache)
	if tools.has(tool_name):
		var entry: Dictionary = tools[tool_name] as Dictionary
		var file: String = entry.get("file", "?") as String
		var func_name: String = entry.get("function", "?") as String
		var risk: String = entry.get("risk", "low") as String
		return {"result": "Tool '" + tool_name + "' handled by:\n  File: " + file + "\n  Function: " + func_name + "\n  Risk: " + risk,
			"chat_icon": "🔧", "chat_msg": "find_tool_owner: " + file}
	if tools.is_empty():
		return {"result": "The tool index is not built yet — call refresh_code_index first.",
			"chat_icon": "🔧", "chat_msg": "find_tool_owner: index not built"}
	return {"result": "Tool '" + tool_name + "' is not a registered tool name.",
		"chat_icon": "🔧", "chat_msg": "find_tool_owner: not found"}

func handle_query_batch(args: Dictionary, folder_path: String) -> Dictionary:
	var query: String = args.get("query", "") as String
	var include_callers: bool = args.get("include_callers", true) as bool
	if query.is_empty():
		return {"result": "Error: query is required.", "chat_icon": "🔍", "chat_msg": "query_batch: (no query)"}

	var q := query.to_lower()
	var lines: PackedStringArray = []

	var syms: Dictionary = _load_or_cache(folder_path, SYMBOLS_FILE, _sym_cache)
	var graph: Dictionary = _load_or_cache(folder_path, CALL_GRAPH_FILE, _graph_cache)
	var summaries: Dictionary = _load_or_cache(folder_path, SUMMARIES_FILE, _sum_cache)

	# Symbol + callers
	var sym_hits: Array = []
	for file_path: String in syms:
		var entry: Dictionary = syms[file_path] as Dictionary
		var fns: Dictionary = entry.get("functions", {}) as Dictionary
		for fn_name: String in fns:
			if q in fn_name.to_lower():
				sym_hits.append({"fn": fn_name, "file": file_path})
		var class_nm: String = entry.get("class_name", "") as String
		if not class_nm.is_empty() and q in class_nm.to_lower():
			sym_hits.append({"fn": "class " + class_nm, "file": file_path})

	if not sym_hits.is_empty():
		lines.append("=== Symbols ===")
		for m: Dictionary in sym_hits:
			var fn: String = m.get("fn", "") as String
			var fp: String = m.get("file", "") as String
			lines.append(fn + " → " + fp)
			if include_callers:
				var raw_fn: String = fn.replace("class ", "")
				if graph.has(raw_fn):
					var callers: Array = graph[raw_fn] as Array
					if not callers.is_empty():
						lines.append("  callers: " + ", ".join(callers))

	# File matches with inline function list
	var file_hits: Array = []
	for file_path: String in summaries:
		var entry: Dictionary = summaries[file_path] as Dictionary
		var role: String = entry.get("role", "") as String
		if q in file_path.to_lower() or q in role.to_lower():
			file_hits.append({"path": file_path, "entry": entry})

	if not file_hits.is_empty():
		lines.append("=== Files ===")
		for m: Dictionary in file_hits:
			var fp: String = m.get("path", "") as String
			var entry: Dictionary = m.get("entry", {}) as Dictionary
			var role: String = entry.get("role", "") as String
			var risk: String = entry.get("risk", "low") as String
			lines.append(fp + " — " + role + " (risk: " + risk + ")")
			var fns: Dictionary = entry.get("functions", {}) as Dictionary
			if not fns.is_empty():
				var fn_keys: Array = fns.keys()
				var shown: Array = fn_keys.slice(0, 8)
				lines.append("  functions: " + ", ".join(shown) +
					("  …+" + str(fn_keys.size() - 8) + " more" if fn_keys.size() > 8 else ""))

	if lines.is_empty():
		return {"result": "No results for '" + query + "'. Try refresh_code_index or a shorter term.",
			"chat_icon": "🔍", "chat_msg": "query_batch: (no results)"}

	var count: int = sym_hits.size() + file_hits.size()
	return {"result": "\n".join(lines), "chat_icon": "🔍",
		"chat_msg": "query_batch: " + str(count) + " matches"}

# ── Index generation ──────────────────────────────────────────────────────────

func handle_refresh_code_index(folder_path: String) -> Dictionary:
	var index_dir := folder_path.path_join(INDEX_DIR)
	if not DirAccess.dir_exists_absolute(index_dir):
		DirAccess.make_dir_recursive_absolute(index_dir)

	var symbols: Dictionary = {}
	var summaries: Dictionary = {}
	var deps: Dictionary = {}
	var tool_registry: Dictionary = {}
	var call_graph: Dictionary = {}

	_scan_gd_files(folder_path, folder_path, symbols, summaries, deps, call_graph)
	_build_tool_registry(folder_path, tool_registry)

	_save_json(_index_path(folder_path, SYMBOLS_FILE), symbols)
	_save_json(_index_path(folder_path, SUMMARIES_FILE), summaries)
	_save_json(_index_path(folder_path, DEPS_FILE), deps)
	_save_json(_index_path(folder_path, TOOL_REGISTRY_FILE), tool_registry)
	_save_json(_index_path(folder_path, CALL_GRAPH_FILE), call_graph)

	# Populate in-memory cache so subsequent queries in this session never touch disk.
	# This bypasses any Windows path-normalization or file-flush timing issues.
	_sym_cache = symbols
	_sum_cache = summaries
	_tool_cache = tool_registry
	_graph_cache = call_graph
	_cache_folder = folder_path
	_last_refresh_ts = Time.get_unix_time_from_system()

	return {
		"result": "Index refreshed.\nFiles indexed: " + str(symbols.size()) +
			"\nTool entries: " + str(tool_registry.size()) +
			"\nIn-memory cache populated — queries will use cached data.",
		"chat_icon": "🗂️", "chat_msg": "refresh_code_index: " + str(symbols.size()) + " files"
	}

func _scan_gd_files(root: String, folder_path: String, symbols: Dictionary, summaries: Dictionary, deps: Dictionary, call_graph: Dictionary) -> void:
	var da := DirAccess.open(root)
	if not da:
		return
	da.list_dir_begin()
	var entry := da.get_next()
	while not entry.is_empty():
		if not entry.begins_with("."):
			var full := root.path_join(entry)
			if da.current_is_dir():
				if entry not in [".godot", ".kilo", "node_modules"]:
					_scan_gd_files(full, folder_path, symbols, summaries, deps, call_graph)
			elif entry.ends_with(".gd"):
				var rel: String = full.replace(folder_path + "/", "").replace(folder_path + "\\", "")
				_index_gd_file(full, rel, symbols, summaries, deps, call_graph)
		entry = da.get_next()
	da.list_dir_end()

func _index_gd_file(full_path: String, rel_path: String, symbols: Dictionary, summaries: Dictionary, _deps: Dictionary, call_graph: Dictionary) -> void:
	var f := FileAccess.open(full_path, FileAccess.READ)
	if not f:
		return
	var content := f.get_as_text()
	f.close()

	var lines := content.split("\n")
	var class_name_val := ""
	var extends_val := ""
	var functions: Dictionary = {}
	var callers_map: Dictionary = {}

	for line: String in lines:
		var stripped := line.strip_edges()
		if stripped.begins_with("class_name "):
			class_name_val = stripped.replace("class_name ", "").strip_edges().split(" ")[0]
		elif stripped.begins_with("extends "):
			extends_val = stripped.replace("extends ", "").strip_edges().split(" ")[0]
		elif stripped.begins_with("func "):
			var fn_sig := stripped.replace("func ", "")
			var fn_name := fn_sig.split("(")[0].strip_edges()
			if not fn_name.is_empty():
				functions[fn_name] = fn_sig.left(80)
		# Basic call tracking — find .method() patterns
		if "." in stripped and "(" in stripped:
			var parts := stripped.split(".")
			for i: int in range(1, parts.size()):
				var segment: String = parts[i] as String
				if "(" in segment:
					var method := segment.split("(")[0].strip_edges()
					if not method.is_empty() and method.length() > 2:
						if not callers_map.has(method):
							callers_map[method] = []
						(callers_map[method] as Array).append(rel_path)

	symbols[rel_path] = {
		"class_name": class_name_val,
		"extends": extends_val,
		"functions": functions,
	}

	var risk := "low"
	if "write" in rel_path.to_lower() or "executor" in rel_path.to_lower():
		risk = "high"
	elif "policy" in rel_path.to_lower() or "patch" in rel_path.to_lower():
		risk = "medium"

	summaries[rel_path] = {
		"role": _infer_role(rel_path, class_name_val),
		"class": class_name_val,
		"extends": extends_val,
		"risk": risk,
		"functions": functions,
	}

	for method: String in callers_map:
		if not call_graph.has(method):
			call_graph[method] = []
		var existing: Array = call_graph[method] as Array
		for caller: String in (callers_map[method] as Array):
			if not caller in existing:
				existing.append(caller)

func _infer_role(path: String, class_nm: String) -> String:
	var p := path.to_lower()
	if "executor" in p: return "Tool execution orchestration"
	if "policy" in p: return "Tool access policy enforcement"
	if "session" in p: return "LLM session orchestration"
	if "memory" in p: return "Bot memory persistence"
	if "manifest" in p: return "Project manifest management"
	if "replay" in p: return "Offline replay test runner"
	if "workflow" in p: return "Workflow phase management"
	if "taskgraph" in p or "goalmanager" in p: return "Task/goal management"
	if "verification" in p: return "Code verification checks"
	if "patching" in p or "patchplan" in p: return "Patch plan management"
	if "delegation" in p: return "Inter-bot delegation protocol"
	if "world/" in p: return "In-world visualization object"
	if not class_nm.is_empty(): return class_nm + " module"
	return "Utility module"

func _build_tool_registry(folder_path: String, tool_registry: Dictionary) -> void:
	# Scan BotToolExecutor.gd for dispatch entries
	var exec_path := folder_path.path_join("scripts/BotToolExecutor.gd")
	if not FileAccess.file_exists(exec_path):
		return
	var f := FileAccess.open(exec_path, FileAccess.READ)
	if not f:
		return
	var lines := f.get_as_text().split("\n")
	f.close()
	for line: String in lines:
		var stripped := line.strip_edges()
		if "\"" in stripped and "return " in stripped and "." in stripped:
			var parts := stripped.split("\"")
			if parts.size() >= 2:
				var tool_name: String = parts[1] as String
				if not tool_name.is_empty() and not tool_name.contains(" "):
					var risk := "low"
					if tool_name in ["write_file", "apply_patch", "delete_file", "restore_backup"]:
						risk = "high"
					elif tool_name in ["create_directory", "rename_file", "update_goals"]:
						risk = "medium"
					tool_registry[tool_name] = {
						"file": "scripts/BotToolExecutor.gd",
						"function": "_dispatch",
						"risk": risk
					}
