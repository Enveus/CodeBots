class_name DelegationToolDefs
extends RefCounted

static func get_all() -> Array:
	return [
		{
			"type": "function", "function": {
				"name": "delegate_task",
				"description": "Send a structured delegation request to another bot. message_type: task_request | review_request | test_request | summary_request | approval_request | handoff | status_report.",
				"parameters": {"type": "object",
					"properties": {
						"to": {"type": "string", "description": "Target bot name."},
						"message_type": {"type": "string", "description": "task_request | review_request | test_request | summary_request | approval_request | handoff | status_report"},
						"task_id": {"type": "string", "description": "Task ID this delegation relates to."},
						"artifact": {"type": "string", "description": "proposal:// or patch-plan-xxx reference."},
						"expected_output": {"type": "string", "description": "What the target bot should produce (e.g. risk_report, test_result)."}
					},
					"required": ["to", "message_type"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "get_delegation_queue",
				"description": "Get all pending delegation messages addressed to this bot.",
				"parameters": {"type": "object", "properties": {}, "required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "respond_to_delegation",
				"description": "Reply to a delegation request with a response and updated status.",
				"parameters": {"type": "object",
					"properties": {
						"message_id": {"type": "string", "description": "The delegation message ID to reply to."},
						"response": {"type": "string", "description": "Your response/output for the requester."},
						"status": {"type": "string", "description": "completed | rejected | acted_on. Default: completed."}
					},
					"required": ["message_id", "response"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "assign_bot_role",
				"description": "Assign a role to a bot: architect | implementer | tester | reviewer | documenter | generalist.",
				"parameters": {"type": "object",
					"properties": {
						"bot_id": {"type": "string", "description": "Bot name to assign a role to."},
						"role": {"type": "string", "description": "architect | implementer | tester | reviewer | documenter | generalist"}
					},
					"required": ["bot_id", "role"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "get_bot_role",
				"description": "Get the current role of a bot. Omit bot_id to list all assigned roles.",
				"parameters": {"type": "object",
					"properties": {
						"bot_id": {"type": "string", "description": "Bot name. Omit to list all."}
					},
					"required": []}
			}
		},
	]
