class_name ReplayTests
extends RefCounted
# Offline policy and mode detection tests stored in .codebots/tests/*.json
# handle_run_replay_test supports: "list", "create_defaults", or a test name.

const DEFAULT_TESTS: Array = [
	{
		"name": "inspect_mode_blocks_write",
		"description": "INSPECT mode should block write_file",
		"type": "policy",
		"input": {"mode": "inspect", "tool": "write_file", "args": {}},
		"expect": {"allowed": false},
	},
	{
		"name": "preflight_required_before_read",
		"description": "read_file without prior get_file_info should be blocked",
		"type": "policy",
		"input": {"mode": "apply", "tool": "read_file", "args": {"path": "scripts/Main.gd"}, "ctx_has_preflight": false},
		"expect": {"allowed": false},
	},
	{
		"name": "classify_inspect_from_prompt",
		"description": "'don't modify anything' should classify as inspect",
		"type": "mode",
		"input": {"prompt": "Review this code, don't modify anything", "default": "apply"},
		"expect": {"mode": "inspect"},
	},
	{
		"name": "classify_propose_from_prompt",
		"description": "'propose changes' should classify as propose",
		"type": "mode",
		"input": {"prompt": "Propose changes to fix the bug in Room.gd", "default": "apply"},
		"expect": {"mode": "propose"},
	},
]

func _get_tests_dir(folder_path: String) -> String:
	return folder_path.path_join(".codebots").path_join("tests")

func handle_run_replay_test(args: Dictionary, folder_path: String) -> Dictionary:
	var name: String = args.get("name", "list")
	if name == "list":
		return _handle_list(folder_path)
	if name == "create_defaults":
		return _handle_create_defaults(folder_path)
	if name == "run_all":
		return _handle_run_all(folder_path)
	var test := _load_test(folder_path, name)
	if test.is_empty():
		for t: Dictionary in DEFAULT_TESTS:
			if t.get("name", "") == name:
				test = t
				break
	if test.is_empty():
		return {"result": "Error: test '" + name + "' not found. Use name='list' to see available tests.",
			"chat_icon": "🧪", "chat_msg": "replay_test: not found"}
	return _run_test(test)

func _handle_list(folder_path: String) -> Dictionary:
	var lines: PackedStringArray = ["Available replay tests:"]
	lines.append("Built-in defaults:")
	for t: Dictionary in DEFAULT_TESTS:
		lines.append("  - " + t.get("name", "?") + " — " + t.get("description", ""))
	var tests_dir := _get_tests_dir(folder_path)
	if DirAccess.dir_exists_absolute(tests_dir):
		var da := DirAccess.open(tests_dir)
		if da:
			da.list_dir_begin()
			var fname := da.get_next()
			while not fname.is_empty():
				if fname.ends_with(".json") and not da.current_is_dir():
					lines.append("  - " + fname.trim_suffix(".json") + " (custom)")
				fname = da.get_next()
	lines.append("")
	lines.append("Run a test: run_replay_test name='<test_name>'")
	lines.append("Create defaults on disk: run_replay_test name='create_defaults'")
	return {"result": "\n".join(lines), "chat_icon": "🧪",
		"chat_msg": "run_replay_test: list (" + str(DEFAULT_TESTS.size()) + " defaults)"}

func _handle_run_all(folder_path: String) -> Dictionary:
	var lines: PackedStringArray = ["Running all replay tests:"]
	var pass_count := 0
	var fail_count := 0
	for t: Dictionary in DEFAULT_TESTS:
		var r := _run_test(t)
		var msg: String = r.get("chat_msg", "") as String
		lines.append("  " + msg)
		if msg.contains("PASS"):
			pass_count += 1
		else:
			fail_count += 1
	var tests_dir := _get_tests_dir(folder_path)
	if DirAccess.dir_exists_absolute(tests_dir):
		var da := DirAccess.open(tests_dir)
		if da:
			da.list_dir_begin()
			var fname := da.get_next()
			while not fname.is_empty():
				if fname.ends_with(".json") and not da.current_is_dir():
					var test_name := fname.trim_suffix(".json")
					var test := _load_test(folder_path, test_name)
					if not test.is_empty():
						var r := _run_test(test)
						var msg: String = r.get("chat_msg", "") as String
						lines.append("  " + msg)
						if msg.contains("PASS"):
							pass_count += 1
						else:
							fail_count += 1
				fname = da.get_next()
	lines.append("")
	lines.append("Total: " + str(pass_count) + " pass, " + str(fail_count) + " fail")
	return {"result": "\n".join(lines), "chat_icon": "🧪",
		"chat_msg": "replay_test: run_all → " + str(pass_count) + "/" + str(pass_count + fail_count) + " pass"}

