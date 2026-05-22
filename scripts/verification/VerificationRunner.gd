class_name VerificationRunner
extends RefCounted

## Runs all verification checks before and after APPLY workflow changes.
## Failed checks block task completion.

var _static_check := GDScriptStaticCheck.new()
var _registry_check := ToolRegistryCheck.new()
var _replay_runner := ReplayTestRunner.new()

func handle_run_validation(folder_path: String, _mode: String) -> Dictionary:
	var results: Array = []
	var pass_count := 0
	var fail_count := 0

	var r1 := _registry_check.check_tool_registry(folder_path)
	_tally(results, r1)
	if r1.get("passed", false) as bool: pass_count += 1
	else: fail_count += 1

	var r2 := _registry_check.check_mode_exposure(folder_path)
	_tally(results, r2)
	if r2.get("passed", false) as bool: pass_count += 1
	else: fail_count += 1

	var r3 := _static_check.check_duplicate_class_names(folder_path)
	_tally(results, r3)
	if r3.get("passed", false) as bool: pass_count += 1
	else: fail_count += 1

	# Note: code-index freshness is intentionally NOT checked here — the index
	# is a derived cache, and it goes stale the instant the bot edits a file.
	# A stale cache is not a code defect. Use validate_project_index to check it.

	var overall: String = "PASS" if fail_count == 0 else "FAIL"
	var summary := "Validation: " + overall + " — " + str(pass_count) + " passed, " + str(fail_count) + " failed"

	MessageBus.emit_signal("validation_complete", fail_count == 0, summary)

	return {
		"result": summary + "\n\n" + "\n".join(results),
		"validation_passed": fail_count == 0,
		"pass_count": pass_count,
		"fail_count": fail_count,
		"chat_icon": "✅" if fail_count == 0 else "❌",
		"chat_msg": "run_validation: " + overall,
	}

func _tally(results: Array, check_result: Dictionary) -> void:
	var passed: bool = check_result.get("passed", false) as bool
	var cname: String = check_result.get("name", "check") as String
	var detail: String = check_result.get("detail", "") as String
	var prefix := "✅ " if passed else "❌ "
	results.append(prefix + cname + (": " + detail if not detail.is_empty() else ""))

func handle_validate_tool_registry(folder_path: String) -> Dictionary:
	var r := _registry_check.check_tool_registry(folder_path)
	var passed: bool = r.get("passed", false) as bool
	var detail: String = r.get("detail", "") as String
	return {
		"result": ("PASS" if passed else "FAIL") + ": " + detail,
		"chat_icon": "✅" if passed else "❌",
		"chat_msg": "validate_tool_registry: " + ("PASS" if passed else "FAIL"),
	}

func handle_validate_mode_exposure(folder_path: String) -> Dictionary:
	var r := _registry_check.check_mode_exposure(folder_path)
	var passed: bool = r.get("passed", false) as bool
	var detail: String = r.get("detail", "") as String
	return {
		"result": ("PASS" if passed else "FAIL") + ": " + detail,
		"chat_icon": "✅" if passed else "❌",
		"chat_msg": "validate_mode_exposure: " + ("PASS" if passed else "FAIL"),
	}

func handle_validate_no_duplicate_class_names(folder_path: String) -> Dictionary:
	var r := _static_check.check_duplicate_class_names(folder_path)
	var passed: bool = r.get("passed", false) as bool
	var detail: String = r.get("detail", "") as String
	return {
		"result": ("PASS" if passed else "FAIL") + ": " + detail,
		"chat_icon": "✅" if passed else "❌",
		"chat_msg": "validate_no_duplicate_class_names: " + ("PASS" if passed else "FAIL"),
	}

func handle_validate_project_index(folder_path: String) -> Dictionary:
	var r := _static_check.check_index_exists(folder_path)
	var passed: bool = r.get("passed", false) as bool
	var detail: String = r.get("detail", "") as String
	return {
		"result": ("PASS" if passed else "FAIL") + ": " + detail,
		"chat_icon": "✅" if passed else "❌",
		"chat_msg": "validate_project_index: " + ("PASS" if passed else "FAIL"),
	}
