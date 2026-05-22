class_name ReadFileTool
extends ToolPlugin

var _file_ops: FileOps

func _init(ops: FileOps) -> void:
	_file_ops = ops

func plugin_name() -> String:
	return "read_file"

func schema() -> Dictionary:
	return {
		"name": "read_file",
		"description": "Read full contents of a file. Only allowed for files ≤150 lines after get_file_info confirms size. Prefer read_file_range for larger files.",
		"parameters": {
			"type": "object",
			"properties": {
				"path": {"type": "string", "description": "File path relative to the project folder."}
			},
			"required": ["path"]
		}
	}

func allowed_modes() -> Array:
	return ["inspect", "plan", "propose", "apply", "autonomous"]

func validate(args: Dictionary, _ctx: ToolContext) -> Dictionary:
	var path: String = args.get("path", "") as String
	if path.is_empty():
		return {"valid": false, "reason": "path is required"}
	return {"valid": true}

func execute(args: Dictionary, folder_path: String, _bot_id: String, _ctx: ToolContext) -> Dictionary:
	return _file_ops.handle_read_file(args, folder_path)
