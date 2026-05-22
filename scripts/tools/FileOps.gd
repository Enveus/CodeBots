class_name FileOps
extends RefCounted

const MAX_DIR_DEPTH := 3
const MAX_READ_CHARS := 40_000
const MAX_RANGE_LINES := 120
const MAX_RANGE_CHARS := 20_000
const MAX_SEARCH_RESULTS := 40

# ── Directory listing ─────────────────────────────────────────────────────────

func read_dir(path: String, depth: int, max_depth: int = MAX_DIR_DEPTH) -> String:
	if depth >= max_depth or path.is_empty():
		return ""
	var dir := DirAccess.open(path)
	if not dir:
		return ""
	var out: PackedStringArray = []
	var indent := "  ".repeat(depth)
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if not fname.begins_with("."):
			if dir.current_is_dir():
				out.append(indent + fname + "/")
				var sub := read_dir(path.path_join(fname), depth + 1, max_depth)
				if not sub.is_empty():
					out.append(sub)
			else:
				out.append(indent + fname)
		fname = dir.get_next()
	dir.list_dir_end()
	return "\n".join(out)

# ── File search ───────────────────────────────────────────────────────────────

func search_recursive(base: String, current: String, query: String,
		extensions: Array, results: PackedStringArray, max_results: int) -> void:
	if results.size() >= max_results:
		return
	var dir := DirAccess.open(current)
	if not dir:
		return
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "" and results.size() < max_results:
		if not fname.begins_with("."):
			var full := current.path_join(fname)
			if dir.current_is_dir():
				search_recursive(base, full, query, extensions, results, max_results)
			else:
				var ext := "." + fname.get_extension()
				if extensions.is_empty() or ext in extensions:
					search_in_file(base, full, query, results, max_results)
		fname = dir.get_next()
	dir.list_dir_end()

func search_in_file(base: String, full_path: String, query: String,
		results: PackedStringArray, max_results: int) -> void:
	if results.size() >= max_results:
		return
	if _is_binary(full_path):
		return
	var f := FileAccess.open(full_path, FileAccess.READ)
	if not f:
		return
	var q := query.to_lower()
	var rel := full_path.trim_prefix(base)
	if rel.begins_with("/") or rel.begins_with("\\"):
		rel = rel.substr(1)
	var line_num := 0
	while not f.eof_reached() and results.size() < max_results:
		line_num += 1
		var line := f.get_line()
		if line.to_lower().contains(q):
			results.append(rel + ":" + str(line_num) + ": " + line.strip_edges())
	f.close()

# ── Tool handlers ─────────────────────────────────────────────────────────────

func handle_list_directory(args: Dictionary, folder_path: String) -> Dictionary:
	var rel: String = args.get("path", "")
	var full := folder_path.path_join(rel) if not rel.is_empty() else folder_path
	var listing := read_dir(full, 0)
	return {"result": listing if not listing.is_empty() else "(empty)",
		"chat_icon": "📁", "chat_msg": "list_directory: " + (rel if not rel.is_empty() else "/")}

func handle_search_files(args: Dictionary, folder_path: String) -> Dictionary:
	var query: String = args.get("query", "")
	if query.is_empty():
		return {"result": "Error: query is required.", "chat_icon": "🔍", "chat_msg": "search_files: (no query)"}
	var rel_path: String = args.get("path", "")
	var extensions: Array = args.get("extensions", [])
	var search_root: String
	if rel_path.is_empty():
		search_root = folder_path
	else:
		search_root = PathSafety.safe_path(folder_path, rel_path)
		if search_root.is_empty():
			return {"result": "Error: path escapes project folder.", "chat_icon": "🔍", "chat_msg": "search_files: " + query}
	var results: PackedStringArray = []
	if DirAccess.dir_exists_absolute(search_root):
		search_recursive(folder_path, search_root, query, extensions, results, MAX_SEARCH_RESULTS)
	elif FileAccess.file_exists(search_root):
		search_in_file(folder_path, search_root, query, results, MAX_SEARCH_RESULTS)
	var truncated := results.size() >= MAX_SEARCH_RESULTS
	var result_str := "\n".join(results) if not results.is_empty() else "No matches found for: " + query
	if truncated:
		result_str += "\n... [truncated at " + str(MAX_SEARCH_RESULTS) + " matches]"
	return {"result": result_str, "chat_icon": "🔍",
		"chat_msg": "search_files: '" + query + "' → " + str(results.size()) + " match" + ("es" if results.size() != 1 else "")}

