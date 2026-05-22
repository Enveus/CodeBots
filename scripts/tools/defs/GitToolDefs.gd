class_name GitToolDefs
extends RefCounted

static func get_all() -> Array:
	return [
		# ── Git ───────────────────────────────────────────────────────────────
		{
			"type": "function", "function": {
				"name": "git_status",
				"description": "Show which files have been modified, added, or deleted since last commit.",
				"parameters": {"type": "object", "properties": {}, "required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "git_diff",
				"description": "Show the diff of uncommitted changes. Optionally limit to one file.",
				"parameters": {"type": "object",
					"properties": {"path": {"type": "string", "description": "File to diff (relative to project). Leave empty for all changes."}},
					"required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "git_log",
				"description": "Show recent commit history with author, date, and message.",
				"parameters": {"type": "object",
					"properties": {
						"count": {"type": "integer", "description": "Number of commits to show (default 10, max 30)."},
						"path": {"type": "string", "description": "Optional: limit to commits that touched this file."}
					},
					"required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "git_show",
				"description": "Show the full diff and message for a specific commit.",
				"parameters": {"type": "object",
					"properties": {"commit": {"type": "string", "description": "Commit hash or HEAD~N reference."}},
					"required": ["commit"]}
			}
		},
	]
