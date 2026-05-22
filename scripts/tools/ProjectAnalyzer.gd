class_name ProjectAnalyzer
extends RefCounted

func _collect_file_stats(base: String, current: String, out: Array, depth: int, max_depth: int) -> void:
	if depth >= max_depth:
		return
	var dir := DirAccess.open(current)
	if not dir:
		return
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if not fname.begins_with("."):
			var full := current.path_join(fname)
			if dir.current_is_dir():
				_collect_file_stats(base, full, out, depth + 1, max_depth)
			else:
				var rel := full.trim_prefix(base)
				if rel.begins_with("/") or rel.begins_with("\\"):
					rel = rel.substr(1)
				var size := 0
				var lines := 0
				var todo_count := 0
				var f := FileAccess.open(full, FileAccess.READ)
				if f:
					size = f.get_length()
					if size < 200_000:
						var text := f.get_as_text()
						lines = text.count("\n") + 1
						todo_count = text.to_upper().count("TODO") + text.to_upper().count("FIXME")
					f.close()
				out.append({"rel": rel, "ext": "." + fname.get_extension(), "size": size, "lines": lines, "todos": todo_count})
		fname = dir.get_next()
	dir.list_dir_end()

func handle_analyze_project(args: Dictionary, folder_path: String) -> Dictionary:
	var mode: String = args.get("mode", "summary")
	var file_infos: Array = []
	_collect_file_stats(folder_path, folder_path, file_infos, 0, 4)

	var total_files := file_infos.size()
	var total_bytes := 0
	var large_files: Array = []
	var gd_files: Array = []
	var total_todos := 0

	for info: Dictionary in file_infos:
		total_bytes += info.get("size", 0)
		total_todos += info.get("todos", 0)
		if info.get("size", 0) > 20_000:
			large_files.append(info)
		if info.get("ext", "") == ".gd":
			gd_files.append(info)

	var out: PackedStringArray = []
	out.append("Project: " + folder_path.get_file())
	out.append("Files: " + str(total_files) + " total, " + ("%.1f" % (float(total_bytes) / 1024.0)) + " KB")
	out.append("GDScript files: " + str(gd_files.size()))

	if not large_files.is_empty():
		large_files.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.get("size", 0) > b.get("size", 0))
		out.append("\nLarge files (>20KB — use list_symbols + read_file_range):")
		for d: Dictionary in large_files.slice(0, 10):
			out.append("  " + str(d.get("rel", "?")) + " — " + ("%.1f" % (float(d.get("size", 0)) / 1024.0)) + " KB, " + str(d.get("lines", 0)) + " lines")

	if mode == "health":
		if total_todos > 0:
			out.append("\nTODO/FIXME count: " + str(total_todos))
		var very_large: Array = gd_files.filter(func(d: Dictionary) -> bool: return d.get("lines", 0) > 500)
		if not very_large.is_empty():
			out.append("\nFiles >500 lines (consider splitting):")
			for d: Dictionary in very_large:
				out.append("  " + str(d.get("rel", "?")) + " (" + str(d.get("lines", 0)) + " lines)")

	elif mode == "architecture":
		# Compact: only named classes (with class_name), sorted by size, capped at 40
		var named_classes: Array = []
		var anon_count := 0
		for d: Dictionary in gd_files:
			var rel: String = d.get("rel", "")
			var full := folder_path.path_join(rel)
			var class_name_found := ""
			var extends_found := ""
			if FileAccess.file_exists(full):
				var f := FileAccess.open(full, FileAccess.READ)
				if f:
					var i := 0
					while not f.eof_reached() and i < 10:
						i += 1
						var line := f.get_line().strip_edges()
						if line.begins_with("class_name "):
							class_name_found = line.trim_prefix("class_name ").split(" ")[0]
						elif line.begins_with("extends "):
							extends_found = line.trim_prefix("extends ")
					f.close()
			if not class_name_found.is_empty():
				named_classes.append({"rel": rel, "lines": d.get("lines", 0),
					"cn": class_name_found, "ext": extends_found})
			else:
				anon_count += 1
		named_classes.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return a.get("lines", 0) > b.get("lines", 0))
		var cap := 40
		var shown := mini(named_classes.size(), cap)
		out.append("\nGDScript class inventory (" + str(named_classes.size()) + " named classes, sorted by size):")
		for i in range(shown):
			var nc: Dictionary = named_classes[i] as Dictionary
			var entry := "  " + str(nc.get("rel", "")) + " (" + str(nc.get("lines", 0)) + "L) — " + str(nc.get("cn", ""))
			var ext: String = nc.get("ext", "") as String
			if not ext.is_empty():
				entry += " extends " + ext
			out.append(entry)
		if named_classes.size() > cap:
			out.append("  … and " + str(named_classes.size() - cap) + " more named classes (smaller)")
		if anon_count > 0:
			out.append("  Plus " + str(anon_count) + " anonymous scripts (no class_name)")
	else:
		out.append("\nAll .gd files:")
		for d: Dictionary in gd_files:
			out.append("  " + str(d.get("rel", "?")) + " (" + str(d.get("lines", 0)) + " lines)")

	return {"result": "\n".join(out), "chat_icon": "🗂️",
		"chat_msg": "analyze_project: " + str(total_files) + " files [" + mode + "]"}