func handle_get_file_info(args: Dictionary, folder_path: String) -> Dictionary:
	var rel: String = args.get("path", "")
	if rel.is_empty():
		return {"result": "Error: path is required.", "chat_icon": "ℹ️", "chat_msg": "get_file_info: (no path)"}
	var full := PathSafety.safe_path(folder_path, rel)
	if full.is_empty():
		return {"result": "Error: path escapes project folder.", "chat_icon": "ℹ️", "chat_msg": "get_file_info: " + rel}
	if DirAccess.dir_exists_absolute(full):
		var listing := read_dir(full, 0, 1)
		var entry_count: int = listing.split("\n").size() if not listing.is_empty() else 0
		return {"result": JSON.stringify({"path": rel, "type": "directory", "entries": entry_count}),
			"chat_icon": "ℹ️", "chat_msg": "get_file_info: " + rel + " (dir, " + str(entry_count) + " entries)",
			"file_metadata": {"path": rel, "type": "directory", "line_count": 0}}
	if not FileAccess.file_exists(full):
		return {"result": "Not found: " + rel, "chat_icon": "ℹ️", "chat_msg": "get_file_info: " + rel + " (not found)"}
	var f := FileAccess.open(full, FileAccess.READ)
	if not f:
		return {"result": "Error: could not open: " + rel, "chat_icon": "ℹ️", "chat_msg": "get_file_info: " + rel}
	var size_bytes: int = f.get_length()
	f.close()
	var is_bin := _is_binary(full)
	var line_count := 0
	if not is_bin and size_bytes < 500_000:
		var tf := FileAccess.open(full, FileAccess.READ)
		if tf != null:
			line_count = tf.get_as_text().count("\n") + 1
			tf.close()
	var size_kb := "%.1f KB" % (float(size_bytes) / 1024.0)
	var safe_to_read := not is_bin and line_count <= 150 and size_bytes <= 12_000
	var suggestion := "binary file — do not read it as text"
	if not is_bin:
		suggestion = ("safe to read_file" if safe_to_read else
			("use list_functions + read_file_range" if rel.ends_with(".gd") else "use read_file_range"))
	var info := {
		"path": rel, "size_bytes": size_bytes, "size_kb": size_kb,
		"line_count": line_count, "extension": "." + rel.get_extension(),
		"binary": is_bin,
		"safe_to_read_full": safe_to_read,
		"suggestion": suggestion,
	}
	return {"result": JSON.stringify(info), "chat_icon": "ℹ️",
		"chat_msg": "get_file_info: " + rel + " (" + str(line_count) + " lines, " + size_kb + ")",
		"file_metadata": {"path": rel, "line_count": line_count, "size_bytes": size_bytes}}

func handle_read_file(args: Dictionary, folder_path: String) -> Dictionary:
	var rel: String = args.get("path", "")
	if rel.is_empty():
		return {"result": "Error: path is required.", "chat_icon": "📄", "chat_msg": "read_file: (no path)"}
	var full := PathSafety.safe_path(folder_path, rel)
	if full.is_empty():
		return {"result": "Error: path escapes project folder.", "chat_icon": "📄", "chat_msg": "read_file: " + rel}
	if not FileAccess.file_exists(full):
		return {"result": "Error: file not found: " + rel, "chat_icon": "📄", "chat_msg": "read_file: " + rel + " (not found)"}
	if _is_binary(full):
		return {"result": "Error: '" + rel + "' is a binary file, not text — it cannot be read. " +
			"Use get_file_info for its size and type, or list_directory.",
			"chat_icon": "📄", "chat_msg": "read_file: " + rel + " (binary — skipped)"}
	var f := FileAccess.open(full, FileAccess.READ)
	if not f:
		return {"result": "Error: could not open: " + rel, "chat_icon": "📄", "chat_msg": "read_file: " + rel + " (failed)"}
	if f.get_length() > 1_000_000:
		f.close()
		return {"result": "Error: file too large. Use read_file_range.", "chat_icon": "📄", "chat_msg": "read_file: " + rel + " (too large)"}
	var content := f.get_as_text()
	f.close()
	var truncated := content.length() > MAX_READ_CHARS
	if truncated:
		content = content.left(MAX_READ_CHARS) + "\n\n... [TRUNCATED — use read_file_range for the rest]"
	return {"result": content, "chat_icon": "📄",
		"chat_msg": "read_file: " + rel + " (" + str(content.length()) + " chars)",
		"read_meta": {"path": rel, "mode": "full", "chars": content.length(), "truncated": truncated}}

