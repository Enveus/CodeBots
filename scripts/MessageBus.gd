extends Node
# Autoload: MessageBus

signal message_received(target_bot_id: String, message: Dictionary)

# World visualization signals — emitted by tool execution layer
signal tool_called(bot_id: String, tool_name: String)
signal task_state_changed(task_id: String, status: String)
signal approval_needed(bot_id: String, context: String)
signal validation_complete(passed: bool, summary: String)
signal patch_plan_created(plan_id: String, status: String)

var _queues: Dictionary = {}   # bot_id -> Array[{sender, content, status, ts}]
var _history: Array = []       # all messages for debug
const MAX_HISTORY := 200

func send(sender_id: String, target_id: String, content: String) -> void:
	if not _queues.has(target_id):
		_queues[target_id] = []
	var msg := {
		"sender": sender_id,
		"target": target_id,
		"content": content,
		"status": "queued",
		"ts": Time.get_unix_time_from_system(),
	}
	(_queues[target_id] as Array).append(msg)
	_history.append(msg)
	if _history.size() > MAX_HISTORY:
		_history.pop_front()
	GameManager.push_log(sender_id + " → " + target_id + ": " + content.left(60))
	message_received.emit(target_id, msg)

func broadcast_room(sender_id: String, room_name: String, content: String) -> void:
	for w: Dictionary in GameData.workers:
		var bid: String = w.get("name", "")
		if bid.is_empty() or bid == sender_id:
			continue
		var worker_project := _get_project_name(bid)
		if worker_project == room_name:
			send(sender_id, bid, "[broadcast:" + room_name + "] " + content)

func broadcast_all(sender_id: String, content: String) -> void:
	for w: Dictionary in GameData.workers:
		var bid: String = w.get("name", "")
		if not bid.is_empty() and bid != sender_id:
			send(sender_id, bid, "[broadcast:all] " + content)

func get_queued(bot_id: String) -> Array:
	if not _queues.has(bot_id):
		return []
	return (_queues[bot_id] as Array).filter(func(m: Dictionary) -> bool: return m.get("status", "") == "queued")

func mark_read(bot_id: String, index: int) -> void:
	if _queues.has(bot_id):
		var q: Array = _queues[bot_id]
		var queued: Array = q.filter(func(m: Dictionary) -> bool: return m.get("status", "") == "queued")
		if index < queued.size():
			(queued[index] as Dictionary)["status"] = "read"

func clear_queue(bot_id: String) -> void:
	_queues.erase(bot_id)

func get_history(limit: int = 20) -> Array:
	return _history.slice(max(0, _history.size() - limit))

func _get_project_name(bot_id: String) -> String:
	var worker_uid := ""
	for w: Dictionary in GameData.workers:
		if w.get("name", "") == bot_id:
			worker_uid = w.get("id", "")
			break
	for p: Dictionary in GameData.projects:
		if p.get("worker_id", "") == worker_uid:
			return p.get("name", "")
	return ""