func handle_list_functions(args: Dictionary, folder_path: String) -> Dictionary:
	var rel: String = args.get("path", "")
	if rel.is_empty():
		return {"result": "Error: path is required.", "chat_icon": "🔣", "chat_msg": "list_functions: (no path)"}
	var full := PathSafety.safe_path(folder_path, rel)
	if full.is_empty() or not FileAccess.file_exists(full):
		return {"result": "Error: file not found: " + rel, "chat_icon": "🔣", "chat_msg": "list_functions: " + rel + " (not found)"}
	var f := FileAccess.open(full, FileAccess.READ)
	if not f:
		return {"result": "Error: could not open.", "chat_icon": "🔣", "chat_msg": "list_functions: " + rel}
	var symbols: PackedStringArray = []
	var line_num := 0
	var total_lines := 0
	while not f.eof_reached():
		line_num += 1
		total_lines = line_num
		var line := f.get_line()
		var stripped := line.strip_edges()
		if (stripped.begins_with("class_name ") or stripped.begins_with("extends ")
				or stripped.begins_with("signal ")
				or stripped.begins_with("func ") or stripped.begins_with("static func ")
				or stripped.begins_with("@export") or stripped.begins_with("enum ")):
			var entry := str(line_num) + ": " + stripped.split(":")[0].strip_edges()
			symbols.append(entry)
	f.close()
	if symbols.is_empty():
		return {"result": "No symbols found in " + rel, "chat_icon": "🔣", "chat_msg": "list_functions: " + rel + " (none)"}
	return {"result": rel + " (" + str(total_lines) + " lines total):\n" + "\n".join(symbols),
		"chat_icon": "🔣", "chat_msg": "list_functions: " + rel + " (" + str(symbols.size()) + " symbols)",
		"function_listed_path": rel, "total_lines": total_lines}

