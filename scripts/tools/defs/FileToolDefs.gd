class_name FileToolDefs
extends RefCounted

static func get_all() -> Array:
	return [
		# ── File intelligence ─────────────────────────────────────────────────
		{
			"type": "function", "function": {
				"name": "get_file_info",
				"description": "Get metadata for a file (size, line count, read recommendation) without reading content. REQUIRED before read_file or read_file_range on any unfamiliar file.",
				"parameters": {"type": "object",
					"properties": {"path": {"type": "string", "description": "File or directory path relative to project folder."}},
					"required": ["path"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "list_functions",
				"description": "List function signatures, signals, and class declarations in a GDScript file with line numbers. Use before read_file_range to find which lines to read.",
				"parameters": {"type": "object",
					"properties": {"path": {"type": "string", "description": "GDScript file path relative to project folder."}},
					"required": ["path"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "list_symbols",
				"description": "Full symbol inventory for a GDScript file: class_name, extends, signals, enums, exports, vars, and all functions with line numbers and length. Richer than list_functions. Use for large files before deciding which ranges to read.",
				"parameters": {"type": "object",
					"properties": {"path": {"type": "string", "description": "GDScript file path relative to project folder."}},
					"required": ["path"]}
			}
		},
		# ── File reading ──────────────────────────────────────────────────────
		{
			"type": "function", "function": {
				"name": "list_directory",
				"description": "List files and folders at a path within the project folder.",
				"parameters": {"type": "object",
					"properties": {"path": {"type": "string", "description": "Directory path relative to project folder. Leave empty for root."}},
					"required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "search_files",
				"description": "Search for text across files. Returns file:line:content matches. Use before read_file to locate code.",
				"parameters": {"type": "object",
					"properties": {
						"query": {"type": "string", "description": "Text to search for (case-insensitive)."},
						"path": {"type": "string", "description": "Subdirectory or file to search. Leave empty for all files."},
						"extensions": {"type": "array", "items": {"type": "string"}, "description": "Extensions to include e.g. [\".gd\", \".md\"]. Empty = all files."}
					},
					"required": ["query"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "read_file",
				"description": "Read full contents of a file. Only allowed for files ≤150 lines after get_file_info confirms size. Prefer read_file_range for larger files.",
				"parameters": {"type": "object",
					"properties": {"path": {"type": "string", "description": "File path relative to the project folder."}},
					"required": ["path"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "read_file_range",
				"description": "Read specific lines from a file. Use after list_functions tells you line numbers. Max 120 lines per call.",
				"parameters": {"type": "object",
					"properties": {
						"path": {"type": "string", "description": "File path relative to project folder."},
						"start_line": {"type": "integer", "description": "First line to read (1-indexed)."},
						"end_line": {"type": "integer", "description": "Last line to read (inclusive). Omit or -1 to read to start+120."}
					},
					"required": ["path", "start_line"]}
			}
		},
		# ── File writing ──────────────────────────────────────────────────────
		{
			"type": "function", "function": {
				"name": "propose_patch",
				"description": "Preview a patch as a diff WITHOUT applying it. Safe in all modes. Use in PROPOSE mode or before apply_patch to review changes.",
				"parameters": {"type": "object",
					"properties": {
						"path": {"type": "string", "description": "File path relative to project folder."},
						"find_text": {"type": "string", "description": "Exact text to find. Must appear exactly once."},
						"replace_text": {"type": "string", "description": "Text to replace it with."}
					},
					"required": ["path", "find_text", "replace_text"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "apply_patch",
				"description": "Edit a file by replacing exact blocks of text. To make several changes to ONE file, pass them all in the `edits` array in a SINGLE call — never call apply_patch once per change. Each block's find_text must match exactly once (include enough surrounding context to be unique). The change is shown to the user for approval before it lands.",
				"parameters": {"type": "object",
					"properties": {
						"path": {"type": "string", "description": "File path relative to project folder."},
						"edits": {"type": "array", "description": "One or more edits applied to this file in order. Preferred form — batch every change to the file here.", "items": {"type": "object", "properties": {"find_text": {"type": "string", "description": "Exact text to find. Must appear exactly once."}, "replace_text": {"type": "string", "description": "Text to replace it with."}}, "required": ["find_text", "replace_text"]}},
						"find_text": {"type": "string", "description": "Single-edit shorthand (use `edits` when making more than one change). Exact text to find; must appear exactly once."},
						"replace_text": {"type": "string", "description": "Single-edit shorthand. Text to replace find_text with."}
					},
					"required": ["path"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "write_file",
				"description": "Write or overwrite a file completely. Requires user approval. Prefer apply_patch for editing existing files.",
				"parameters": {"type": "object",
					"properties": {
						"path": {"type": "string", "description": "File path relative to project folder."},
						"content": {"type": "string", "description": "Complete content to write."}
					},
					"required": ["path", "content"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "create_directory",
				"description": "Create a directory (and any missing parents) within the project folder. Requires user approval.",
				"parameters": {"type": "object",
					"properties": {"path": {"type": "string", "description": "Directory path relative to project folder."}},
					"required": ["path"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "delete_file",
				"description": "Delete a file. .gd files are auto-backed up first. Requires user approval.",
				"parameters": {"type": "object",
					"properties": {"path": {"type": "string", "description": "File path relative to project folder."}},
					"required": ["path"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "rename_file",
				"description": "Rename or move a file within the project folder. Requires user approval.",
				"parameters": {"type": "object",
					"properties": {
						"old_path": {"type": "string", "description": "Current file path relative to project folder."},
						"new_path": {"type": "string", "description": "New file path relative to project folder."}
					},
					"required": ["old_path", "new_path"]}
			}
		},
		# ── Backups ───────────────────────────────────────────────────────────
		{
			"type": "function", "function": {
				"name": "list_backups",
				"description": "List available backup files in .codebots/backups/.",
				"parameters": {"type": "object",
					"properties": {"path": {"type": "string", "description": "Optional: filter by original filename."}},
					"required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "restore_backup",
				"description": "Restore a file from a backup. Requires user approval. Auto-backs up the current version first.",
				"parameters": {"type": "object",
					"properties": {
						"path": {"type": "string", "description": "File path to restore (relative to project folder)."},
						"backup_filename": {"type": "string", "description": "Backup filename from list_backups."}
					},
					"required": ["path", "backup_filename"]}
			}
		},
	]
