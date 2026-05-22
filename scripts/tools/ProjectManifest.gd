class_name ProjectManifest
extends RefCounted
# Auto-generates .codebots/project_manifest.json — a snapshot of project structure.
# Provides tools: read_project_manifest, update_project_manifest.

func _get_manifest_path(folder_path: String) -> String:
	return folder_path.path_join(".codebots").path_join("project_manifest.json")

func handle_read_project_manifest(folder_path: String, args: Dictionary) -> Dictionary:
	var mode: String = args.get("mode", "summary")
	var path := _get_manifest_path(folder_path)
	if not FileAccess.file_exists(path):
		var gen := _generate(folder_path)
		if not gen.get("ok", false):
			return {"result": "(no manifest — could not generate: " + gen.get("error", "") + ")",
				"chat_icon": "📋", "chat_msg": "read_project_manifest: failed"}
	if mode == "full":
		return _read_full(folder_path)
	var f := FileAccess.open(path, FileAccess.READ)
	if not f:
		return {"result": "Error: could not read manifest.", "chat_icon": "📋",
			"chat_msg": "read_project_manifest: failed"}
	var json_str := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(json_str)
	if not (parsed is Dictionary):
		return _read_full(folder_path)
	var data: Dictionary = parsed as Dictionary
	match mode:
		"classes": return _render_classes(data)
		_:         return _render_summary(data)  # "summary" default

func _read_full(folder_path: String) -> Dictionary:
	var f := FileAccess.open(_get_manifest_path(folder_path), FileAccess.READ)
	if not f:
		return {"result": "Error: could not read manifest.", "chat_icon": "📋",
			"chat_msg": "read_project_manifest: failed"}
	var content := f.get_as_text()
	f.close()
	return {"result": content, "chat_icon": "📋",
		"chat_msg": "read_project_manifest: full (" + str(content.length()) + " chars)"}

func _render_summary(data: Dictionary) -> Dictionary:
	var files_arr: Array = data.get("files", [])
	var gd_arr: Array = data.get("gd_classes", [])
	var large_arr: Array = data.get("large_files", [])
	var autoloads_raw: Array = data.get("autoloads", [])
	var total_size := 0
	var gd_count := 0
	for fe: Variant in files_arr:
		if fe is Dictionary:
			total_size += (fe as Dictionary).get("size", 0)
			if ((fe as Dictionary).get("path", "") as String).ends_with(".gd"):
				gd_count += 1
	var lines: PackedStringArray = []
	lines.append("Project: " + str(files_arr.size()) + " files (" + str(gd_count) + " GDScript), " + _abbrev_bytes(total_size))
	if not autoloads_raw.is_empty():
		var al: PackedStringArray = []
		for a: Variant in autoloads_raw:
			if a is String:
				al.append(a as String)
		lines.append("Autoloads: " + ", ".join(al))
	if not large_arr.is_empty():
		lines.append("Large files (>150 lines):")
		var shown := 0
		for lf: Variant in large_arr:
			if shown >= 8:
				lines.append("  ... +" + str(large_arr.size() - 8) + " more")
				break
			if lf is Dictionary:
				lines.append("  " + str((lf as Dictionary).get("path", "?")) + " — " + str((lf as Dictionary).get("lines", 0)) + " lines")
			shown += 1
	if not gd_arr.is_empty():
		var cn: PackedStringArray = []
		for c: Variant in gd_arr:
			if c is Dictionary:
				cn.append(str((c as Dictionary).get("class", "?")))
		lines.append("GDScript classes (" + str(gd_arr.size()) + "): " + ", ".join(cn))
	var result := "\n".join(lines)
	# Build compact file-line data so ToolContext can satisfy preflight for small files
	var file_data: Array = []
	for fe: Variant in files_arr:
		if fe is Dictionary:
			var fe_d: Dictionary = fe as Dictionary
			var fpath: String = fe_d.get("path", "")
			var flines: int = fe_d.get("lines", -1)
			if not fpath.is_empty() and flines >= 0:
				file_data.append({"path": fpath, "lines": flines})
	return {"result": result, "chat_icon": "📋",
		"chat_msg": "read_project_manifest: summary (" + str(result.length()) + " chars)",
		"manifest_file_data": file_data}

func _render_classes(data: Dictionary) -> Dictionary:
	var gd_arr: Array = data.get("gd_classes", [])
	if gd_arr.is_empty():
		return {"result": "(no classes found)", "chat_icon": "📋",
			"chat_msg": "read_project_manifest: classes (empty)"}
	var lines: PackedStringArray = []
	for c: Variant in gd_arr:
		if c is Dictionary:
			lines.append(str((c as Dictionary).get("class", "?")) + "  →  " + str((c as Dictionary).get("path", "?")))
	var result := "\n".join(lines)
	return {"result": result, "chat_icon": "📋",
		"chat_msg": "read_project_manifest: classes (" + str(gd_arr.size()) + ")"}