func handle_list_symbols(args: Dictionary, folder_path: String) -> Dictionary:
	var rel: String = args.get("path", "")
	if rel.is_empty():
		return {"result": "Error: path is required.", "chat_icon": "🔣", "chat_msg": "list_symbols: (no path)"}
	var full := PathSafety.safe_path(folder_path, rel)
	if full.is_empty() or not FileAccess.file_exists(full):
		return {"result": "Error: file not found: " + rel, "chat_icon": "🔣", "chat_msg": "list_symbols: " + rel + " (not found)"}
	var f := FileAccess.open(full, FileAccess.READ)
	if not f:
		return {"result": "Error: could not open.", "chat_icon": "🔣", "chat_msg": "list_symbols: " + rel}

	var class_name_str := ""
	var extends_str := ""
	var signals: PackedStringArray = []
	var enums: PackedStringArray = []
	var exports: PackedStringArray = []
	var vars: PackedStringArray = []
	var functions: Array = []  # {name, line, is_static}

	var line_num := 0
	var total_lines := 0
	var current_func_start := -1
	var current_func_name := ""
	var current_func_static := false

	while not f.eof_reached():
		line_num += 1
		total_lines = line_num
		var line := f.get_line()
		var stripped := line.strip_edges()

		if stripped.begins_with("class_name "):
			class_name_str = stripped.trim_prefix("class_name ").split(" ")[0].split("#")[0].strip_edges()
		elif stripped.begins_with("extends "):
			extends_str = stripped.trim_prefix("extends ").split(" ")[0].split("#")[0].strip_edges()
		elif stripped.begins_with("signal "):
			signals.append(str(line_num) + ": " + stripped)
		elif stripped.begins_with("enum "):
			enums.append(str(line_num) + ": " + stripped.split("{")[0].strip_edges())
		elif stripped.begins_with("@export"):
			exports.append(str(line_num) + ": " + stripped.left(80))
		elif (stripped.begins_with("var ") or stripped.begins_with("const ")) and not stripped.begins_with("var _"):
			vars.append(str(line_num) + ": " + stripped.left(80))
		elif stripped.begins_with("func ") or stripped.begins_with("static func "):
			if current_func_start >= 0:
				functions.append({"name": current_func_name, "line": current_func_start,
					"length": line_num - current_func_start - 1, "static": current_func_static})
			current_func_static = stripped.begins_with("static")
			var fn_part := stripped.trim_prefix("static ").trim_prefix("func ")
			current_func_name = fn_part.split("(")[0].strip_edges()
			current_func_start = line_num

	if current_func_start >= 0:
		functions.append({"name": current_func_name, "line": current_func_start,
			"length": total_lines - current_func_start, "static": current_func_static})
	f.close()

	var out: PackedStringArray = []
	out.append(rel + " (" + str(total_lines) + " lines)")
	if not class_name_str.is_empty():
		out.append("class_name: " + class_name_str + (" extends " + extends_str if not extends_str.is_empty() else ""))
	elif not extends_str.is_empty():
		out.append("extends: " + extends_str)
	if not signals.is_empty():
		out.append("\nSignals (" + str(signals.size()) + "):")
		for s: String in signals:
			out.append("  " + s)
	if not enums.is_empty():
		out.append("\nEnums (" + str(enums.size()) + "):")
		for e: String in enums:
			out.append("  " + e)
	if not exports.is_empty():
		out.append("\n@exports (" + str(exports.size()) + "):")
		for e: String in exports:
			out.append("  " + e)
	if not vars.is_empty():
		out.append("\nVars/Consts (" + str(vars.size()) + "):")
		for v: String in vars:
			out.append("  " + v)
	if not functions.is_empty():
		out.append("\nFunctions (" + str(functions.size()) + "):")
		for fn: Dictionary in functions:
			var prefix := "  [static] " if fn.get("static", false) else "  "
			out.append(prefix + str(fn.get("line", 0)) + ": " + str(fn.get("name", "?")) + " (" + str(fn.get("length", 0)) + " lines)")

	return {"result": "\n".join(out), "chat_icon": "🔣",
		"chat_msg": "list_symbols: " + rel + " (" + str(functions.size()) + " funcs)",
		"function_listed_path": rel, "total_lines": total_lines}

