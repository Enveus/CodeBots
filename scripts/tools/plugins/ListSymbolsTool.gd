class_name ListSymbolsTool
extends ToolPlugin

var _analyzer: ProjectAnalyzer

func _init(analyzer: ProjectAnalyzer) -> void:
	_analyzer = analyzer

func plugin_name() -> String:
	return "list_symbols"

func schema() -> Dictionary:
	return {
		"name": "list_symbols",
		"description": "Full symbol inventory for a GDScript file: class_name, extends, signals, enums, exports, vars, and all functions with line numbers and length. Richer than list_functions.",
		"parameters": {
			"type": "object",
			"properties": {
				"path": {"type": "string", "description": "GDScript file path relative to project folder."}
			},
			"required": ["path"]
		}
	}

func validate(args: Dictionary, _ctx: ToolContext) -> Dictionary:
	var path: String = args.get("path", "") as String
	if path.is_empty():
		return {"valid": false, "reason": "path is required"}
	return {"valid": true}

func execute(args: Dictionary, folder_path: String, _bot_id: String, _ctx: ToolContext) -> Dictionary:
	return _analyzer.handle_list_symbols(args, folder_path)