func handle_read_file_range(args: Dictionary, folder_path: String) -> Dictionary:
	var rel: String = args.get("path", "")
	if rel.is_empty():
		return {"result": "Error: path is required.", "chat_icon": "📄", "chat_msg": "read_file_range: (no path)"}
	var start_line: int = args.get("start_line", 1)
	var end_line_raw: Variant = args.get("end_line", -1)
	var end_line: int = end_line_raw if end_line_raw is int else -1
	if end_line < 0 or (end_line - start_line + 1) > MAX_RANGE_LINES:
		end_line = start_line + MAX_RANGE_LINES - 1
	var full := PathSafety.safe_path(folder_path, rel)
	if full.is_empty():
		return {"result": "Error: path escapes project folder.", "chat_icon": "📄", "chat_msg": "read_file_range: " + rel}
	if not FileAccess.file_exists(full):
		return {"result": "Error: file not found: " + rel, "chat_icon": "📄", "chat_msg": "read_file_range: " + rel + " (not found)"}
	if _is_binary(full):
		return {"result": "Error: '" + rel + "' is a binary file, not text — it cannot be read.",
			"chat_icon": "📄", "chat_msg": "read_file_range: " + rel + " (binary — skipped)"}
	var f := FileAccess.open(full, FileAccess.READ)
	if not f:
		return {"result": "Error: could not open: " + rel, "chat_icon": "📄", "chat_msg": "read_file_range: " + rel}
	var total_lines := f.get_as_text().count("\n") + 1
	f.seek(0)
	var out_lines: PackedStringArray = []
	var line_num := 0
	var total_chars := 0
	while not f.eof_reached():
		line_num += 1
		var line := f.get_line()
		if line_num < start_line:
			continue
		if line_num > end_line:
			break
		var entry := str(line_num) + "\t" + line
		total_chars += entry.length() + 1
		if total_chars > MAX_RANGE_CHARS:
			end_line = line_num - 1
			break
		out_lines.append(entry)
	f.close()
	if out_lines.is_empty():
		return {"result": "Error: no lines in range.", "chat_icon": "📄", "chat_msg": "read_file_range: " + rel + " (empty range)"}
	var actual_end: int = start_line + out_lines.size() - 1
	var truncated := actual_end < total_lines
	var header := "Lines " + str(start_line) + "-" + str(actual_end) + " of " + rel
	header += " (" + str(total_lines) + " lines total)"
	if truncated:
		var next_start := actual_end + 1
		var next_end: int = mini(next_start + MAX_RANGE_LINES - 1, total_lines)
		header += " [next range: " + str(next_start) + "-" + str(next_end) + "]"
	return {"result": header + ":\n" + "\n".join(out_lines), "chat_icon": "📄",
		"chat_msg": "read_file_range: " + rel + " lines " + str(start_line) + "-" + str(actual_end),
		"read_meta": {"path": rel, "mode": "range", "chars": total_chars, "truncated": truncated}}

func handle_propose_patch(args: Dictionary, folder_path: String) -> Dictionary:
	var rel: String = args.get("path", "")
	var find_text: String = args.get("find_text", "")
	var replace_text: String = args.get("replace_text", "")
	if rel.is_empty() or find_text.is_empty():
		return {"result": "Error: path and find_text are required.", "chat_icon": "🔭", "chat_msg": "propose_patch: (invalid)"}
	var full := PathSafety.safe_path(folder_path, rel)
	if full.is_empty() or not FileAccess.file_exists(full):
		return {"result": "Error: file not found: " + rel, "chat_icon": "🔭", "chat_msg": "propose_patch: " + rel + " (not found)"}
	if _is_binary(full):
		return {"result": "Error: '" + rel + "' is a binary file — it cannot be patched as text.", "chat_icon": "🔭", "chat_msg": "propose_patch: " + rel + " (binary)"}
	var f := FileAccess.open(full, FileAccess.READ)
	if not f:
		return {"result": "Error: could not open: " + rel, "chat_icon": "🔭", "chat_msg": "propose_patch: " + rel}
	var original := f.get_as_text()
	f.close()
	var count := original.count(find_text)
	if count == 0:
		return {"result": "Error: find_text not found in " + rel + ". Check whitespace and exact match.", "chat_icon": "🔭", "chat_msg": "propose_patch: " + rel + " (not found)"}
	if count > 1:
		return {"result": "Error: find_text matches " + str(count) + " locations. Make it more specific.", "chat_icon": "🔭", "chat_msg": "propose_patch: " + rel + " (" + str(count) + " matches)"}
	var diff := (
		"[PROPOSE_PATCH — no file modified]\n" +
		"File: " + rel + "\n\n" +
		"--- REMOVE (" + str(find_text.length()) + " chars) ---\n" +
		find_text.left(600) + ("..." if find_text.length() > 600 else "") +
		"\n\n+++ REPLACE WITH (" + str(replace_text.length()) + " chars) +++\n" +
		replace_text.left(600) + ("..." if replace_text.length() > 600 else "")
	)
	return {"result": diff, "chat_icon": "🔭", "chat_msg": "propose_patch: " + rel + " (preview only, no write)"}

