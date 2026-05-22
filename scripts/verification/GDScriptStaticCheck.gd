class_name GDScriptStaticCheck
extends RefCounted

## Static analysis checks for GDScript files in the project.

func check_duplicate_class_names(folder_path: String) -> Dictionary:
	var seen: Dictionary = {}  # class_name -> file_path
	var duplicates: Array = []
	_scan_for_class_names(folder_path, folder_path, seen, duplicates)
	if duplicates.is_empty():
		return {
			"name": "no_duplicate_class_names",
			"passed": true,
			"detail": str(seen.size()) + " class names, all unique",
		}
	return {
		"name": "no_duplicate_class_names",
		"passed": false,
		"detail": "Duplicates found:\n" + "\n".join(duplicates),
	}

func _scan_for_class_names(root: String, folder_path: String, seen: Dictionary, duplicates: Array) -> void:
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
					_scan_for_class_names(full, folder_path, seen, duplicates)
			elif entry.ends_with(".gd"):
				var rel: String = full.replace(folder_path + "/", "").replace(folder_path + "\\", "")
				_extract_class_name(full, rel, seen, duplicates)
		entry = da.get_next()
	da.list_dir_end()

func _extract_class_name(full_path: String, rel_path: String, seen: Dictionary, duplicates: Array) -> void:
	var f := FileAccess.open(full_path, FileAccess.READ)
	if not f:
		return
	var lines := f.get_as_text().split("\n")
	f.close()
	for line: String in lines:
		var stripped := line.strip_edges()
		if stripped.begins_with("class_name "):
			var cn := stripped.replace("class_name ", "").strip_edges().split(" ")[0]
			if not cn.is_empty():
				if seen.has(cn):
					duplicates.append(cn + ": " + (seen[cn] as String) + " AND " + rel_path)
				else:
					seen[cn] = rel_path

func check_index_exists(folder_path: String) -> Dictionary:
	var index_dir := folder_path.path_join(".codebots/index")
	var symbols_path := index_dir.path_join("symbols.json")
	if not DirAccess.dir_exists_absolute(index_dir):
		return {
			"name": "project_index_exists",
			"passed": false,
			"detail": ".codebots/index/ does not exist — run refresh_code_index",
		}
	if not FileAccess.file_exists(symbols_path):
		return {
			"name": "project_index_exists",
			"passed": false,
			"detail": "symbols.json missing — run refresh_code_index",
		}
	# Check freshness: any .gd file newer than the index → stale.
	# 24h threshold was too permissive — code edits during a session produce stale index
	# within seconds. Force refresh whenever any source file is newer.
	var index_mtime: int = FileAccess.get_modified_time(symbols_path) as int
	var newest_gd: int = _find_newest_gd(folder_path)
	if newest_gd > index_mtime:
		return {
			"name": "project_index_exists",
			"passed": false,
			"detail": "Index is stale (a .gd file is newer than the index) — run refresh_code_index",
		}
	return {
		"name": "project_index_exists",
		"passed": true,
		"detail": "Index present and fresh",
	}

func _find_newest_gd(root: String) -> int:
	var newest := 0
	var da := DirAccess.open(root)
	if not da:
		return newest
	da.list_dir_begin()
	var entry := da.get_next()
	while not entry.is_empty():
		if not entry.begins_with("."):
			var full := root.path_join(entry)
			if da.current_is_dir():
				if entry not in [".godot", ".kilo", "node_modules"]:
					var sub := _find_newest_gd(full)
					if sub > newest:
						newest = sub
			elif entry.ends_with(".gd"):
				var mtime: int = FileAccess.get_modified_time(full) as int
				if mtime > newest:
					newest = mtime
		entry = da.get_next()
	da.list_dir_end()
	return newest
