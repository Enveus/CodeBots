class_name GitStatusTool
extends ToolPlugin

var _git_ops: GitOps

func _init(ops: GitOps) -> void:
	_git_ops = ops

func plugin_name() -> String:
	return "git_status"

func schema() -> Dictionary:
	return {
		"name": "git_status",
		"description": "Show current git status of the project folder.",
		"parameters": {"type": "object", "properties": {}, "required": []}
	}

func allowed_modes() -> Array:
	return ["inspect", "plan", "propose", "apply", "autonomous"]

func execute(_args: Dictionary, folder_path: String, _bot_id: String, _ctx: ToolContext) -> Dictionary:
	return _git_ops.handle_git_status(folder_path)