func handle_write_file(args: Dictionary, folder_path: String) -> Dictionary:
	var rel: String = args.get("path", "")
	var content: String = args.get("content", "")
	if rel.is_empty():
		return {"result": "Error: path is required.", "chat_icon": "✏️", "chat_msg": "write_file: (no path)"}
	var full := PathSafety.safe_path(folder_path, rel)
	if full.is_empty():
		return {"result": "Error: path escapes project folder.", "chat_icon": "✏️", "chat_msg": "write_file: " + rel}
	if PathSafety.is_protected(rel):
		return {"result": "Error: " + rel + " is protected and cannot be overwritten.", "chat_icon": "✏️", "chat_msg": "write_file: " + rel + " (protected)"}
	var preview := content.substr(0, 300) + ("..." if content.length() > 300 else "")
	return {
		"needs_confirmation": true, "tool_name": "write_file",
		"path": rel, "full_path": full, "content": content,
		"chat_icon": "✏️", "chat_msg": "write_file: " + rel + " (" + str(content.length()) + " bytes)",
		"confirm_preview": preview,
	}

func handle_apply_patch(args: Dictionary, folder_path: String) -> Dictionary:
	var rel: String = args.get("path", "")
	if rel.is_empty():
		return {"result": "Error: path is required.", "chat_icon": "🩹", "chat_msg": "apply_patch: (no path)"}
	var full := PathSafety.safe_path(folder_path, rel)
	if full.is_empty():
		return {"result": "Error: path escapes project folder.", "chat_icon": "🩹", "chat_msg": "apply_patch: " + rel}
	if not FileAccess.file_exists(full):
		return {"result": "Error: file not found: " + rel, "chat_icon": "🩹", "chat_msg": "apply_patch: " + rel + " (not found)"}
	if _is_binary(full):
		return {"result": "Error: '" + rel + "' is a binary file — it cannot be patched as text.", "chat_icon": "🩹", "chat_msg": "apply_patch: " + rel + " (binary)"}

	# apply_patch accepts either a single find_text/replace_text pair OR an
	# `edits` array of such pairs — so every change to one file is batched into a
	# single call (one tool round, one user confirmation) instead of one per edit.
	var edits: Array = []
	var edits_v: Variant = args.get("edits", null)
	if edits_v is Array and not (edits_v as Array).is_empty():
		for e_v: Variant in (edits_v as Array):
			if e_v is Dictionary:
				edits.append({
					"find_text": (e_v as Dictionary).get("find_text", "") as String,
					"replace_text": (e_v as Dictionary).get("replace_text", "") as String,
				})
	else:
		edits.append({
			"find_text": args.get("find_text", "") as String,
			"replace_text": args.get("replace_text", "") as String,
		})
	if edits.is_empty():
		return {"result": "Error: provide find_text/replace_text, or a non-empty edits array.", "chat_icon": "🩹", "chat_msg": "apply_patch: " + rel + " (no edits)"}

	var f := FileAccess.open(full, FileAccess.READ)
	if not f:
		return {"result": "Error: could not open: " + rel, "chat_icon": "🩹", "chat_msg": "apply_patch: " + rel}
	var content := f.get_as_text()
	f.close()

	# Apply each edit in order against the running content; every edit's find_text
	# must match exactly once at the moment it is applied.
	var preview_lines: PackedStringArray = []
	for i in range(edits.size()):
		var ed: Dictionary = edits[i]
		var find_text: String = ed.get("find_text", "")
		var replace_text: String = ed.get("replace_text", "")
		var label := "edit " + str(i + 1) + "/" + str(edits.size())
		if find_text.is_empty():
			return {"result": "Error: " + label + " has empty find_text.", "chat_icon": "🩹", "chat_msg": "apply_patch: " + rel + " (" + label + " invalid)"}
		var count := content.count(find_text)
		if count == 0:
			return {"result": "Error: " + label + " — find_text not found in " + rel + ". It must match exactly, including whitespace. Note an earlier edit in this same call may already have changed that text.", "chat_icon": "🩹", "chat_msg": "apply_patch: " + rel + " (" + label + " not found)"}
		if count > 1:
			return {"result": "Error: " + label + " — find_text matches " + str(count) + " locations in " + rel + ". Add surrounding context to make it unique.", "chat_icon": "🩹", "chat_msg": "apply_patch: " + rel + " (" + label + " ambiguous)"}
		content = content.replace(find_text, replace_text)
		preview_lines.append(label + " — FIND (" + str(find_text.length()) + " chars):\n" +
			find_text.left(220) + ("..." if find_text.length() > 220 else "") +
			"\n→ REPLACE (" + str(replace_text.length()) + " chars):\n" +
			replace_text.left(220) + ("..." if replace_text.length() > 220 else ""))

	var summary := str(edits.size()) + " edits" if edits.size() > 1 else "1 edit"
	return {
		"needs_confirmation": true, "tool_name": "apply_patch",
		"path": rel, "full_path": full, "content": content,
		"chat_icon": "🩹", "chat_msg": "apply_patch: " + rel + " (" + summary + ")",
		"confirm_preview": "\n\n".join(preview_lines),
	}

