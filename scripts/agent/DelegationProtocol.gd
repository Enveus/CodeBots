class_name DelegationProtocol
extends RefCounted

## Structured inter-bot delegation using typed messages.
## Extends MessageBus with task_request, review_request, test_request, etc.

const VALID_TYPES: Array = [
	"task_request", "review_request", "test_request", "summary_request",
	"approval_request", "handoff", "status_report",
]

const VALID_STATUSES: Array = ["queued", "read", "acted_on", "completed", "rejected"]

# Delegation messages persist to .codebots/delegations/
const DELEGATIONS_DIR := ".codebots/delegations"

func _dir(folder_path: String) -> String:
	return folder_path.path_join(DELEGATIONS_DIR)

func _save_message(msg: Dictionary, folder_path: String) -> String:
	var dir := _dir(folder_path)
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var msg_id: String = msg.get("id", "") as String
	var f := FileAccess.open(dir.path_join(msg_id + ".json"), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(msg, "\t"))
		f.close()
	return msg_id

func _load_message(msg_id: String, folder_path: String) -> Dictionary:
	var path := _dir(folder_path).path_join(msg_id + ".json")
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if not f:
		return {}
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		return parsed as Dictionary
	return {}

func _list_messages(folder_path: String, to_bot: String = "", filter_status: String = "") -> Array:
	var dir := _dir(folder_path)
	if not DirAccess.dir_exists_absolute(dir):
		return []
	var da := DirAccess.open(dir)
	if not da:
		return []
	var results: Array = []
	da.list_dir_begin()
	var entry := da.get_next()
	while not entry.is_empty():
		if entry.ends_with(".json"):
			var msg_id := entry.replace(".json", "")
			var msg := _load_message(msg_id, folder_path)
			if not msg.is_empty():
				var to: String = msg.get("to", "") as String
				var status: String = msg.get("status", "") as String
				var to_ok := to_bot.is_empty() or to == to_bot
				var status_ok := filter_status.is_empty() or status == filter_status
				if to_ok and status_ok:
					results.append(msg)
		entry = da.get_next()
	da.list_dir_end()
	results.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return (a.get("ts", 0.0) as float) < (b.get("ts", 0.0) as float))
	return results

# ── Tool handlers ─────────────────────────────────────────────────────────────

func handle_delegate_task(args: Dictionary, folder_path: String, from_bot: String) -> Dictionary:
	var to_bot: String = args.get("to", "") as String
	var msg_type: String = args.get("message_type", "task_request") as String
	var task_id: String = args.get("task_id", "") as String
	var artifact: String = args.get("artifact", "") as String
	var expected_output: String = args.get("expected_output", "") as String

	if to_bot.is_empty():
		return {"result": "Error: 'to' is required.", "chat_icon": "📨", "chat_msg": "delegate_task: (invalid)"}
	if not msg_type in VALID_TYPES:
		return {"result": "Error: message_type must be one of: " + ", ".join(VALID_TYPES),
			"chat_icon": "📨", "chat_msg": "delegate_task: invalid type"}

	# Verify target bot exists
	var target_exists := false
	for w: Dictionary in GameData.workers:
		if w.get("name", "") as String == to_bot:
			target_exists = true
			break
	if not target_exists:
		return {"result": "Error: bot '" + to_bot + "' not found.", "chat_icon": "📨", "chat_msg": "delegate_task: not found"}

	var t := Time.get_datetime_dict_from_system()
	var msg_id := "del-%04d%02d%02d-%02d%02d%02d" % [t.year, t.month, t.day, t.hour, t.minute, t.second]
	var msg := {
		"id": msg_id,
		"type": msg_type,
		"from": from_bot,
		"to": to_bot,
		"task_id": task_id,
		"artifact": artifact,
		"expected_output": expected_output,
		"status": "queued",
		"ts": Time.get_unix_time_from_system(),
		"reply": "",
	}

	_save_message(msg, folder_path)
	# Also send via MessageBus for immediate notification
	MessageBus.send(from_bot, to_bot, "[" + msg_type + "] task=" + task_id + " expected=" + expected_output)

	return {
		"result": "Delegation sent: " + msg_id + "\n→ " + to_bot + " [" + msg_type + "] task=" + task_id,
		"delegation_id": msg_id,
		"chat_icon": "📨", "chat_msg": "delegate_task: → " + to_bot,
	}

func handle_get_delegation_queue(args: Dictionary, folder_path: String, bot_id: String) -> Dictionary:
	var messages := _list_messages(folder_path, bot_id, "queued")
	if messages.is_empty():
		return {"result": "(no pending delegations)", "chat_icon": "📨", "chat_msg": "get_delegation_queue: (empty)"}
	var lines: PackedStringArray = []
	for m: Variant in messages:
		var msg: Dictionary = m as Dictionary
		var msg_type: String = msg.get("type", "?") as String
		var from: String = msg.get("from", "?") as String
		var task_id: String = msg.get("task_id", "") as String
		var expected: String = msg.get("expected_output", "") as String
		var msg_id: String = msg.get("id", "") as String
		lines.append("[" + msg_type + "] from=" + from + " task=" + task_id + " expected=" + expected + " id=" + msg_id)
	return {"result": "\n".join(lines), "chat_icon": "📨",
		"chat_msg": "get_delegation_queue: " + str(messages.size())}

func handle_respond_to_delegation(args: Dictionary, folder_path: String, bot_id: String) -> Dictionary:
	var msg_id: String = args.get("message_id", "") as String
	var response: String = args.get("response", "") as String
	var new_status: String = args.get("status", "completed") as String

	var msg := _load_message(msg_id, folder_path)
	if msg.is_empty():
		return {"result": "Delegation not found: " + msg_id, "chat_icon": "📨", "chat_msg": "respond_to_delegation: not found"}
	if not new_status in VALID_STATUSES:
		new_status = "completed"
	msg["reply"] = response
	msg["status"] = new_status
	msg["replied_at"] = Time.get_unix_time_from_system()
	_save_message(msg, folder_path)

	var from_bot: String = msg.get("from", "") as String
	if not from_bot.is_empty():
		MessageBus.send(bot_id, from_bot, "[delegation_reply:" + msg_id + "] " + response.left(200))

	return {
		"result": "Delegation " + msg_id + " replied → " + new_status,
		"chat_icon": "📨", "chat_msg": "respond_to_delegation: " + new_status,
	}
