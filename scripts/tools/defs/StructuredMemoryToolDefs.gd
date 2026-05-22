class_name StructuredMemoryToolDefs
extends RefCounted

static func get_all() -> Array:
	return [
		{
			"type": "function", "function": {
				"name": "write_project_memory_entry",
				"description": "Write a structured memory entry to the project memory store. types: decision, fact, known_issue, open_question, architecture, risk, task_note.",
				"parameters": {"type": "object",
					"properties": {
						"type": {"type": "string", "description": "decision | fact | known_issue | open_question | architecture | risk | task_note"},
						"topic": {"type": "string", "description": "Short topic label for this entry."},
						"content": {"type": "string", "description": "The memory content."},
						"status": {"type": "string", "description": "active | archived | superseded. Default: active."},
						"evidence": {"type": "array", "description": "File paths or references that support this entry.", "items": {"type": "string"}}
					},
					"required": ["type", "topic", "content"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "search_project_memory",
				"description": "Search structured project memory by query text and/or type filter.",
				"parameters": {"type": "object",
					"properties": {
						"query": {"type": "string", "description": "Text to search for. Leave empty to list all."},
						"type": {"type": "string", "description": "Optional type filter: decision | fact | known_issue | open_question | architecture | risk | task_note"}
					},
					"required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "get_recent_decisions",
				"description": "Get the 10 most recent architectural and design decisions from project memory.",
				"parameters": {"type": "object", "properties": {}, "required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "get_known_risks",
				"description": "Get all known risks recorded in project memory.",
				"parameters": {"type": "object", "properties": {}, "required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "get_open_questions",
				"description": "Get all open questions recorded in project memory.",
				"parameters": {"type": "object", "properties": {}, "required": []}
			}
		},
	]