func handle_create_directory(args: Dictionary, folder_path: String, bot_id: String) -> Dictionary:
	var rel: String = args.get("path", "")
	if rel.is_empty():
		return {"result": "Error: path is required.", "chat_icon": "📁", "chat_msg": "create_directory: (no path)"}
	var full := PathSafety.safe_path(folder_path, rel)
	if full.is_empty():
		return {"result": "Error: path escapes project folder.", "chat_icon": "📁", "chat_msg": "create_directory: " + rel}
	if DirAccess.dir_exists_absolute(full):
		return {"result": "Directory already exists: " + rel, "chat_icon": "📁", "chat_msg": "create_directory: " + rel + " (exists)"}
	var err := DirAccess.make_dir_recursive_absolute(full)
	if err != OK:
		return {"result": "Error creating directory (err " + str(err) + ").", "chat_icon": "📁", "chat_msg": "create_directory: " + rel + " (failed)"}
	GameManager.push_log(bot_id + " created dir: " + rel)
	return {"result": "OK: directory created: " + rel, "chat_icon": "📁", "chat_msg": "create_directory: " + rel}

func handle_delete_file(args: Dictionary, folder_path: String) -> Dictionary:
	var rel: String = args.get("path", "")
	if rel.is_empty():
		return {"result": "Error: path is required.", "chat_icon": "🗑️", "chat_msg": "delete_file: (no path)"}
	var full := PathSafety.safe_path(folder_path, rel)
	if full.is_empty():
		return {"result": "Error: path escapes project folder.", "chat_icon": "🗑️", "chat_msg": "delete_file: " + rel}
	if PathSafety.is_protected(rel):
		return {"result": "Error: " + rel + " is protected.", "chat_icon": "🗑️", "chat_msg": "delete_file: " + rel + " (protected)"}
	if not FileAccess.file_exists(full):
		return {"result": "Error: file not found: " + rel, "chat_icon": "🗑️", "chat_msg": "delete_file: " + rel + " (not found)"}
	var preview_content := _read_text_file(full)
	return {
		"needs_confirmation": true, "tool_name": "delete_file", "action": "delete",
		"path": rel, "full_path": full,
		"chat_icon": "🗑️", "chat_msg": "delete_file: " + rel,
		"confirm_preview": "DELETE FILE: " + rel + "\n\n" + preview_content.left(400),
	}