func handle_validate_tools(folder_path: String, mode: String = "apply", registry: ToolRegistry = null, phase_tools: Array = [], router: DispatchRouter = null) -> Dictionary:
	# ── Registry layer ────────────────────────────────────────────────────────
	var defs := ToolDefinitions.get_all()
	var schema_names: PackedStringArray = []
	for d: Dictionary in defs:
		var name_val: String = (d.get("function", {}) as Dictionary).get("name", "")
		if not name_val.is_empty():
			schema_names.append(name_val)

	# Plugin-registered tool names (these have both schema and handler via registry)
	var plugin_names: Array = []
	if registry != null:
		plugin_names = registry.list_tool_names()

	# Router-registered handlers (replaces the old, brittle source-grep that broke
	# after the DispatchRouter refactor — every "legacy" handler now lives in the
	# router as a Callable, not as a match case the grep could see).
	var router_handlers: Dictionary = {}
	if router != null:
		for n: Variant in router.handler_names():
			router_handlers[n as String] = true

	# Fallback: if no router was supplied (legacy call sites / tests), still try
	# the source-scan but search for the NEW pattern: _router.register("name", ...)
	if router_handlers.is_empty():
		var executor_path := folder_path.path_join("scripts").path_join("BotToolExecutor.gd")
		if not FileAccess.file_exists(executor_path):
			executor_path = folder_path.path_join("BotToolExecutor.gd")
		if FileAccess.file_exists(executor_path):
			var f := FileAccess.open(executor_path, FileAccess.READ)
			if f:
				for line: String in f.get_as_text().split("\n"):
					var stripped := line.strip_edges()
					if stripped.begins_with("_router.register("):
						var after := stripped.trim_prefix("_router.register(")
						if after.begins_with("\""):
							var name_str := after.trim_prefix("\"").split("\"")[0] as String
							if not name_str.is_empty():
								router_handlers[name_str] = true
				f.close()

	# Union of plugin registry + router handlers = all known handlers
	var all_handlers: Dictionary = router_handlers.duplicate()
	for pn: Variant in plugin_names:
		all_handlers[pn as String] = true

	var missing_handlers: PackedStringArray = []
	for n: String in schema_names:
		if not all_handlers.has(n):
			missing_handlers.append(n)

	# ── Mode layer ────────────────────────────────────────────────────────────
	var mode_blocked: Array = []
	match mode:
		"inspect": mode_blocked = ToolPolicy.INSPECT_BLOCKED
		"plan":    mode_blocked = ToolPolicy.PLAN_BLOCKED
		"propose": mode_blocked = ToolPolicy.PROPOSE_BLOCKED
	var mode_exposed: PackedStringArray = []
	var mode_hidden: PackedStringArray = []
	for n: String in schema_names:
		if n in mode_blocked:
			mode_hidden.append(n)
		else:
			mode_exposed.append(n)
	var unsafe_exposed: PackedStringArray = []
	for n: String in mode_exposed:
		var risk: String = ToolPolicy.TOOL_RISK.get(n, "") as String
		if risk in ["high", "critical"]:
			unsafe_exposed.append(n)

	# ── Workflow phase layer ──────────────────────────────────────────────────
	var phase_exposed: PackedStringArray = []
	var filtered_by_phase: int = 0
	if not phase_tools.is_empty():
		for n: String in mode_exposed:
			if n in phase_tools:
				phase_exposed.append(n)
		filtered_by_phase = mode_exposed.size() - phase_exposed.size()

	# ── Output ────────────────────────────────────────────────────────────────
	var out: PackedStringArray = []
	out.append("Tool validation:")

	out.append("\nRegistry:")
	out.append("  Total schemas: " + str(schema_names.size()))
	out.append("  Plugin-registered: " + str(plugin_names.size()))
	out.append("  Router-registered: " + str(router_handlers.size()))
	out.append("  Total wired handlers: " + str(all_handlers.size()))
	if missing_handlers.is_empty():
		out.append("  ✓ No missing handlers — every schema has a handler (plugin OR router)")
	else:
		out.append("  ✗ Missing handlers (" + str(missing_handlers.size()) + "): " + ", ".join(missing_handlers))
		out.append("  NOTE: Plugin tools are also schema-listed, so any handler counted here is genuinely unwired — not a false positive from the old source-grep heuristic.")

	out.append("\nMode " + mode.to_upper() + ":")
	out.append("  Mode-allowed: " + str(mode_exposed.size()))
	out.append("  Mode-blocked: " + str(mode_hidden.size()))
	if unsafe_exposed.is_empty():
		out.append("  ✓ Unsafe write tools exposed: 0")
	else:
		out.append("  ✗ Unsafe write tools exposed: " + str(unsafe_exposed.size()) + " (" + ", ".join(unsafe_exposed) + ")")

	if not phase_tools.is_empty():
		out.append("\nWorkflow phase (active):")
		out.append("  Phase-exposed (sent to model): " + str(phase_exposed.size()))
		out.append("  Filtered by phase (not sent): " + str(filtered_by_phase))
		if unsafe_exposed.is_empty():
			out.append("  ✓ 0 unsafe tools in phase schema")
		out.append("  Tools: " + ", ".join(phase_exposed))
	else:
		out.append("\nExposed schemas: " + ", ".join(mode_exposed))

	var final_count: int = phase_exposed.size() if not phase_tools.is_empty() else mode_exposed.size()
	return {"result": "\n".join(out), "chat_icon": "✅",
		"chat_msg": "validate_tools: " + str(final_count) + " exposed, " + str(unsafe_exposed.size()) + " unsafe"}
