class_name ToolPlugin
extends RefCounted

## Base class for all registered tool plugins.
## Override all methods to implement a concrete tool.

func plugin_name() -> String:
	return ""

func schema() -> Dictionary:
	return {
		"name": plugin_name(),
		"description": "",
		"parameters": {"type": "object", "properties": {}, "required": []}
	}

func allowed_modes() -> Array:
	return ["inspect", "plan", "propose", "apply", "autonomous"]

func risk_level() -> String:
	return "low"

func requires_approval() -> bool:
	return false

func validate(args: Dictionary, _ctx: ToolContext) -> Dictionary:
	return {"valid": true}

func execute(args: Dictionary, folder_path: String, bot_id: String, ctx: ToolContext) -> Dictionary:
	return {
		"result": "Error: plugin not implemented — " + plugin_name(),
		"chat_icon": "⚠", "chat_msg": plugin_name() + ": not implemented"
	}
