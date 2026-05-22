class_name ProjectMemoryStore
extends RefCounted

## Structured, queryable project memory stored in .codebots/memory/entries.json.
## Replaces the flat markdown project_memory.md with typed, searchable JSON entries.

const MEMORY_DIR := ".codebots/memory"
const ENTRIES_FILE := "entries.json"
const ARCHIVE_FILE := "entries.archive.json"
const MAX_ACTIVE_ENTRIES := 200

const VALID_TYPES: Array = [
	"decision", "fact", "known_issue", "open_question",
	"architecture", "risk", "task_note",
]

func _entries_path(folder_path: String) -> String:
	return folder_path.path_join(MEMORY_DIR).path_join(ENTRIES_FILE)

func _archive_path(folder_path: String) -> String:
	return folder_path.path_join(MEMORY_DIR).path_join(ARCHIVE_FILE)

func _load_entries(folder_path: String) -> Array:
	var path := _entries_path(folder_path)
	if not FileAccess.file_exists(path):
		return []
	var f := FileAccess.open(path, FileAccess.READ)
	if not f:
		return []
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Array:
		return parsed as Array
	return []

func _save_entries(entries: Array, folder_path: String) -> void:
	var dir := folder_path.path_join(MEMORY_DIR)
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(_entries_path(folder_path), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(entries, "\t"))
		f.close()

func _maybe_archive(entries: Array, folder_path: String) -> Array:
	if entries.size() <= MAX_ACTIVE_ENTRIES:
		return entries
	var archive_count := entries.size() - MAX_ACTIVE_ENTRIES
	var to_archive := entries.slice(0, archive_count)
	var remaining := entries.slice(archive_count)
	# Append to archive
	var archive := _load_archive(folder_path)
	archive.append_array(to_archive)
	var dir := folder_path.path_join(MEMORY_DIR)
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var af := FileAccess.open(_archive_path(folder_path), FileAccess.WRITE)
	if af:
		af.store_string(JSON.stringify(archive, "\t"))
		af.close()
	return remaining

func _load_archive(folder_path: String) -> Array:
	var path := _archive_path(folder_path)
	if not FileAccess.file_exists(path):
		return []
	var f := FileAccess.open(path, FileAccess.READ)
	if not f:
		return []
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Array:
		return parsed as Array
	return []

# ── Tool handlers ─────────────────────────────────────────────────────────────

func handle_write_project_memory_entry(args: Dictionary, folder_path: String, bot_id: String) -> Dictionary:
	var entry_type: String = args.get("type", "fact") as String
	var topic: String = args.get("topic", "") as String
	var content: String = args.get("content", "") as String
	if content.is_empty():
		return {"result": "Error: content is required.", "chat_icon": "🧠", "chat_msg": "write_project_memory_entry: (empty)"}
	if not entry_type in VALID_TYPES:
		return {"result": "Error: type must be one of: " + ", ".join(VALID_TYPES),
			"chat_icon": "🧠", "chat_msg": "write_project_memory_entry: invalid type"}

	var entry := {
		"id": "mem-" + str(Time.get_unix_time_from_system()).replace(".", ""),
		"type": entry_type,
		"topic": topic,
		"content": content,
		"status": args.get("status", "active") as String,
		"created_by": bot_id,
		"created_at": Time.get_unix_time_from_system(),
		"evidence": args.get("evidence", []),
	}

	var entries := _load_entries(folder_path)
	entries.append(entry)
	entries = _maybe_archive(entries, folder_path)
	_save_entries(entries, folder_path)

	return {
		"result": "Memory entry saved: [" + entry_type.to_upper() + "] " + topic,
		"chat_icon": "🧠", "chat_msg": "write_project_memory_entry: [" + entry_type + "]",
	}

func handle_search_project_memory(args: Dictionary, folder_path: String) -> Dictionary:
	var query: String = args.get("query", "") as String
	var filter_type: String = args.get("type", "") as String
	var entries := _load_entries(folder_path)
	var results: Array = []
	var q := query.to_lower()

	for e: Variant in entries:
		if not e is Dictionary:
			continue
		var entry: Dictionary = e as Dictionary
		var etype: String = entry.get("type", "") as String
		var topic: String = entry.get("topic", "") as String
		var econtent: String = entry.get("content", "") as String
		if not filter_type.is_empty() and etype != filter_type:
			continue
		if query.is_empty() or q in topic.to_lower() or q in econtent.to_lower():
			results.append("[" + etype.to_upper() + "] " + topic + ": " + econtent.left(120))

	if results.is_empty():
		return {"result": "(no memory entries" + (" for query '" + query + "'" if not query.is_empty() else "") + ")",
			"chat_icon": "🧠", "chat_msg": "search_project_memory: (empty)"}
	return {"result": "\n".join(results), "chat_icon": "🧠",
		"chat_msg": "search_project_memory: " + str(results.size()) + " result(s)"}

func handle_get_recent_decisions(folder_path: String) -> Dictionary:
	var entries := _load_entries(folder_path)
	var decisions: Array = []
	for e: Variant in entries:
		if not e is Dictionary:
			continue
		var entry: Dictionary = e as Dictionary
		if entry.get("type", "") as String == "decision":
			decisions.append(entry)
	# Sort by created_at desc — most recent first
	decisions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return (a.get("created_at", 0.0) as float) > (b.get("created_at", 0.0) as float))
	var recent := decisions.slice(0, 10)
	if recent.is_empty():
		return {"result": "(no decisions recorded yet)", "chat_icon": "🧠", "chat_msg": "get_recent_decisions: (none)"}
	var lines: PackedStringArray = []
	for d: Variant in recent:
		var entry: Dictionary = d as Dictionary
		var topic: String = entry.get("topic", "") as String
		var content: String = entry.get("content", "") as String
		var status: String = entry.get("status", "") as String
		lines.append("[" + status.to_upper() + "] " + topic + ": " + content.left(100))
	return {"result": "\n".join(lines), "chat_icon": "🧠", "chat_msg": "get_recent_decisions: " + str(recent.size())}

func handle_get_known_risks(folder_path: String) -> Dictionary:
	return _filter_by_type(folder_path, "risk", "get_known_risks")

func handle_get_open_questions(folder_path: String) -> Dictionary:
	return _filter_by_type(folder_path, "open_question", "get_open_questions")

func _filter_by_type(folder_path: String, entry_type: String, tool_name: String) -> Dictionary:
	var entries := _load_entries(folder_path)
	var results: Array = []
	for e: Variant in entries:
		if not e is Dictionary:
			continue
		var entry: Dictionary = e as Dictionary
		if entry.get("type", "") as String == entry_type:
			var topic: String = entry.get("topic", "") as String
			var content: String = entry.get("content", "") as String
			results.append("• " + topic + ": " + content.left(120))
	if results.is_empty():
		return {"result": "(no " + entry_type.replace("_", " ") + " entries)", "chat_icon": "🧠", "chat_msg": tool_name + ": (none)"}
	return {"result": "\n".join(results), "chat_icon": "🧠", "chat_msg": tool_name + ": " + str(results.size())}
