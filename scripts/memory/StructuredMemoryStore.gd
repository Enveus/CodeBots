class_name StructuredMemoryStore
extends RefCounted

## Per-bot structured memory store: typed, searchable, updatable entries.
## Stored as a JSON array in .codebots/memory/{bot_id}.json.
## Complements write_bot_note (flat .md) with queryable CRUD ops.

const MEMORY_DIR := ".codebots/memory"
const MAX_ACTIVE := 500

const VALID_TYPES: Array = [
	"note", "failure", "goal", "decision", "fact", "observation", "plan",
]

func _store_path(folder_path: String, bot_id: String) -> String:
	return folder_path.path_join(MEMORY_DIR).path_join(bot_id + ".json")

func _ensure_dir(folder_path: String) -> void:
	var dir := folder_path.path_join(MEMORY_DIR)
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)

func load_entries(folder_path: String, bot_id: String) -> Array:
	var path := _store_path(folder_path, bot_id)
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

func _save_entries(entries: Array, folder_path: String, bot_id: String) -> void:
	_ensure_dir(folder_path)
	var f := FileAccess.open(_store_path(folder_path, bot_id), FileAccess.WRITE)
	if not f:
		return
	f.store_string(JSON.stringify(entries, "\t"))
	f.close()

func handle_memory_write(args: Dictionary, folder_path: String, bot_id: String) -> Dictionary:
	var etype: String = args.get("type", "note") as String
	var content: String = args.get("content", "") as String
	var tags_raw: Variant = args.get("tags", [])
	var tags: Array = tags_raw if tags_raw is Array else []
	var priority: String = args.get("priority", "normal") as String

	if content.is_empty():
		return {"result": "Error: content is required.", "chat_icon": "🧠", "chat_msg": "memory_write: (empty)"}
	if not etype in VALID_TYPES:
		return {"result": "Error: type must be one of: " + ", ".join(VALID_TYPES),
			"chat_icon": "🧠", "chat_msg": "memory_write: invalid type '" + etype + "'"}

	var ts: float = Time.get_unix_time_from_system()
	var uid: String = "sms-" + str(Time.get_ticks_msec())
	var entry: Dictionary = {
		"id": uid,
		"type": etype,
		"content": content,
		"tags": tags,
		"priority": priority,
		"status": "active",
		"created_by": bot_id,
		"created_at": ts,
		"updated_at": ts,
	}

	var entries := load_entries(folder_path, bot_id)
	entries.append(entry)
	if entries.size() > MAX_ACTIVE:
		entries = entries.slice(entries.size() - MAX_ACTIVE)
	_save_entries(entries, folder_path, bot_id)

	return {"result": "OK: memory entry saved.\nid=" + uid + "\ntype=" + etype,
		"chat_icon": "🧠", "chat_msg": "memory_write: [" + etype + "] id=" + uid}

func handle_memory_query(args: Dictionary, folder_path: String, bot_id: String) -> Dictionary:
	var q: String = args.get("query", "") as String
	var filter_type: String = args.get("type", "") as String
	var limit: int = args.get("limit", 20) as int

	var entries := load_entries(folder_path, bot_id)
	var active: Array = []
	for e: Variant in entries:
		if e is Dictionary and (e as Dictionary).get("status", "active") as String != "deleted":
			active.append(e)

	if not filter_type.is_empty():
		var filtered: Array = []
		for e: Variant in active:
			if e is Dictionary and (e as Dictionary).get("type", "") as String == filter_type:
				filtered.append(e)
		active = filtered

	var results: Array = []
	if q.is_empty():
		var start: int = max(0, active.size() - limit)
		results = active.slice(start)
	else:
		var idx := KeywordIndex.build(active)
		var matched_ids := KeywordIndex.query(idx, q)
		var id_map: Dictionary = {}
		for e: Variant in active:
			if e is Dictionary:
				id_map[(e as Dictionary).get("id", "")] = e
		for eid: Variant in matched_ids:
			if id_map.has(eid):
				results.append(id_map[eid])
			if results.size() >= limit:
				break

	if results.is_empty():
		return {"result": "(no memory entries" + (" matching '" + q + "'" if not q.is_empty() else "") + ")",
			"chat_icon": "🧠", "chat_msg": "memory_query: (no results)"}

	var lines: PackedStringArray = []
	for e: Variant in results:
		if not e is Dictionary:
			continue
		var entry: Dictionary = e as Dictionary
		var eid: String = entry.get("id", "?") as String
		var etype: String = entry.get("type", "?") as String
		var econtent: String = entry.get("content", "") as String
		var etags: Array = entry.get("tags", [])
		var tag_str := ""
		if not etags.is_empty():
			var ts_parts: PackedStringArray = []
			for t: Variant in etags:
				ts_parts.append(t as String)
			tag_str = " [" + ", ".join(ts_parts) + "]"
		lines.append("[" + etype.to_upper() + "]" + tag_str + " (id=" + eid + ")\n  " + econtent.left(160))

	return {"result": "\n".join(lines),
		"chat_icon": "🧠", "chat_msg": "memory_query: " + str(results.size()) + " result(s)"}

func handle_memory_update(args: Dictionary, folder_path: String, bot_id: String) -> Dictionary:
	var entry_id: String = args.get("id", "") as String
	var new_content: String = args.get("content", "") as String

	if entry_id.is_empty():
		return {"result": "Error: id is required.", "chat_icon": "🧠", "chat_msg": "memory_update: (no id)"}
	if new_content.is_empty():
		return {"result": "Error: content is required.", "chat_icon": "🧠", "chat_msg": "memory_update: (empty)"}

	var entries := load_entries(folder_path, bot_id)
	var found := false
	for i in range(entries.size()):
		var e: Variant = entries[i]
		if e is Dictionary and (e as Dictionary).get("id", "") as String == entry_id:
			var e_dict: Dictionary = e as Dictionary
			e_dict["content"] = new_content
			e_dict["updated_at"] = Time.get_unix_time_from_system()
			found = true
			break

	if not found:
		return {"result": "Error: entry '" + entry_id + "' not found.",
			"chat_icon": "🧠", "chat_msg": "memory_update: not found"}
	_save_entries(entries, folder_path, bot_id)
	return {"result": "OK: entry " + entry_id + " updated.", "chat_icon": "🧠", "chat_msg": "memory_update: updated"}

func handle_memory_delete(args: Dictionary, folder_path: String, bot_id: String) -> Dictionary:
	var entry_id: String = args.get("id", "") as String

	if entry_id.is_empty():
		return {"result": "Error: id is required.", "chat_icon": "🧠", "chat_msg": "memory_delete: (no id)"}

	var entries := load_entries(folder_path, bot_id)
	var found := false
	for i in range(entries.size()):
		var e: Variant = entries[i]
		if e is Dictionary and (e as Dictionary).get("id", "") as String == entry_id:
			var e_dict: Dictionary = e as Dictionary
			e_dict["status"] = "deleted"
			e_dict["updated_at"] = Time.get_unix_time_from_system()
			found = true
			break

	if not found:
		return {"result": "Error: entry '" + entry_id + "' not found.",
			"chat_icon": "🧠", "chat_msg": "memory_delete: not found"}
	_save_entries(entries, folder_path, bot_id)
	return {"result": "OK: entry " + entry_id + " deleted.", "chat_icon": "🧠", "chat_msg": "memory_delete: deleted"}
