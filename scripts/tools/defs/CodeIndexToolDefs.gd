class_name CodeIndexToolDefs
extends RefCounted

static func get_all() -> Array:
	return [
		{
			"type": "function", "function": {
				"name": "query_code_index",
				"description": "Search the project code index for symbols, files, or tools. Tokenized fuzzy match by default (AND across space/dot/slash-separated tokens). Falls back to literal substring if fuzzy returns empty. Auto-rebuilds the index if it's empty.",
				"parameters": {"type": "object",
					"properties": {
						"query": {"type": "string", "description": "Search term."},
						"type": {"type": "string", "description": "symbol | file | tool | all (default: all)."},
						"mode": {"type": "string", "description": "fuzzy (default — tokenized AND-match) | literal (raw substring, no splitting) | regex (full regex)."}
					},
					"required": ["query"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "get_file_summary",
				"description": "Get cached role, risk, class, and function summary for a file from the code index. Faster than reading the file.",
				"parameters": {"type": "object",
					"properties": {
						"path": {"type": "string", "description": "File path relative to project folder."}
					},
					"required": ["path"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "find_symbol",
				"description": "Find where a function, class, or variable is defined in the project. Returns file path(s).",
				"parameters": {"type": "object",
					"properties": {
						"name": {"type": "string", "description": "Symbol name to find (function, class, variable)."}
					},
					"required": ["name"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "find_callers",
				"description": "Find all files that call or reference a given symbol.",
				"parameters": {"type": "object",
					"properties": {
						"symbol": {"type": "string", "description": "Symbol name to find callers of."}
					},
					"required": ["symbol"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "find_tool_owner",
				"description": "Find which file and function handles a given tool name in the dispatch system.",
				"parameters": {"type": "object",
					"properties": {
						"tool_name": {"type": "string", "description": "Tool name to look up."}
					},
					"required": ["tool_name"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "refresh_code_index",
				"description": "Scan all project GDScript files and rebuild the code index. Run after file changes.",
				"parameters": {"type": "object", "properties": {}, "required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "find_implementations",
				"description": "Find all GDScript files whose class_name or extends-base matches a pattern. Use plain substring (e.g. 'ToolPlugin') or wrap with slashes for regex (e.g. '/.*Workflow$/'). Returns rel-path, class_name, and extends-base for each hit.",
				"parameters": {"type": "object",
					"properties": {
						"class_pattern": {"type": "string", "description": "Substring or /regex/ to match against class_name and extends."},
						"match_field": {"type": "string", "description": "Where to search: 'class' | 'extends' | 'both' (default 'both')."}
					},
					"required": ["class_pattern"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "get_call_graph",
				"description": "Bidirectional caller/callee graph for a function or method, walked to a configurable depth (default 2, max 4). direction='callers'|'callees'|'both'. Use for planning refactors without blind file reads.",
				"parameters": {"type": "object",
					"properties": {
						"symbol": {"type": "string", "description": "Function or method name to graph."},
						"depth": {"type": "integer", "description": "How many levels to walk (1-4, default 2)."},
						"direction": {"type": "string", "description": "callers | callees | both (default both)."}
					},
					"required": ["symbol"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "summarize_architecture",
				"description": "Compact JSON snapshot: autoloads, class-inheritance graph grouped by base, top-N largest files, and tool-registry stats. Replaces read_project_manifest + analyze_project + list_directory in one call.",
				"parameters": {"type": "object",
					"properties": {
						"top_n_files": {"type": "integer", "description": "How many of the largest files to include (default 15, max 50)."}
					},
					"required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "query_batch",
				"description": "Combined index lookup in one call: returns matching symbols with callers, AND matching files with their function lists. Replaces chaining query_code_index + find_symbol + find_callers. Use this first before individual index tools.",
				"parameters": {"type": "object",
					"properties": {
						"query": {"type": "string", "description": "Search term (case-insensitive). Matched against symbol names, class names, file paths, and file roles."},
						"include_callers": {"type": "boolean", "description": "Include caller file list for each matched symbol (default: true)."}
					},
					"required": ["query"]}
			}
		},
	]
