extends Node

signal bot_selected(bot_data: Dictionary)
signal bot_state_changed(bot_id: String, new_state: int)
signal room_selected(project_data: Dictionary)

enum BotState {
	IDLE = 0,
	WORKING = 1,
	THINKING = 2,
	ERROR = 3,
	OFFLINE = 4,
	INSPECTING = 5,
	PLANNING = 6,
	WAITING_APPROVAL = 7,
	PATCHING = 8,
	VERIFYING = 9,
	SUMMARIZING = 10,
	BLOCKED = 11,
	REFLECTING = 12,
}

var bots: Dictionary = {}
var selected_bot_id: String = ""
# True while a bot session is running. HotReload watches this so it never
# reloads the scene mid-session — a reload would destroy the live agent.
var agent_working: bool = false
var log_lines: Array[String] = []
var ai_logs: Dictionary = {}
var last_activity: Dictionary = {}
const MAX_LOG := 60
const MAX_AI_LOG := 200
const MAX_TOKEN_LOG := 500
var token_usage_log: Array = []

func register_bot(bot_id: String, bot_node: Node) -> void:
	bots[bot_id] = {
		"id": bot_id,
		"name": bot_id,
		"state": BotState.IDLE,
		"node": bot_node,
		"progress": 0.0,
		"task": "Awaiting orders...",
		"tasks_completed": 0,
		"current_file": "",
	}
	push_log("Registered bot: " + bot_id)

func set_bot_state(bot_id: String, state: int) -> void:
	if bots.has(bot_id):
		bots[bot_id]["state"] = state
		if state == BotState.IDLE:
			last_activity[bot_id] = Time.get_unix_time_from_system()
		bot_state_changed.emit(bot_id, state)
		push_log(bot_id + " -> " + get_state_name(state))

func set_bot_progress(bot_id: String, progress: float) -> void:
	if bots.has(bot_id):
		bots[bot_id]["progress"] = clampf(progress, 0.0, 1.0)

func set_bot_task(bot_id: String, task: String) -> void:
	if bots.has(bot_id):
		bots[bot_id]["task"] = task

func set_bot_current_file(bot_id: String, file: String) -> void:
	if bots.has(bot_id):
		bots[bot_id]["current_file"] = file

func select_bot(bot_id: String) -> void:
	selected_bot_id = bot_id
	if bots.has(bot_id):
		push_log("Selected: " + bot_id)
		bot_selected.emit(bots[bot_id])

func select_room(project_data: Dictionary) -> void:
	room_selected.emit(project_data)

func deselect_bot() -> void:
	selected_bot_id = ""

func clear_bots() -> void:
	bots.clear()
	selected_bot_id = ""

func push_log(msg: String) -> void:
	var t := Time.get_time_dict_from_system()
	var line := "[%02d:%02d:%02d] %s" % [t.hour, t.minute, t.second, msg]
	log_lines.append(line)
	if log_lines.size() > MAX_LOG:
		log_lines.pop_front()
	print(line)

func push_ai_log(bot_id: String, entry: String) -> void:
	if not ai_logs.has(bot_id):
		ai_logs[bot_id] = []
	(ai_logs[bot_id] as Array).append(entry)
	if (ai_logs[bot_id] as Array).size() > MAX_AI_LOG:
		(ai_logs[bot_id] as Array).pop_front()

func push_token_usage(bot_id: String, data: Dictionary) -> void:
	var entry := data.duplicate()
	entry["bot_id"] = bot_id
	entry["ts"] = Time.get_unix_time_from_system()
	token_usage_log.append(entry)
	if token_usage_log.size() > MAX_TOKEN_LOG:
		token_usage_log.pop_front()

## Returns the total API cost (in USD) logged for bot_id in the last hour.
## Used by autonomous triggers to enforce per-session cost limits.
func get_session_cost(bot_id: String) -> float:
	var total: float = 0.0
	var cutoff: float = Time.get_unix_time_from_system() - 3600.0
	for entry: Variant in token_usage_log:
		if not (entry is Dictionary):
			continue
		var e: Dictionary = entry as Dictionary
		var bid: String = e.get("bot_id", "") as String
		if bid != bot_id:
			continue
		var ts_raw: Variant = e.get("ts", 0.0)
		var ts: float = ts_raw if ts_raw is float else 0.0
		if ts < cutoff:
			continue
		var cost_raw: Variant = e.get("cost", 0.0)
		if cost_raw is float:
			total += cost_raw as float
		elif cost_raw is int:
			total += float(cost_raw as int)
	return total

func get_state_name(state: int) -> String:
	match state:
		BotState.IDLE:            return "IDLE"
		BotState.WORKING:         return "WORKING"
		BotState.THINKING:        return "THINKING"
		BotState.ERROR:           return "ERROR"
		BotState.OFFLINE:         return "OFFLINE"
		BotState.INSPECTING:      return "INSPECTING"
		BotState.PLANNING:        return "PLANNING"
		BotState.WAITING_APPROVAL: return "WAITING"
		BotState.PATCHING:        return "PATCHING"
		BotState.VERIFYING:       return "VERIFYING"
		BotState.SUMMARIZING:     return "SUMMARIZING"
		BotState.BLOCKED:         return "BLOCKED"
		BotState.REFLECTING:      return "REFLECTING"
	return "UNKNOWN"

func get_state_color(state: int) -> Color:
	match state:
		BotState.IDLE:            return Color("#00ccff")
		BotState.WORKING:         return Color("#00ff44")
		BotState.THINKING:        return Color("#ffaa00")
		BotState.ERROR:           return Color("#ff2244")
		BotState.OFFLINE:         return Color("#445566")
		BotState.INSPECTING:      return Color("#44aaff")
		BotState.PLANNING:        return Color("#aa88ff")
		BotState.WAITING_APPROVAL: return Color("#ffdd00")
		BotState.PATCHING:        return Color("#ff8800")
		BotState.VERIFYING:       return Color("#88ff88")
		BotState.SUMMARIZING:     return Color("#aaddff")
		BotState.BLOCKED:         return Color("#ff4444")
		BotState.REFLECTING:      return Color("#88aacc")
	return Color.WHITE