func _abbrev_bytes(n: int) -> String:
	if n < 1024:
		return str(n) + "B"
	if n < 1024 * 1024:
		return "%.1fKB" % (float(n) / 1024.0)
	return "%.1fMB" % (float(n) / (1024.0 * 1024.0))

func handle_update_project_manifest(folder_path: String) -> Dictionary:
	var gen := _generate(folder_path)
	if not gen.get("ok", false):
		return {"result": "Error: " + gen.get("error", "generation failed"),
			"chat_icon": "📋", "chat_msg": "update_project_manifest: failed"}
	return {"result": "OK: manifest updated.", "chat_icon": "📋",
		"chat_msg": "update_project_manifest: regenerated"}

func _generate(folder_path: String) -> Dictionary:
	if folder_path.is_empty() or not DirAccess.dir_exists_absolute(folder_path):
		return {"ok": false, "error": "folder not found: " + folder_path}
	var manifest: Dictionary = {
		"generated_at": Time.get_unix_time_from_system(),
		"folder": folder_path,
		"files": [],
		"autoloads": [],
		"large_files": [],
		"gd_classes": [],
	}
	_scan_dir(folder_path, folder_path, manifest)
	_extract_autoloads(folder_path, manifest)
	var codebots_dir := folder_path.path_join(".codebots")
	if not DirAccess.dir_exists_absolute(codebots_dir):
		DirAccess.make_dir_recursive_absolute(codebots_dir)
	var out := FileAccess.open(_get_manifest_path(folder_path), FileAccess.WRITE)
	if not out:
		return {"ok": false, "error": "could not write manifest"}
	out.store_string(JSON.stringify(manifest, "  "))
	out.close()
	return {"ok": true}

func _extract_autoloads(folder_path: String, manifest: Dictionary) -> void:
	var godot_path := folder_path.path_join("project.godot")
	if not FileAccess.file_exists(godot_path):
		return
	var f := FileAccess.open(godot_path, FileAccess.READ)
	if not f:
		return
	var in_autoload := false
	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line == "[autoload]":
			in_autoload = true
		elif line.begins_with("[") and line.ends_with("]"):
			in_autoload = false
		elif in_autoload and "=" in line:
			var parts := line.split("=", false, 1)
			if parts.size() == 2:
				(manifest["autoloads"] as Array).append(parts[0].strip_edges())
	f.close()

func _scan_dir(folder_path: String, current: String, manifest: Dictionary) -> void:
	var da := DirAccess.open(current)
	if not da:
		return
	da.list_dir_begin()
	var name := da.get_next()
	while not name.is_empty():
		if not name.begins_with("."):
			var full := current.path_join(name)
			var rel := full.trim_prefix(folder_path)
			if rel.begins_with("/") or rel.begins_with("\\"):
				rel = rel.substr(1)
			if da.current_is_dir():
				_scan_dir(folder_path, full, manifest)
			else:
				_add_file_entry(full, rel, name, manifest)
		name = da.get_next()

func _add_file_entry(full: String, rel: String, name: String, manifest: Dictionary) -> void:
	var size: int = FileAccess.get_file_as_bytes(full).size()
	var entry: Dictionary = {"path": rel, "size": size}
	if name.ends_with(".gd"):
		var lc := _count_lines(full)
		entry["lines"] = lc
		if lc > 150:
			(manifest["large_files"] as Array).append({"path": rel, "lines": lc})
		_extract_class_name(full, rel, manifest)
	(manifest["files"] as Array).append(entry)

func _extract_class_name(full: String, rel: String, manifest: Dictionary) -> void:
	var fh := FileAccess.open(full, FileAccess.READ)
	if not fh:
		return
	var checked := 0
	while not fh.eof_reached() and checked < 5:
		var fline := fh.get_line().strip_edges()
		if fline.begins_with("class_name "):
			var cn := fline.trim_prefix("class_name ").split(" ")[0]
			(manifest["gd_classes"] as Array).append({"class": cn, "path": rel})
			break
		checked += 1
	fh.close()

func _count_lines(path: String) -> int:
	var f := FileAccess.open(path, FileAccess.READ)
	if not f:
		return 0
	var n := 0
	while not f.eof_reached():
		f.get_line()
		n += 1
	f.close()
	return n
