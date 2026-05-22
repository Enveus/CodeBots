class_name MemoryOps
extends RefCounted

const MAX_NOTES_CHARS := 4_000
const MAX_FAILURES_CHARS := 3_000

var _sms := StructuredMemoryStore.new()

func _get_notes_path(folder_path: String, bot_id: String) -> String:
	return folder_path.path_join(".codebots").path_join(bot_id + "_notes.md")

func _get_goals_path(folder_path: String, bot_id: String) -> String:
	return folder_path.path_join(".codebots").path_join(bot_id + "_goals.md")

func _get_persona_path(folder_path: String, bot_id: String) -> String:
	return folder_path.path_join(".codebots").path_join(bot_id + "_persona.md")

func _get_failures_path(folder_path: String, bot_id: String) -> String:
	return folder_path.path_join(".codebots").path_join(bot_id + "_failures.md")

func ensure_codebots_dir(folder_path: String) -> void:
	var d := folder_path.path_join(".codebots")
	if not DirAccess.dir_exists_absolute(d):
		DirAccess.make_dir_recursive_absolute(d)

func read_text_file(path: String, max_chars: int = 0) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if not f:
		return ""
	var content := f.get_as_text()
	f.close()
	if max_chars > 0 and content.length() > max_chars:
		return "...[earlier content truncated]\n\n" + content.right(max_chars)
	return content

func read_notes(folder_path: String, bot_id: String) -> String:
	return read_text_file(_get_notes_path(folder_path, bot_id), MAX_NOTES_CHARS)

func read_persona(folder_path: String, bot_id: String) -> String:
	return read_text_file(_get_persona_path(folder_path, bot_id), 2000)

func read_failures(folder_path: String, bot_id: String) -> String:
	return read_text_file(_get_failures_path(folder_path, bot_id), MAX_FAILURES_CHARS)

func _append_timestamped(path: String, content: String) -> bool:
	var t := Time.get_datetime_dict_from_system()
	var timestamp := "%04d-%02d-%02d %02d:%02d" % [t.year, t.month, t.day, t.hour, t.minute]
	var entry := "\n## " + timestamp + "\n" + content + "\n"
	var f: FileAccess
	if FileAccess.file_exists(path):
		f = FileAccess.open(path, FileAccess.READ_WRITE)
		if f:
			f.seek_end(0)
	else:
		f = FileAccess.open(path, FileAccess.WRITE)
	if not f:
		return false
	f.store_string(entry)
	f.close()
	return true

func maybe_summarize_notes(folder_path: String, bot_id: String) -> void:
	var notes_path := _get_notes_path(folder_path, bot_id)
	if not FileAccess.file_exists(notes_path):
		return
	var f := FileAccess.open(notes_path, FileAccess.READ)
	if not f:
		return
	var content := f.get_as_text()
	f.close()
	if content.length() <= MAX_NOTES_CHARS:
		return
	# Archive old content, keep last 2000 chars
	var archive_path := folder_path.path_join(".codebots").path_join(bot_id + "_notes.archive.md")
	var keep := content.right(2000)
	var archived := content.left(content.length() - 2000)
	var af: FileAccess
	if FileAccess.file_exists(archive_path):
		af = FileAccess.open(archive_path, FileAccess.READ_WRITE)
		if af:
			af.seek_end(0)
	else:
		af = FileAccess.open(archive_path, FileAccess.WRITE)
	if af:
		af.store_string(archived)
		af.close()
	var fw := FileAccess.open(notes_path, FileAccess.WRITE)
	if fw:
		fw.store_string("...[earlier content archived to " + bot_id + "_notes.archive.md]\n\n" + keep)
		fw.close()
	GameManager.push_log(bot_id + " notes summarized — archived " + str(archived.length()) + " chars")

func handle_write_bot_note(args: Dictionary, folder_path: String, bot_id: String) -> Dictionary:
	var content: String = args.get("content", "")
	if content.is_empty():
		return {"result": "Error: content is required.", "chat_icon": "📝", "chat_msg": "write_bot_note: (empty)"}
	ensure_codebots_dir(folder_path)
	if not _append_timestamped(_get_notes_path(folder_path, bot_id), content):
		return {"result": "Error: could not write notes.", "chat_icon": "📝", "chat_msg": "write_bot_note: failed"}
	GameManager.push_log(bot_id + " saved note (" + str(content.length()) + " chars)")
	maybe_summarize_notes(folder_path, bot_id)
	return {"result": "OK: note saved.", "chat_icon": "📝", "chat_msg": "write_bot_note: saved (" + str(content.length()) + " chars)"}

