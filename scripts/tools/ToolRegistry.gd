class_name ToolRegistry
extends RefCounted

## Modular tool plugin registry. Register plugins here; BotToolExecutor checks
## this first before falling through to the legacy match dispatch.

var _plugins: Dictionary = {}  # String -> ToolPlugin

func register(plugin: ToolPlugin) -> void:
	_plugins[plugin.plugin_name()] = plugin

func has_tool(name: String) -> bool:
	return _plugins.has(name)

func get_plugin(name: String) -> ToolPlugin:
	if _plugins.has(name):
		return _plugins[name] as ToolPlugin
	return null

func get_all_schemas() -> Array:
	var schemas: Array = []
	for key: String in _plugins:
		var p: ToolPlugin = _plugins[key] as ToolPlugin
		schemas.append({"type": "function", "function": p.schema()})
	return schemas

func get_schemas_for_mode(mode: String) -> Array:
	var schemas: Array = []
	for key: String in _plugins:
		var p: ToolPlugin = _plugins[key] as ToolPlugin
		if mode in p.allowed_modes():
			schemas.append({"type": "function", "function": p.schema()})
	return schemas

func dispatch(name: String, args: Dictionary, folder_path: String, bot_id: String, ctx: ToolContext) -> Dictionary:
	if not _plugins.has(name):
		return {}
	var p: ToolPlugin = _plugins[name] as ToolPlugin
	var validation: Dictionary = p.validate(args, ctx)
	if not (validation.get("valid", true) as bool):
		var reason: String = validation.get("reason", "invalid args") as String
		return {
			"result": "Validation failed: " + reason,
			"chat_icon": "⚠", "chat_msg": name + ": invalid args"
		}
	return p.execute(args, folder_path, bot_id, ctx)

func list_tool_names() -> Array:
	return _plugins.keys()

func tool_count() -> int:
	return _plugins.size()
