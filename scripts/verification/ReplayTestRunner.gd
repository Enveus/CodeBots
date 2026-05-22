class_name ReplayTestRunner
extends RefCounted

## Thin wrapper around ReplayTests that integrates with VerificationRunner.
## Used by the verify workflow phase to run policy replay tests.

var _replay_tests := ReplayTests.new()

func run_all(folder_path: String) -> Dictionary:
	# Run all available tests and aggregate results
	var list_result := _replay_tests.handle_run_replay_test({"name": "list"}, folder_path)
	var list_text: String = list_result.get("result", "") as String
	if list_text.contains("no tests"):
		# Create defaults then run them
		_replay_tests.handle_run_replay_test({"name": "create_defaults"}, folder_path)
		list_result = _replay_tests.handle_run_replay_test({"name": "list"}, folder_path)
		list_text = list_result.get("result", "") as String

	var test_names: Array = []
	for line: String in list_text.split("\n"):
		var stripped := line.strip_edges()
		if not stripped.is_empty() and not stripped.begins_with("#") and not stripped.begins_with("Available"):
			test_names.append(stripped.replace("- ", "").strip_edges())

	var results: Array = []
	var pass_count := 0
	var fail_count := 0
	for tname: String in test_names:
		if tname.is_empty():
			continue
		var r := _replay_tests.handle_run_replay_test({"name": tname}, folder_path)
		var text: String = r.get("result", "") as String
		var passed := not text.to_lower().contains("fail") and not text.to_lower().contains("error")
		results.append((("✅ " if passed else "❌ ") + tname))
		if passed:
			pass_count += 1
		else:
			fail_count += 1

	if results.is_empty():
		return {
			"name": "replay_tests",
			"passed": true,
			"detail": "No tests configured",
		}
	return {
		"name": "replay_tests",
		"passed": fail_count == 0,
		"detail": str(pass_count) + "/" + str(pass_count + fail_count) + " passed\n" + "\n".join(results),
	}

func run_named(test_name: String, folder_path: String) -> Dictionary:
	return _replay_tests.handle_run_replay_test({"name": test_name}, folder_path)