func handle_rename_file(args: Dictionary, folder_path: String) -> Dictionary:
	var old_rel: String = args.get("old_path", "")
	var new_rel: String = args.get("new_path", "")
	if old_rel.is_empty() or new_rel.is_empty():
		return {"result": "Error: old_path and new_path are required.", "chat_icon": "📝", "chat_msg": "rename_file: (invalid)"}
	var old_full := PathSafety.safe_path(folder_path, old_rel)
	var new_full := PathSafety.safe_path(folder_path, new_rel)
	if old_full.is_empty() or new_full.is_empty():
		return {"result": "Error: path escapes project folder.", "chat_icon": "📝", "chat_msg": "rename_file: escape"}
	if not FileAccess.file_exists(old_full):
		return {"result": "Error: source not found: " + old_rel, "chat_icon": "📝", "chat_msg": "rename_file: " + old_rel + " (not found)"}
	if FileAccess.file_exists(new_full):
		return {"result": "Error: destination exists: " + new_rel, "chat_icon": "📝", "chat_msg": "rename_file: " + new_rel + " (exists)"}
	return {
		"needs_confirmation": true, "tool_name": "rename_file", "action": "rename",
		"old_path": old_rel, "new_path": new_rel, "full_old_path": old_full, "full_new_path": new_full,
		"path": old_rel, "full_path": old_full,
		"chat_icon": "📝", "chat_msg": "rename_file: " + old_rel + " → " + new_rel,
		"confirm_preview": "RENAME:\n  " + old_rel + "\n→ " + new_rel,
	}

# ── Confirmed write helpers ───────────────────────────────────────────────────

func execute_write_confirmed(full_path: String, content: String, bot_id: String, rel_path: String, folder_path: String) -> Dictionary:
	var rel := rel_path if not rel_path.is_empty() else full_path.get_file()
	if full_path.ends_with(".gd") and not folder_path.is_empty():
		_auto_backup(folder_path, full_path, bot_id)
	var parent := full_path.get_base_dir()
	if not DirAccess.dir_exists_absolute(parent):
		DirAccess.make_dir_recursive_absolute(parent)
	var f := FileAccess.open(full_path, FileAccess.WRITE)
	if not f:
		return {"result": "Error: could not write: " + rel, "chat_icon": "✏️", "chat_msg": "write: " + rel + " (failed)"}
	f.store_string(content)
	f.close()
	GameManager.push_log(bot_id + " wrote: " + rel)
	return {"result": "OK: wrote " + str(content.length()) + " bytes to " + rel,
		"chat_icon": "✏️", "chat_msg": "wrote: " + rel + " (" + str(content.length()) + " bytes)"}

func execute_delete_confirmed(full_path: String, bot_id: String, rel_path: String, folder_path: String) -> Dictionary:
	var rel := rel_path if not rel_path.is_empty() else full_path.get_file()
	if full_path.ends_with(".gd") and not folder_path.is_empty():
		_auto_backup(folder_path, full_path, bot_id)
	var dir := DirAccess.open(full_path.get_base_dir())
	if not dir:
		return {"result": "Error: could not open parent directory.", "chat_icon": "🗑️", "chat_msg": "delete: " + rel + " (failed)"}
	var err := dir.remove(full_path.get_file())
	if err != OK:
		return {"result": "Error: could not delete " + rel + " (err " + str(err) + ").", "chat_icon": "🗑️", "chat_msg": "delete: " + rel + " (failed)"}
	GameManager.push_log(bot_id + " deleted: " + rel)
	return {"result": "OK: deleted " + rel, "chat_icon": "🗑️", "chat_msg": "deleted: " + rel}

func execute_rename_confirmed(old_full: String, new_full: String, bot_id: String, old_rel: String, new_rel: String, folder_path: String) -> Dictionary:
	if old_full.ends_with(".gd") and not folder_path.is_empty():
		_auto_backup(folder_path, old_full, bot_id)
	var content := _read_text_file(old_full)
	var parent := new_full.get_base_dir()
	if not DirAccess.dir_exists_absolute(parent):
		DirAccess.make_dir_recursive_absolute(parent)
	var f := FileAccess.open(new_full, FileAccess.WRITE)
	if not f:
		return {"result": "Error: could not write destination.", "chat_icon": "📝", "chat_msg": "rename: failed"}
	f.store_string(content)
	f.close()
	var dir := DirAccess.open(old_full.get_base_dir())
	if dir:
		dir.remove(old_full.get_file())
	GameManager.push_log(bot_id + " renamed: " + old_rel + " → " + new_rel)
	return {"result": "OK: renamed " + old_rel + " → " + new_rel, "chat_icon": "📝", "chat_msg": "renamed: " + old_rel + " → " + new_rel}

# ── Backup helpers ────────────────────────────────────────────────────────────