func handle_read_bot_note(folder_path: String, bot_id: String) -> Dictionary:
	var content := read_notes(folder_path, bot_id)
	return {"result": content if not content.is_empty() else "(no notes yet — use write_bot_note)",
		"chat_icon": "📝", "chat_msg": "read_bot_note: " + (str(content.length()) + " chars" if not content.is_empty() else "(empty)")}

func handle_read_goals(folder_path: String, bot_id: String) -> Dictionary:
	var content := read_text_file(_get_goals_path(folder_path, bot_id))
	return {"result": content if not content.is_empty() else "(no goals yet — use update_goals)",
		"chat_icon": "🎯", "chat_msg": "read_goals: " + (str(content.length()) + " chars" if not content.is_empty() else "(empty)")}

func handle_update_goals(args: Dictionary, folder_path: String, bot_id: String) -> Dictionary:
	var content: String = args.get("content", "")
	ensure_codebots_dir(folder_path)
	var f := FileAccess.open(_get_goals_path(folder_path, bot_id), FileAccess.WRITE)
	if not f:
		return {"result": "Error: could not write goals.", "chat_icon": "🎯", "chat_msg": "update_goals: failed"}
	f.store_string(content)
	f.close()
	return {"result": "OK: goals updated.", "chat_icon": "🎯", "chat_msg": "update_goals: " + str(content.length()) + " chars"}

func handle_update_persona(args: Dictionary, folder_path: String, bot_id: String) -> Dictionary:
	var content: String = args.get("description", "")
	ensure_codebots_dir(folder_path)
	var f := FileAccess.open(_get_persona_path(folder_path, bot_id), FileAccess.WRITE)
	if not f:
		return {"result": "Error: could not write persona.", "chat_icon": "🪪", "chat_msg": "update_persona: failed"}
	f.store_string(content)
	f.close()
	return {"result": "OK: persona updated.", "chat_icon": "🪪", "chat_msg": "update_persona: " + str(content.length()) + " chars"}

func handle_log_failure(args: Dictionary, folder_path: String, bot_id: String) -> Dictionary:
	var content: String = args.get("content", "")
	if content.is_empty():
		return {"result": "Error: content is required.", "chat_icon": "💀", "chat_msg": "log_failure: (empty)"}
	# Build structured entry from optional structured fields
	var tool_used: String = args.get("tool", "")
	var root_cause: String = args.get("root_cause", "")
	var avoid_next: String = args.get("avoid_next_time", "")
	var structured := content
	if not tool_used.is_empty() or not root_cause.is_empty() or not avoid_next.is_empty():
		var parts: PackedStringArray = [content]
		if not tool_used.is_empty():
			parts.append("**Tool:** " + tool_used)
		if not root_cause.is_empty():
			parts.append("**Root cause:** " + root_cause)
		if not avoid_next.is_empty():
			parts.append("**Avoid next time:** " + avoid_next)
		structured = "\n".join(parts)
	ensure_codebots_dir(folder_path)
	if not _append_timestamped(_get_failures_path(folder_path, bot_id), structured):
		return {"result": "Error: could not write failure log.", "chat_icon": "💀", "chat_msg": "log_failure: failed"}
	GameManager.push_log(bot_id + " logged failure (" + str(structured.length()) + " chars)")
	return {"result": "OK: failure logged.", "chat_icon": "💀", "chat_msg": "log_failure: saved (" + str(structured.length()) + " chars)"}

func handle_read_failures(folder_path: String, bot_id: String) -> Dictionary:
	var content := read_failures(folder_path, bot_id)
	return {"result": content if not content.is_empty() else "(no failures logged)",
		"chat_icon": "💀", "chat_msg": "read_failures: " + (str(content.length()) + " chars" if not content.is_empty() else "(empty)")}

# ── Structured memory store (queryable CRUD) ──────────────────────────────────

func handle_memory_write(args: Dictionary, folder_path: String, bot_id: String) -> Dictionary:
	return _sms.handle_memory_write(args, folder_path, bot_id)

func handle_memory_query(args: Dictionary, folder_path: String, bot_id: String) -> Dictionary:
	return _sms.handle_memory_query(args, folder_path, bot_id)

func handle_memory_update(args: Dictionary, folder_path: String, bot_id: String) -> Dictionary:
	return _sms.handle_memory_update(args, folder_path, bot_id)

func handle_memory_delete(args: Dictionary, folder_path: String, bot_id: String) -> Dictionary:
	return _sms.handle_memory_delete(args, folder_path, bot_id)