func handle_record_session_as_replay(args: Dictionary, folder_path: String) -> Dictionary:
	var session_id: String = args.get("session_id", "") as String
	var fixture_name: String = args.get("name", "") as String
	if session_id.is_empty() or fixture_name.is_empty():
		return {"result": "Error: session_id and name are required.",
			"chat_icon": "🧪", "chat_msg": "record_session_as_replay: (invalid)"}
	var result := SessionReplayConverter.convert(folder_path, session_id, fixture_name)
	if not result.get("ok", false):
		return {"result": "Error: " + (result.get("error", "?") as String),
			"chat_icon": "🧪", "chat_msg": "record_session_as_replay: failed"}
	return {
		"result": "Recorded session as replay fixture:\n" +
			"  name: " + fixture_name + "\n" +
			"  path: " + (result.get("path", "") as String) + "\n" +
			"  tools captured: " + str(result.get("tools_recorded", 0) as int) + "\n" +
			"  sequence length: " + str(result.get("sequence_length", 0) as int) + "\n" +
			"Run it with: run_replay_test name='" + fixture_name + "'",
		"chat_icon": "🧪",
		"chat_msg": "record_session_as_replay: " + fixture_name + " (" + str(result.get("sequence_length", 0)) + " calls)",
	}

func handle_list_recorded_sessions(_args: Dictionary, folder_path: String) -> Dictionary:
	var sessions := SessionReplayConverter.list_sessions(folder_path)
	if sessions.is_empty():
		return {"result": "No recorded sessions yet (SessionLogger writes to .codebots/sessions/).",
			"chat_icon": "🧪", "chat_msg": "list_recorded_sessions: (none)"}
	var lines: PackedStringArray = ["Recorded sessions (" + str(sessions.size()) + "):"]
	for s_v: Variant in sessions.slice(-30):
		lines.append("  " + (s_v as String))
	if sessions.size() > 30:
		lines.append("  … +" + str(sessions.size() - 30) + " older")
	return {"result": "\n".join(lines), "chat_icon": "🧪",
		"chat_msg": "list_recorded_sessions: " + str(sessions.size())}

func _handle_create_defaults(folder_path: String) -> Dictionary:
	var tests_dir := _get_tests_dir(folder_path)
	DirAccess.make_dir_recursive_absolute(tests_dir)
	var count := 0
	for t: Dictionary in DEFAULT_TESTS:
		var path := tests_dir.path_join(t.get("name", "test") + ".json")
		var f := FileAccess.open(path, FileAccess.WRITE)
		if f:
			f.store_string(JSON.stringify(t, "  "))
			f.close()
			count += 1
	return {"result": "Created " + str(count) + " default tests in " + tests_dir,
		"chat_icon": "🧪", "chat_msg": "run_replay_test: created " + str(count) + " defaults"}

func _load_test(folder_path: String, name: String) -> Dictionary:
	var path := _get_tests_dir(folder_path).path_join(name + ".json")
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if not f:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed if parsed is Dictionary else {}

func _run_test(test: Dictionary) -> Dictionary:
	var test_type: String = test.get("type", "policy")
	var input: Dictionary = test.get("input", {})
	var expect: Dictionary = test.get("expect", {})
	var name: String = test.get("name", "?")
	var passed := false
	var actual: Dictionary = {}

	match test_type:
		"policy":
			var ctx := ToolContext.new()
			ctx.effective_mode = input.get("mode", "apply")
			# ctx_has_preflight=false means no preflight was done (default ToolContext state)
			var policy := ToolPolicy.new()
			var check_result := policy.check(input.get("tool", ""), input.get("args", {}), ctx)
			actual = {"allowed": check_result.get("allowed", true)}
			passed = actual.get("allowed", true) == expect.get("allowed", true)
		"mode":
			var mode := ToolPolicy.classify_request_mode(
				input.get("prompt", ""), input.get("default", "apply"))
			actual = {"mode": mode}
			passed = mode == expect.get("mode", "")
		"session":
			# Session replay: re-run the recorded tool sequence through the policy
			# layer and assert no divergence + expected_tools coverage.
			var replay_result := SessionReplayConverter.replay(test)
			passed = replay_result.get("passed", false) as bool
			actual = {
				"divergences": replay_result.get("divergences", []),
				"missing_expected": replay_result.get("missing_expected", []),
				"hits": (replay_result.get("hits", []) as Array).size(),
				"blocked_now": (replay_result.get("blocked_now", []) as Array).size(),
			}
		_:
			return {"result": "Error: unknown test type: " + test_type,
				"chat_icon": "🧪", "chat_msg": "replay_test: unknown type"}

	var status := "PASS" if passed else "FAIL"
	var icon := "✅" if passed else "❌"
	var msg := icon + " " + status + ": " + name
	if not passed:
		msg += "\n  Expected: " + JSON.stringify(expect) + "\n  Actual:   " + JSON.stringify(actual)
	return {"result": msg, "chat_icon": "🧪",
		"chat_msg": "replay_test: " + name + " → " + status}
