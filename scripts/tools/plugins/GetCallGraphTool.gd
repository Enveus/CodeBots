class_name GetCallGraphTool
extends ToolPlugin

## get_call_graph(symbol, depth) — bidirectional caller/callee analysis.
## Uses the static index's call_graph + symbol map to walk up callers and
## down callees to `depth` levels. depth defaults to 2 to stay cheap.

var _code_index: CodeIndex

func _init(code_index: CodeIndex) -> void:
	_code_index = code_index

func plugin_name() -> String:
	return "get_call_graph"

func schema() -> Dictionary:
	return {
		"name": "get_call_graph",
		"description": "Bidirectional caller/callee graph for a function or method, walked to a configurable depth. Returns who calls `symbol` and (best-effort) what `symbol` calls, so refactors can be planned without blind reads.",
		"parameters": {
			"type": "object",
			"properties": {
				"symbol": {"type": "string", "description": "Function or method name to graph."},
				"depth": {"type": "integer", "description": "How many levels of callers/callees to walk (1-4, default 2)."},
				"direction": {"type": "string", "description": "'callers' | 'callees' | 'both' (default 'both')."},
			},
			"required": ["symbol"],
		},
	}

func allowed_modes() -> Array:
	return ["inspect", "plan", "propose", "apply", "autonomous"]

func validate(args: Dictionary, _ctx: ToolContext) -> Dictionary:
	var sym: String = args.get("symbol", "") as String
	if sym.is_empty():
		return {"valid": false, "reason": "symbol is required"}
	return {"valid": true}

func execute(args: Dictionary, folder_path: String, _bot_id: String, _ctx: ToolContext) -> Dictionary:
	var symbol: String = args.get("symbol", "") as String
	var depth_raw: Variant = args.get("depth", 2)
	var depth: int = depth_raw if depth_raw is int else 2
	depth = clampi(depth, 1, 4)
	var direction: String = (args.get("direction", "both") as String).to_lower()
	if not direction in ["callers", "callees", "both"]:
		direction = "both"

	# Ensure index ready
	var syms: Dictionary = _code_index._load_or_cache(folder_path, CodeIndex.SYMBOLS_FILE, _code_index._sym_cache)
	var graph: Dictionary = _code_index._load_or_cache(folder_path, CodeIndex.CALL_GRAPH_FILE, _code_index._graph_cache)
	if syms.is_empty() or graph.is_empty():
		_code_index.handle_refresh_code_index(folder_path)
		syms = _code_index._sym_cache
		graph = _code_index._graph_cache

	if syms.is_empty():
		return {"result": "Error: code index is empty. Call refresh_code_index first.",
			"chat_icon": "🕸️", "chat_msg": "get_call_graph: empty index"}

	# Build callee lookup: for each function defined in a file, scan that file's text for
	# methods it calls. We approximate using the existing call_graph (which is "method -> [files calling it]")
	# by inverting: for each file F that has symbol X defined, callees(X) ⊆ {m | F ∈ graph[m]}.
	# This is an over-approximation (we only know the file calls m, not which function in F calls it),
	# but for a static GDScript index it is the best available signal without re-parsing.

	# Locate definition site(s)
	var def_files: Array = []
	for file_path: String in syms:
		var entry: Dictionary = syms[file_path] as Dictionary
		var fns: Dictionary = entry.get("functions", {}) as Dictionary
		if fns.has(symbol):
			def_files.append(file_path)

	var lines: PackedStringArray = []
	lines.append("Call graph for '" + symbol + "' (depth=" + str(depth) + ", direction=" + direction + ")")
	if def_files.is_empty():
		lines.append("  ⚠ '" + symbol + "' is not defined in any indexed file (may be built-in or stale index).")
	else:
		lines.append("  Defined in: " + ", ".join(def_files))

	if direction in ["callers", "both"]:
		lines.append("\n── Callers ──")
		var visited_c: Dictionary = {}
		_walk_callers(symbol, 0, depth, graph, "", visited_c, lines)
		if lines[lines.size() - 1] == "── Callers ──":
			lines.append("  (none recorded)")

	if direction in ["callees", "both"]:
		lines.append("\n── Callees (approximate, from files containing definition) ──")
		var visited_e: Dictionary = {}
		for def_file: String in def_files:
			lines.append("  In " + def_file + ":")
			_walk_callees(def_file, 0, depth, graph, syms, "    ", visited_e, lines)

	return {"result": "\n".join(lines), "chat_icon": "🕸️",
		"chat_msg": "get_call_graph: " + symbol + " (depth " + str(depth) + ")"}

func _walk_callers(sym: String, level: int, max_depth: int, graph: Dictionary,
		indent_extra: String, visited: Dictionary, out: PackedStringArray) -> void:
	if level >= max_depth or visited.has(sym):
		return
	visited[sym] = true
	if not graph.has(sym):
		return
	var callers: Array = graph[sym] as Array
	var indent := "  " + "  ".repeat(level) + indent_extra
	for c: Variant in callers:
		var cs: String = c as String
		out.append(indent + "← " + cs + " calls " + sym)
		# Recurse: treat each caller file path as a "symbol" to walk further up.
		# In practice call_graph is keyed by method name, so files won't be keys —
		# but in case of nested helpers the same name might appear.
		_walk_callers(cs, level + 1, max_depth, graph, indent_extra, visited, out)

func _walk_callees(file_path: String, level: int, max_depth: int,
		graph: Dictionary, syms: Dictionary, indent: String,
		visited: Dictionary, out: PackedStringArray) -> void:
	if level >= max_depth or visited.has(file_path):
		return
	visited[file_path] = true

	# Find methods that this file is recorded as calling
	var called_methods: Array = []
	for method_name: String in graph:
		var callers: Array = graph[method_name] as Array
		if file_path in callers:
			called_methods.append(method_name)

	if called_methods.is_empty():
		out.append(indent + "(no recorded callees)")
		return

	# Cap output per level
	var cap := 20
	var shown: Array = called_methods.slice(0, cap)
	for m: String in shown:
		# Locate definition file(s) for this callee
		var defs: PackedStringArray = []
		for sym_file: String in syms:
			var fns: Dictionary = (syms[sym_file] as Dictionary).get("functions", {}) as Dictionary
			if fns.has(m):
				defs.append(sym_file)
		var def_note := ""
		if defs.size() > 0:
			def_note = " → " + ", ".join(defs)
		out.append(indent + "→ " + m + def_note)
		# Recurse into the definition file(s) one level deeper.
		for d: String in defs:
			_walk_callees(d, level + 1, max_depth, graph, syms, indent + "  ", visited, out)
	if called_methods.size() > cap:
		out.append(indent + "… +" + str(called_methods.size() - cap) + " more")
