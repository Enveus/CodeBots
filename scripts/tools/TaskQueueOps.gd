class_name TaskQueueOps
extends RefCounted
# Task queue with JSON backend for structured access + markdown for human readability.
# Persists both bot_tasks.json (structured) and bot_tasks.md (markdown checklist).

func _get_tasks_md_path(folder_path: String, bot_id: String) -> String:
	return folder_path.path_join(".codebots").path_join(bot_id + "_tasks.md")

func _get_tasks_json_path(folder_path: String, bot_id: String) -> String:
	return folder_path.path_join(".codebots").path_join(bot_id + "_tasks.json")

func handle_read_task_queue(folder_path: String, bot_id: String) -> Dictionary:
	# Try JSON first, fall back to markdown
	var json_path := _get_tasks_json_path(folder_path, bot_id)
	if FileAccess.file_exists(json_path):
		var f := FileAccess.open(json_path, FileAccess.READ)
		if f:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			f.close()
			if parsed is Array:
				var md := _render_tasks_markdown(parsed as Array)
				return {"result": md if not md.is_empty() else "(empty task queue)",
					"chat_icon": "📋", "chat_msg": "read_task_queue: " + str((parsed as Array).size()) + " tasks"}
	# Fall back to markdown file
	var md_path := _get_tasks_md_path(folder_path, bot_id)
	if not FileAccess.file_exists(md_path):
		return {"result": "(no tasks — use update_task_queue to add tasks)",
			"chat_icon": "📋", "chat_msg": "read_task_queue: (empty)"}
	var f := FileAccess.open(md_path, FileAccess.READ)
	if not f:
		return {"result": "Error: could not read task queue.", "chat_icon": "📋", "chat_msg": "read_task_queue: failed"}
	var content := f.get_as_text()
	f.close()
	return {"result": content if not content.is_empty() else "(empty task queue)",
		"chat_icon": "📋", "chat_msg": "read_task_queue: " + str(content.length()) + " chars"}

func handle_update_task_queue(args: Dictionary, folder_path: String, bot_id: String) -> Dictionary:
	var content: String = args.get("content", "")
	var codebots_dir := folder_path.path_join(".codebots")
	if not DirAccess.dir_exists_absolute(codebots_dir):
		DirAccess.make_dir_recursive_absolute(codebots_dir)
	# Write markdown
	var md_f := FileAccess.open(_get_tasks_md_path(folder_path, bot_id), FileAccess.WRITE)
	if not md_f:
		return {"result": "Error: could not write task queue.", "chat_icon": "📋", "chat_msg": "update_task_queue: failed"}
	md_f.store_string(content)
	md_f.close()
	# Also write JSON
	var tasks := _parse_markdown_tasks(content)
	var json_f := FileAccess.open(_get_tasks_json_path(folder_path, bot_id), FileAccess.WRITE)
	if json_f:
		json_f.store_string(JSON.stringify(tasks, "  "))
		json_f.close()
	return {"result": "OK: task queue updated (" + str(tasks.size()) + " tasks).",
		"chat_icon": "📋", "chat_msg": "update_task_queue: " + str(tasks.size()) + " tasks"}

func _parse_markdown_tasks(content: String) -> Array:
	var tasks: Array = []
	for line: String in content.split("\n"):
		var stripped := line.strip_edges()
		if stripped.begins_with("- [ ] ") or stripped.begins_with("- [x] ") or stripped.begins_with("- [X] "):
			var done := not stripped.begins_with("- [ ] ")
			var text := stripped.substr(6).strip_edges()
			tasks.append({"text": text, "done": done})
		elif stripped.begins_with("[ ] ") or stripped.begins_with("[x] ") or stripped.begins_with("[X] "):
			var done := not stripped.begins_with("[ ] ")
			var text := stripped.substr(4).strip_edges()
			tasks.append({"text": text, "done": done})
	return tasks

func _render_tasks_markdown(tasks: Array) -> String:
	var lines: PackedStringArray = []
	for t: Dictionary in tasks:
		var check := "[x]" if t.get("done", false) else "[ ]"
		lines.append("- " + check + " " + str(t.get("text", "")))
	return "\n".join(lines)
