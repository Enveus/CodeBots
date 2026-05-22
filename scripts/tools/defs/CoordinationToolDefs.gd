class_name CoordinationToolDefs
extends RefCounted

static func get_all() -> Array:
	return [
		# ── Observation ───────────────────────────────────────────────────────
		{
			"type": "function", "function": {
				"name": "get_game_log",
				"description": "Get recent game event log — bot state changes, tool calls, errors.",
				"parameters": {"type": "object", "properties": {}, "required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "get_ai_log",
				"description": "Get recent OpenRouter API request/response log. compact=true (default) shows header-only summaries.",
				"parameters": {"type": "object",
					"properties": {"compact": {"type": "boolean", "description": "True (default) for summaries. False for full raw JSON."}},
					"required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "get_bot_stats",
				"description": "Get status and configuration of all bots in the station.",
				"parameters": {"type": "object", "properties": {}, "required": []}
			}
		},
		# ── Coordination ──────────────────────────────────────────────────────
		{
			"type": "function", "function": {
				"name": "send_to_bot",
				"description": "Queue a message for another bot.",
				"parameters": {"type": "object",
					"properties": {
						"bot_name": {"type": "string", "description": "Name of the target bot."},
						"message": {"type": "string", "description": "Message content to send."}
					},
					"required": ["bot_name", "message"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "set_bot_config",
				"description": "Configure your operational settings. Keys: autonomous_enabled, idle_timeout_minutes, reflection_enabled, mode.",
				"parameters": {"type": "object",
					"properties": {
						"key": {"type": "string", "description": "Setting to change."},
						"value": {"type": "string", "description": "New value. Booleans: 'true'/'false'."}
					},
					"required": ["key", "value"]}
			}
		},
		# ── Stored results ────────────────────────────────────────────────────
		{
			"type": "function", "function": {
				"name": "read_tool_result",
				"description": "Retrieve a previously stored tool result by ID, avoiding re-reading files. Call with no result_id to list available IDs from this session.",
				"parameters": {"type": "object",
					"properties": {"result_id": {"type": "string", "description": "ID from a previous read (e.g. 'i0_rf_Main.gd'). Omit to list available IDs."}},
					"required": []}
			}
		},
	]
