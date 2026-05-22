class_name MemoryToolDefs
extends RefCounted

static func get_all() -> Array:
	return [
		# ── Memory ────────────────────────────────────────────────────────────
		{
			"type": "function", "function": {
				"name": "write_bot_note",
				"description": "Append a note to persistent memory. Use to record findings, decisions, and observations between sessions.",
				"parameters": {"type": "object",
					"properties": {"content": {"type": "string", "description": "Text to append (markdown)."}},
					"required": ["content"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "read_bot_note",
				"description": "Read your persistent notes for this project.",
				"parameters": {"type": "object", "properties": {}, "required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "read_goals",
				"description": "Read your persistent goal list for this project.",
				"parameters": {"type": "object", "properties": {}, "required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "update_goals",
				"description": "Overwrite your goal list. Maintain a markdown checklist with [ ] and [x] items.",
				"parameters": {"type": "object",
					"properties": {"content": {"type": "string", "description": "Complete goals file content (markdown checklist)."}},
					"required": ["content"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "update_persona",
				"description": "Overwrite your self-description file. Describe your specialization, strengths, known pitfalls, and preferred approach.",
				"parameters": {"type": "object",
					"properties": {"description": {"type": "string", "description": "Your self-description in markdown."}},
					"required": ["description"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "log_failure",
				"description": "Record a failure in persistent memory. Call when an approach doesn't work to avoid repeating it.",
				"parameters": {"type": "object",
					"properties": {
						"content": {"type": "string", "description": "What failed and what happened."},
						"tool": {"type": "string", "description": "Optional: which tool or operation failed."},
						"root_cause": {"type": "string", "description": "Optional: the underlying reason it failed."},
						"avoid_next_time": {"type": "string", "description": "Optional: what to do differently next time."}
					},
					"required": ["content"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "read_failures",
				"description": "Read your failure log — past approaches that didn't work.",
				"parameters": {"type": "object", "properties": {}, "required": []}
			}
		},
		# ── Task queue ────────────────────────────────────────────────────────
		{
			"type": "function", "function": {
				"name": "read_task_queue",
				"description": "Read your current task queue — short-term work items for the active session.",
				"parameters": {"type": "object", "properties": {}, "required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "update_task_queue",
				"description": "Overwrite your task queue (markdown checklist with [ ] and [x] items).",
				"parameters": {"type": "object",
					"properties": {"content": {"type": "string", "description": "Complete task queue content."}},
					"required": ["content"]}
			}
		},
		# ── Structured per-bot memory (queryable CRUD) ────────────────────────────
		{
			"type": "function", "function": {
				"name": "memory_write",
				"description": "Write a typed, searchable entry to your structured memory store. Unlike write_bot_note (append-only markdown), these entries can be queried, updated, and deleted by id.",
				"parameters": {"type": "object",
					"properties": {
						"type": {"type": "string", "description": "note | failure | goal | decision | fact | observation | plan"},
						"content": {"type": "string", "description": "Entry content (plain text or markdown)."},
						"tags": {"type": "array", "items": {"type": "string"}, "description": "Optional keyword tags for search."},
						"priority": {"type": "string", "description": "normal | high | critical (default: normal)"}
					},
					"required": ["type", "content"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "memory_query",
				"description": "Search your structured memory entries by keyword. Returns entries ranked by relevance. Use after memory_write to retrieve past notes, decisions, or failures.",
				"parameters": {"type": "object",
					"properties": {
						"query": {"type": "string", "description": "Keyword search string (leave empty to list recent entries)."},
						"type": {"type": "string", "description": "Optional: filter by type (note | failure | goal | decision | fact | observation | plan)."},
						"limit": {"type": "integer", "description": "Max results to return (default 20)."}
					},
					"required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "memory_update",
				"description": "Update the content of an existing structured memory entry by id. Use memory_query first to find the entry id.",
				"parameters": {"type": "object",
					"properties": {
						"id": {"type": "string", "description": "Entry id (from memory_write result or memory_query result)."},
						"content": {"type": "string", "description": "New content to replace the existing content."}
					},
					"required": ["id", "content"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "memory_delete",
				"description": "Soft-delete a structured memory entry by id (marks it deleted; does not remove from file).",
				"parameters": {"type": "object",
					"properties": {
						"id": {"type": "string", "description": "Entry id to delete."}
					},
					"required": ["id"]}
			}
		},
		# ── Project memory ────────────────────────────────────────────────────
		{
			"type": "function", "function": {
				"name": "read_project_memory",
				"description": "Read shared project memory: facts, decisions, open questions, known issues that all bots can see.",
				"parameters": {"type": "object", "properties": {}, "required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "write_project_memory",
				"description": "Append an entry to shared project memory.",
				"parameters": {"type": "object",
					"properties": {
						"type": {"type": "string", "description": "fact | decision | open_question | known_issue | architecture"},
						"content": {"type": "string", "description": "The memory entry content."}
					},
					"required": ["type", "content"]}
			}
		},
	]
