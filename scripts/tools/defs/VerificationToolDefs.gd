class_name VerificationToolDefs
extends RefCounted

static func get_all() -> Array:
	return [
		{
			"type": "function", "function": {
				"name": "run_validation",
				"description": "Run all verification checks: tool registry, mode exposure, duplicate class names, index freshness. Returns pass/fail per check with details. Required before completing any APPLY workflow.",
				"parameters": {"type": "object", "properties": {}, "required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "validate_tool_registry",
				"description": "Check that all tools in the code index have handler files that exist.",
				"parameters": {"type": "object", "properties": {}, "required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "validate_mode_exposure",
				"description": "Check that all write tools are blocked in PLAN and INSPECT modes. Returns PASS or FAIL with any issues found.",
				"parameters": {"type": "object", "properties": {}, "required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "validate_no_duplicate_class_names",
				"description": "Scan all .gd files for duplicate class_name declarations. Duplicate class names cause Godot parse errors.",
				"parameters": {"type": "object", "properties": {}, "required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "validate_project_index",
				"description": "Check that the code index exists and is reasonably fresh. Returns FAIL if index is stale or missing.",
				"parameters": {"type": "object", "properties": {}, "required": []}
			}
		},
	]
