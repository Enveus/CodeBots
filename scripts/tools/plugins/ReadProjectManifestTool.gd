class_name ReadProjectManifestTool
extends ToolPlugin

var _manifest: ProjectManifest

func _init(manifest: ProjectManifest) -> void:
	_manifest = manifest

func plugin_name() -> String:
	return "read_project_manifest"

func schema() -> Dictionary:
	return {
		"name": "read_project_manifest",
		"description": "Read the auto-generated project manifest. mode=summary (default) returns compact stats. mode=classes returns class→file map only. mode=full returns raw JSON.",
		"parameters": {
			"type": "object",
			"properties": {
				"mode": {"type": "string", "description": "summary (default) | classes | full"}
			},
			"required": []
		}
	}

func allowed_modes() -> Array:
	return ["inspect", "plan", "propose", "apply", "autonomous"]

func execute(args: Dictionary, folder_path: String, _bot_id: String, _ctx: ToolContext) -> Dictionary:
	return _manifest.handle_read_project_manifest(folder_path, args)
