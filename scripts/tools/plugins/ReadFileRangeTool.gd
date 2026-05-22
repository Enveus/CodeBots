class_name ReadFileRangeTool
extends ToolPlugin

var _file_ops: FileOps

func _init(ops: FileOps) -> void:
	_file_ops = ops

func plugin_name() -> String:
	return "read_file_range"

func schema() -> Dictionary:
	return {
		"name": "read_file_range",
		"description": "Read specific lines from a file. Use after list_functions tells you line numbers. Max 120 lines per call.",
		"parameters": {
			"type": "object",
			"properties": {
				"path": {"type": "string", "description": "File path relative to project folder."},
				"start_line": {"type": "integer", "description": "First line to read (1-indexed)."},
				"end_line": {"type": "integer", "description": "Last line to read (inclusive). Omit or -1 to read to start+120."}
			},
			"required": ["path", "start_line"]
		}
	}

func validate(args: Dictionary, _ctx: ToolContext) -> Dictionary:
	var path: String = args.get("path", "") as String
	if path.is_empty():
		return {"valid": false, "reason": "path is required"}
	return {"valid": true}

func execute(args: Dictionary, folder_path: String, _bot_id: String, _ctx: ToolContext) -> Dictionary:
	return _file_ops.handle_read_file_range(args, folder_path)
