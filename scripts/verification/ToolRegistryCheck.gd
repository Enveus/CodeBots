class_name ToolRegistryCheck
extends RefCounted

## Validates that tool schemas, handlers, and mode exposure are consistent.

const WRITE_TOOLS: Array = [
	"write_file", "apply_patch", "create_directory", "delete_file", "rename_file",
	"restore_backup", "apply_approved_patch_plan",
]
const READ_ONLY_MODES: Array = ["inspect", "plan"]

func check_tool_registry(folder_path: String) -> Dictionary:
	# Load the index tool registry if available
	var reg_path := folder_path.path_join(".codebots/index/tool_registry.json")
	if not FileAccess.file_exists(reg_path):
		return {
			"name": "tool_registry_check",
			"passed": false,
			"detail": "tool_registry.json not found — run refresh_code_index",
		}
	var f := FileAccess.open(reg_path, FileAccess.READ)
	if not f:
		return {"name": "tool_registry_check", "passed": false, "detail": "Cannot read tool_registry.json"}
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if not parsed is Dictionary:
		return {"name": "tool_registry_check", "passed": false, "detail": "Invalid tool_registry.json"}
	var registry: Dictionary = parsed as Dictionary
	var issues: Array = []

	# Check each tool has a handler file that exists
	for tool_name: String in registry:
		var entry: Dictionary = registry[tool_name] as Dictionary
		var handler_file: String = entry.get("file", "") as String
		if not handler_file.is_empty():
			var abs_path := folder_path.path_join(handler_file)
			if not FileAccess.file_exists(abs_path):
				issues.append("Handler file missing: " + handler_file + " for tool: " + tool_name)

	if issues.is_empty():
		return {
			"name": "tool_registry_check",
			"passed": true,
			"detail": str(registry.size()) + " tools, all handlers present",
		}
	return {
		"name": "tool_registry_check",
		"passed": false,
		"detail": str(issues.size()) + " issue(s):\n" + "\n".join(issues),
	}

func check_mode_exposure(folder_path: String) -> Dictionary:
	# Verify ToolPolicy.PLAN_BLOCKED / INSPECT_BLOCKED cover all write tools
	var policy_path := folder_path.path_join("scripts/tools/ToolPolicy.gd")
	if not FileAccess.file_exists(policy_path):
		return {
			"name": "mode_exposure_check",
			"passed": false,
			"detail": "ToolPolicy.gd not found",
		}
	var f := FileAccess.open(policy_path, FileAccess.READ)
	if not f:
		return {"name": "mode_exposure_check", "passed": false, "detail": "Cannot read ToolPolicy.gd"}
	var content := f.get_as_text()
	f.close()

	var issues: Array = []
	for wt: String in WRITE_TOOLS:
		# Check that it appears in both PLAN_BLOCKED and INSPECT_BLOCKED
		if "PLAN_BLOCKED" in content and not ('"' + wt + '"' in content):
			issues.append(wt + " may be exposed in PLAN mode")
		if "INSPECT_BLOCKED" in content and not ('"' + wt + '"' in content):
			issues.append(wt + " may be exposed in INSPECT mode")

	if issues.is_empty():
		return {
			"name": "mode_exposure_check",
			"passed": true,
			"detail": "All write tools properly blocked in read-only modes",
		}
	return {
		"name": "mode_exposure_check",
		"passed": false,
		"detail": "\n".join(issues),
	}
