class_name ProjectToolDefs
extends RefCounted

static func get_all() -> Array:
	return [
		# ── Project analysis ──────────────────────────────────────────────────
		{
			"type": "function", "function": {
				"name": "analyze_project",
				"description": "Structured project overview: file tree with sizes, large file warnings, GDScript inventory, autoloads, and TODOs. mode=summary (default) is cheap; mode=health adds code smells; mode=architecture adds class/dependency info.",
				"parameters": {"type": "object",
					"properties": {
						"mode": {"type": "string", "description": "summary | health | architecture. Default: summary."}
					},
					"required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "validate_tools",
				"description": "Check tool schema/handler consistency: missing handlers, missing schemas, duplicate names, write tools missing approval flag, tools unsafe in inspect mode.",
				"parameters": {"type": "object", "properties": {}, "required": []}
			}
		},
		# ── Project manifest ──────────────────────────────────────────────────
		{
			"type": "function", "function": {
				"name": "read_project_manifest",
				"description": "Read the auto-generated project manifest. mode=summary (default) returns compact stats: file count, autoloads, large files, class list — use this first. mode=classes returns class→file map only. mode=full returns raw JSON — only use when summary is insufficient.",
				"parameters": {"type": "object",
					"properties": {
						"mode": {"type": "string", "description": "summary (default) | classes | full"}
					},
					"required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "update_project_manifest",
				"description": "Regenerate the project manifest to reflect current file state.",
				"parameters": {"type": "object", "properties": {}, "required": []}
			}
		},
		# ── Replay tests ──────────────────────────────────────────────────────
		{
			"type": "function", "function": {
				"name": "run_replay_test",
				"description": "Run an offline policy/mode/session test. name='list' lists tests, 'create_defaults' writes defaults to disk, 'run_all' runs every test, or '<test_name>' runs one.",
				"parameters": {"type": "object",
					"properties": {"name": {"type": "string", "description": "Test name, 'list', 'create_defaults', or 'run_all'."}},
					"required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "record_session_as_replay",
				"description": "Convert a finished SessionLogger session into a replay-able regression fixture. The fixture asserts the same tool sequence still passes policy. Use list_recorded_sessions to find a session_id.",
				"parameters": {"type": "object",
					"properties": {
						"session_id": {"type": "string", "description": "Session directory name under .codebots/sessions/."},
						"name": {"type": "string", "description": "Fixture name (becomes .codebots/tests/<name>.json)."}
					},
					"required": ["session_id", "name"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "list_recorded_sessions",
				"description": "List all sessions captured by SessionLogger under .codebots/sessions/. Use the returned IDs with record_session_as_replay.",
				"parameters": {"type": "object", "properties": {}, "required": []}
			}
		},
	]
