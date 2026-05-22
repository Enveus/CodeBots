class_name SessionLogger
extends RefCounted
# Writes JSONL session logs to .codebots/sessions/{session_id}/
# Files: raw_requests.jsonl, raw_responses.jsonl, tool_events.jsonl, session_summary.md

var _bot_id: String = ""
var _session_id: String = ""
var _session_dir: String = ""
var _active: bool = false

func start(folder_path: String, bot_id: String) -> void:
	if folder_path.is_empty():
		return
	_bot_id = bot_id
	var t := Time.get_datetime_dict_from_system()
	_session_id = "%04d%02d%02d_%02d%02d%02d_%s" % [
		t.year, t.month, t.day, t.hour, t.minute, t.second,
		bot_id.replace(" ", "_")
	]
	_session_dir = folder_path.path_join(".codebots").path_join("sessions").path_join(_session_id)
	DirAccess.make_dir_recursive_absolute(_session_dir)
	_active = true

func log_request(body: Dictionary) -> void:
	if not _active:
		return
	_append_jsonl("raw_requests.jsonl", body)

func log_response(response: Dictionary) -> void:
	if not _active:
		return
	_append_jsonl("raw_responses.jsonl", response)

func log_tool_event(tool_name: String, args: Dictionary, result: Dictionary, blocked: bool) -> void:
	if not _active:
		return
	var event: Dictionary = {
		"ts": Time.get_unix_time_from_system(),
		"tool": tool_name,
		"args": args,
		"blocked": blocked,
		"result_snippet": str(result.get("result", "")).left(200),
		"chat_msg": result.get("chat_msg", ""),
	}
	_append_jsonl("tool_events.jsonl", event)

func finish(stats: Dictionary, prompt: String) -> void:
	if not _active:
		return
	_active = false
	var t := Time.get_datetime_dict_from_system()
	var ts := "%04d-%02d-%02d %02d:%02d:%02d" % [t.year, t.month, t.day, t.hour, t.minute, t.second]
	var prompt_t: int = stats.get("prompt_tokens", 0)
	var completion_t: int = stats.get("completion_tokens", 0)
	var cached_t: int = stats.get("cached_tokens", 0)
	var lines: PackedStringArray = []
	lines.append("# Session: " + _session_id)
	lines.append("**Bot:** " + _bot_id)
	lines.append("**Time:** " + ts)
	lines.append("**Prompt:** " + prompt.left(200))
	lines.append("")
	lines.append("## Cost")
	lines.append("- Tool rounds: " + str(stats.get("iterations", 0)))
	lines.append("- Tool calls: " + str(stats.get("tool_calls", 0)))
	lines.append("- Prompt tokens: " + str(prompt_t) + " (" + str(cached_t) + " cached)")
	lines.append("- Completion tokens: " + str(completion_t))
	lines.append("- Total tokens: " + str(prompt_t + completion_t))
	var f := FileAccess.open(_session_dir.path_join("session_summary.md"), FileAccess.WRITE)
	if f:
		f.store_string("\n".join(lines))
		f.close()

func _append_jsonl(filename: String, data: Dictionary) -> void:
	var path := _session_dir.path_join(filename)
	var f: FileAccess
	if FileAccess.file_exists(path):
		f = FileAccess.open(path, FileAccess.READ_WRITE)
		if f:
			f.seek_end(0)
	else:
		f = FileAccess.open(path, FileAccess.WRITE)
	if not f:
		return
	f.store_string(JSON.stringify(data) + "\n")
	f.close()

func get_session_id() -> String:
	return _session_id

func is_active() -> bool:
	return _active
