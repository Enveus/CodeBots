class_name DebugLogOps
extends RefCounted

const MAX_LOG_LINES := 50

func handle_get_game_log() -> Dictionary:
	var lines: Array[String] = GameManager.log_lines
	var n: int = mini(lines.size(), MAX_LOG_LINES)
	var recent := "\n".join(lines.slice(lines.size() - n))
	return {"result": recent if not recent.is_empty() else "(no game log yet)",
		"chat_icon": "📋", "chat_msg": "get_game_log: " + str(n) + " lines"}

func handle_get_ai_log(args: Dictionary, bot_id: String) -> Dictionary:
	var compact_raw: Variant = args.get("compact", true)
	var compact: bool = compact_raw if compact_raw is bool else true
	var logs: Array = GameManager.ai_logs.get(bot_id, [])
	var start_idx: int = max(0, logs.size() - 5)
	var recent_logs: Array = logs.slice(start_idx)
	var combined: String
	if compact:
		var summary_lines: PackedStringArray = []
		for entry: String in recent_logs:
			var first_line := entry.split("\n")[0] if "\n" in entry else entry
			summary_lines.append(first_line.left(160))
		combined = "\n".join(summary_lines)
	else:
		combined = "\n---\n".join(recent_logs)
		if combined.length() > 6000:
			combined = "...[truncated]\n\n" + combined.right(6000)
	return {"result": combined if not combined.is_empty() else "(no AI log yet)",
		"chat_icon": "🔬", "chat_msg": "get_ai_log: " + str(recent_logs.size()) + " entries" + (" (compact)" if compact else " (full)")}

func handle_get_bot_stats(bot_id: String) -> Dictionary:
	var stats: Dictionary = {}
	for w: Dictionary in GameData.workers:
		var wid: String = w.get("name", "")
		if wid.is_empty():
			continue
		var state_name := "unregistered"
		var last_active := 0.0
		if GameManager.bots.has(wid):
			state_name = GameManager.get_state_name(GameManager.bots[wid].get("state", 0))
			last_active = GameManager.last_activity.get(wid, 0.0)
		stats[wid] = {
			"state": state_name,
			"model": w.get("model", ""),
			"mode": w.get("mode", "apply"),
			"tools_enabled": w.get("tools_enabled", false),
			"autonomous_enabled": w.get("autonomous_enabled", false),
			"reflection_enabled": w.get("reflection_enabled", false),
			"is_self": wid == bot_id,
			"idle_seconds": int(Time.get_unix_time_from_system() - last_active) if last_active > 0 else -1,
		}
	return {"result": JSON.stringify(stats, "  "), "chat_icon": "📊",
		"chat_msg": "get_bot_stats: " + str(stats.size()) + " bots"}