func _auto_backup(folder_path: String, full_path: String, bot_id: String) -> void:
	if not FileAccess.file_exists(full_path):
		return
	var backup_dir := folder_path.path_join(".codebots").path_join("backups")
	if not DirAccess.dir_exists_absolute(backup_dir):
		DirAccess.make_dir_recursive_absolute(backup_dir)
	var t := Time.get_datetime_dict_from_system()
	var stamp := "%04d%02d%02d_%02d%02d%02d" % [t.year, t.month, t.day, t.hour, t.minute, t.second]
	var base_name := full_path.get_file().get_basename()
	var backup_name := base_name + "_" + stamp + ".gd"
	var src := FileAccess.open(full_path, FileAccess.READ)
	if not src:
		return
	var original := src.get_as_text()
	src.close()
	var dst := FileAccess.open(backup_dir.path_join(backup_name), FileAccess.WRITE)
	if dst:
		dst.store_string(original)
		dst.close()
		GameManager.push_log(bot_id + " backed up: " + full_path.get_file() + " → " + backup_name)

func handle_list_backups(args: Dictionary, folder_path: String) -> Dictionary:
	var backup_dir := folder_path.path_join(".codebots").path_join("backups")
	if not DirAccess.dir_exists_absolute(backup_dir):
		return {"result": "No backups found.", "chat_icon": "💾", "chat_msg": "list_backups: (none)"}
	var filter: String = args.get("path", "")
	var filter_base := filter.get_file().get_basename() if not filter.is_empty() else ""
	var dir := DirAccess.open(backup_dir)
	if not dir:
		return {"result": "Error: could not open backup dir.", "chat_icon": "💾", "chat_msg": "list_backups: (error)"}
	var matches: PackedStringArray = []
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if not dir.current_is_dir() and fname.ends_with(".gd"):
			if filter_base.is_empty() or fname.begins_with(filter_base + "_"):
				matches.append(fname)
		fname = dir.get_next()
	dir.list_dir_end()
	matches.sort()
	if matches.is_empty():
		return {"result": "No backups found.", "chat_icon": "💾", "chat_msg": "list_backups: (none)"}
	return {"result": "\n".join(matches), "chat_icon": "💾", "chat_msg": "list_backups: " + str(matches.size()) + " found"}

func handle_restore_backup(args: Dictionary, folder_path: String) -> Dictionary:
	var rel: String = args.get("path", "")
	var backup_filename: String = args.get("backup_filename", "")
	if rel.is_empty() or backup_filename.is_empty():
		return {"result": "Error: path and backup_filename are required.", "chat_icon": "💾", "chat_msg": "restore_backup: (invalid)"}
	var backup_full := folder_path.path_join(".codebots").path_join("backups").path_join(backup_filename)
	if not FileAccess.file_exists(backup_full):
		return {"result": "Error: backup not found: " + backup_filename, "chat_icon": "💾", "chat_msg": "restore_backup: not found"}
	var target_full := PathSafety.safe_path(folder_path, rel)
	if target_full.is_empty():
		return {"result": "Error: path escapes project folder.", "chat_icon": "💾", "chat_msg": "restore_backup: " + rel}
	var content := _read_text_file(backup_full)
	if content.is_empty():
		return {"result": "Error: could not read backup.", "chat_icon": "💾", "chat_msg": "restore_backup: read failed"}
	return {
		"needs_confirmation": true, "tool_name": "restore_backup",
		"path": rel, "full_path": target_full, "content": content,
		"chat_icon": "💾", "chat_msg": "restore_backup: " + rel + " ← " + backup_filename,
		"confirm_preview": "RESTORING: " + rel + "\nFROM: " + backup_filename + "\n\n" + content.left(300),
	}

## True if the file looks binary — a NUL byte in its first 8 KB. Reading binary
## content as text floods the engine with Unicode errors and freezes the game,
## so every text-reading path must refuse binary files.
func _is_binary(full_path: String) -> bool:
	var f := FileAccess.open(full_path, FileAccess.READ)
	if f == null:
		return false
	var head := f.get_buffer(8192)
	f.close()
	for b in head:
		if b == 0:
			return true
	return false

func _read_text_file(path: String, max_chars: int = 0) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if not f:
		return ""
	var content := f.get_as_text()
	f.close()
	if max_chars > 0 and content.length() > max_chars:
		return "...[truncated]\n\n" + content.right(max_chars)
	return content
