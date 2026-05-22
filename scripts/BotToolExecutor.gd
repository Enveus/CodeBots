class_name BotToolExecutor
extends RefCounted

var _file_ops := FileOps.new()
var _git_ops := GitOps.new()
var _memory_ops := MemoryOps.new()
var _goal_ops := GoalOps.new()
var _task_ops := TaskQueueOps.new()
var _analyzer := ProjectAnalyzer.new()
var _debug_ops := DebugLogOps.new()
var _policy := ToolPolicy.new()
var _manifest := ProjectManifest.new()
var _replay_tests := ReplayTests.new()
# Feature upgrade systems
var _code_index := CodeIndex.new()
var _verification := VerificationRunner.new()
var _proj_memory := ProjectMemoryStore.new()
var _delegation := DelegationProtocol.new()
var _role_manager := BotRoleManager.new()
# Plugin registry — new tools register here; checked before legacy dispatch
var _registry := ToolRegistry.new()
# Write-gate: single funnel for all disk mutations (path safety + risk tag + preview stash)
var _write_gate := WriteGate.new(_file_ops, _policy)
# Dispatch router: maps tool name → handler Callable
var _router := DispatchRouter.new()

func _init() -> void:
	# Plugin-registered tools (have both schema + handler)
	_registry.register(ReadFileTool.new(_file_ops))
	_registry.register(ReadFileRangeTool.new(_file_ops))
	_registry.register(ListSymbolsTool.new(_analyzer))
	_registry.register(GitStatusTool.new(_git_ops))
	_registry.register(ReadProjectManifestTool.new(_manifest))
	# New introspection tools (P1)
	_registry.register(FindImplementationsTool.new(_code_index))
	_registry.register(GetCallGraphTool.new(_code_index))
	_registry.register(SummarizeArchitectureTool.new(_code_index, _registry))
	# Legacy dispatch handlers now live in the router
	_register_legacy_handlers()

func _register_legacy_handlers() -> void:
	# Every handler is normalised to (args, folder_path, bot_id, ctx) → Dictionary
	# via a one-line lambda that drops the parameters the underlying op doesn't need.

	# ── File intelligence (reads) ─────────────────────────────────────────────
	_router.register("get_file_info",   func(a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _file_ops.handle_get_file_info(a, fp))
	_router.register("list_functions",  func(a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _analyzer.handle_list_functions(a, fp))
	_router.register("analyze_project", func(a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _analyzer.handle_analyze_project(a, fp))
	_router.register("validate_tools",  func(_a: Dictionary, fp: String, _b: String, c: ToolContext) -> Dictionary: return _analyzer.handle_validate_tools(fp, c.effective_mode, _registry, c.workflow_allowed_tools, _router))
	_router.register("list_directory",  func(a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _file_ops.handle_list_directory(a, fp))
	_router.register("search_files",    func(a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _file_ops.handle_search_files(a, fp))

	# ── Writes (all go through WriteGate) ─────────────────────────────────────
	_router.register("propose_patch",     func(a: Dictionary, fp: String, b: String, c: ToolContext) -> Dictionary: return _write_gate.handle_propose_patch(a, fp, b, c))
	_router.register("write_file",        func(a: Dictionary, fp: String, b: String, c: ToolContext) -> Dictionary: return _write_gate.handle_write_file(a, fp, b, c))
	_router.register("apply_patch",       func(a: Dictionary, fp: String, b: String, c: ToolContext) -> Dictionary: return _write_gate.handle_apply_patch(a, fp, b, c))
	_router.register("create_directory",  func(a: Dictionary, fp: String, b: String, c: ToolContext) -> Dictionary: return _write_gate.handle_create_directory(a, fp, b, c))
	_router.register("delete_file",       func(a: Dictionary, fp: String, b: String, c: ToolContext) -> Dictionary: return _write_gate.handle_delete_file(a, fp, b, c))
	_router.register("rename_file",       func(a: Dictionary, fp: String, b: String, c: ToolContext) -> Dictionary: return _write_gate.handle_rename_file(a, fp, b, c))
	_router.register("restore_backup",    func(a: Dictionary, fp: String, b: String, c: ToolContext) -> Dictionary: return _write_gate.handle_restore_backup(a, fp, b, c))
	_router.register("list_backups",      func(a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _file_ops.handle_list_backups(a, fp))

	# ── Bot memory ────────────────────────────────────────────────────────────
	_router.register("write_bot_note",  func(a: Dictionary, fp: String, b: String, _c: ToolContext) -> Dictionary: return _memory_ops.handle_write_bot_note(a, fp, b))
	_router.register("read_bot_note",   func(_a: Dictionary, fp: String, b: String, _c: ToolContext) -> Dictionary: return _memory_ops.handle_read_bot_note(fp, b))
	_router.register("read_goals",      func(_a: Dictionary, fp: String, b: String, _c: ToolContext) -> Dictionary: return _memory_ops.handle_read_goals(fp, b))
	_router.register("update_goals",    func(a: Dictionary, fp: String, b: String, _c: ToolContext) -> Dictionary: return _memory_ops.handle_update_goals(a, fp, b))
	_router.register("update_persona",  func(a: Dictionary, fp: String, b: String, _c: ToolContext) -> Dictionary: return _memory_ops.handle_update_persona(a, fp, b))
	_router.register("log_failure",     func(a: Dictionary, fp: String, b: String, _c: ToolContext) -> Dictionary: return _memory_ops.handle_log_failure(a, fp, b))
	_router.register("read_failures",   func(_a: Dictionary, fp: String, b: String, _c: ToolContext) -> Dictionary: return _memory_ops.handle_read_failures(fp, b))

	# ── Owned goals (Phase C) ─────────────────────────────────────────────────
	_router.register("read_goal",          func(_a: Dictionary, fp: String, b: String, _c: ToolContext) -> Dictionary: return _goal_ops.handle_read_goal(fp, b))
	_router.register("set_goal_plan",      func(a: Dictionary, fp: String, b: String, _c: ToolContext) -> Dictionary: return _goal_ops.handle_set_goal_plan(a, fp, b))
	_router.register("complete_goal_step", func(a: Dictionary, fp: String, b: String, _c: ToolContext) -> Dictionary: return _goal_ops.handle_complete_goal_step(a, fp, b))

	# ── Task queue (legacy markdown) ──────────────────────────────────────────
	_router.register("read_task_queue",   func(_a: Dictionary, fp: String, b: String, _c: ToolContext) -> Dictionary: return _task_ops.handle_read_task_queue(fp, b))
	_router.register("update_task_queue", func(a: Dictionary, fp: String, b: String, _c: ToolContext) -> Dictionary: return _task_ops.handle_update_task_queue(a, fp, b))

	# ── Git ───────────────────────────────────────────────────────────────────
	_router.register("git_diff",  func(a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _git_ops.handle_git_diff(a, fp))
	_router.register("git_log",   func(a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _git_ops.handle_git_log(a, fp))
	_router.register("git_show",  func(a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _git_ops.handle_git_show(a, fp))

	# ── Debug/observation ─────────────────────────────────────────────────────
	_router.register("get_game_log",  func(_a: Dictionary, _fp: String, _b: String, _c: ToolContext) -> Dictionary: return _debug_ops.handle_get_game_log())
	_router.register("get_ai_log",    func(a: Dictionary, _fp: String, b: String, _c: ToolContext) -> Dictionary: return _debug_ops.handle_get_ai_log(a, b))
	_router.register("get_bot_stats", func(_a: Dictionary, _fp: String, b: String, _c: ToolContext) -> Dictionary: return _debug_ops.handle_get_bot_stats(b))

	# ── Coordination ──────────────────────────────────────────────────────────
	_router.register("send_to_bot",    func(a: Dictionary, _fp: String, b: String, _c: ToolContext) -> Dictionary: return _handle_send_to_bot(a, b))
	_router.register("set_bot_config", func(a: Dictionary, _fp: String, b: String, c: ToolContext) -> Dictionary: return _handle_set_bot_config(a, b, c))

	# ── Project memory (legacy markdown) ──────────────────────────────────────
	_router.register("read_project_memory",  func(_a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _handle_read_project_memory(fp))
	_router.register("write_project_memory", func(a: Dictionary, fp: String, b: String, _c: ToolContext) -> Dictionary: return _handle_write_project_memory(a, fp, b))

	# ── Stored results / manifest / replay ────────────────────────────────────
	_router.register("read_tool_result",       func(a: Dictionary, _fp: String, _b: String, c: ToolContext) -> Dictionary: return _handle_read_tool_result(a, c))
	_router.register("update_project_manifest",func(_a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _manifest.handle_update_project_manifest(fp))
	_router.register("run_replay_test",        func(a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _replay_tests.handle_run_replay_test(a, fp))
	_router.register("record_session_as_replay", func(a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _replay_tests.handle_record_session_as_replay(a, fp))
	_router.register("list_recorded_sessions",   func(a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _replay_tests.handle_list_recorded_sessions(a, fp))

	# ── Code index ────────────────────────────────────────────────────────────
	_router.register("query_batch",          func(a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _code_index.handle_query_batch(a, fp))
	_router.register("query_code_index",     func(a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _code_index.handle_query_code_index(a, fp))
	_router.register("get_file_summary",     func(a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _code_index.handle_get_file_summary(a, fp))
	_router.register("find_symbol",          func(a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _code_index.handle_find_symbol(a, fp))
	_router.register("find_callers",         func(a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _code_index.handle_find_callers(a, fp))
	_router.register("find_tool_owner",      func(a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _code_index.handle_find_tool_owner(a, fp))
	_router.register("refresh_code_index",   func(_a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _code_index.handle_refresh_code_index(fp))

	# ── Verification ──────────────────────────────────────────────────────────
	_router.register("run_validation",                    func(_a: Dictionary, fp: String, _b: String, c: ToolContext) -> Dictionary: return _verification.handle_run_validation(fp, c.effective_mode))
	_router.register("validate_tool_registry",            func(_a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _verification.handle_validate_tool_registry(fp))
	_router.register("validate_mode_exposure",            func(_a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _verification.handle_validate_mode_exposure(fp))
	_router.register("validate_no_duplicate_class_names", func(_a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _verification.handle_validate_no_duplicate_class_names(fp))
	_router.register("validate_project_index", func(_a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _handle_validate_project_index(fp))

	# ── Structured per-bot memory ─────────────────────────────────────────────
	_router.register("memory_write",  func(a: Dictionary, fp: String, b: String, _c: ToolContext) -> Dictionary: return _memory_ops.handle_memory_write(a, fp, b))
	_router.register("memory_query",  func(a: Dictionary, fp: String, b: String, _c: ToolContext) -> Dictionary: return _memory_ops.handle_memory_query(a, fp, b))
	_router.register("memory_update", func(a: Dictionary, fp: String, b: String, _c: ToolContext) -> Dictionary: return _memory_ops.handle_memory_update(a, fp, b))
	_router.register("memory_delete", func(a: Dictionary, fp: String, b: String, _c: ToolContext) -> Dictionary: return _memory_ops.handle_memory_delete(a, fp, b))

	# ── Structured project memory ─────────────────────────────────────────────
	_router.register("write_project_memory_entry", func(a: Dictionary, fp: String, b: String, _c: ToolContext) -> Dictionary: return _proj_memory.handle_write_project_memory_entry(a, fp, b))
	_router.register("search_project_memory",      func(a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _proj_memory.handle_search_project_memory(a, fp))
	_router.register("get_recent_decisions",       func(_a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _proj_memory.handle_get_recent_decisions(fp))
	_router.register("get_known_risks",            func(_a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _proj_memory.handle_get_known_risks(fp))
	_router.register("get_open_questions",         func(_a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _proj_memory.handle_get_open_questions(fp))

	# ── Delegation / role manager ─────────────────────────────────────────────
	_router.register("delegate_task",         func(a: Dictionary, fp: String, b: String, _c: ToolContext) -> Dictionary: return _delegation.handle_delegate_task(a, fp, b))
	_router.register("get_delegation_queue",  func(a: Dictionary, fp: String, b: String, _c: ToolContext) -> Dictionary: return _delegation.handle_get_delegation_queue(a, fp, b))
	_router.register("respond_to_delegation", func(a: Dictionary, fp: String, b: String, _c: ToolContext) -> Dictionary: return _delegation.handle_respond_to_delegation(a, fp, b))
	_router.register("assign_bot_role",       func(a: Dictionary, fp: String, b: String, _c: ToolContext) -> Dictionary: return _role_manager.handle_assign_bot_role(a, fp, b))
	_router.register("get_bot_role",          func(a: Dictionary, fp: String, _b: String, _c: ToolContext) -> Dictionary: return _role_manager.handle_get_bot_role(a, fp))

func ensure_index_fresh(folder_path: String) -> bool:
	if folder_path.is_empty():
		return false
	if _code_index._is_cache_valid(folder_path):
		return false
	_code_index.handle_refresh_code_index(folder_path)
	return true

# ── Worker / project helpers ──────────────────────────────────────────────────

func tools_enabled(bot_id: String) -> bool:
	for w: Dictionary in GameData.workers:
		if w.get("name", "") == bot_id:
			return w.get("tools_enabled", false)
	return false

func get_bot_model(bot_id: String) -> String:
	for w: Dictionary in GameData.workers:
		if w.get("name", "") == bot_id:
			return w.get("model", "")
	return ""

func get_folder_path(bot_id: String) -> String:
	var worker_uid := ""
	for w: Dictionary in GameData.workers:
		if w.get("name", "") == bot_id:
			worker_uid = w.get("id", "")
			break
	if worker_uid.is_empty():
		return ""
	for p: Dictionary in GameData.projects:
		if p.get("worker_id", "") == worker_uid:
			return p.get("folder_path", "")
	return ""

func is_reflection_enabled(bot_id: String) -> bool:
	for w: Dictionary in GameData.workers:
		if w.get("name", "") == bot_id:
			return w.get("reflection_enabled", false)
	return false

func is_autonomous_enabled(bot_id: String) -> bool:
	for w: Dictionary in GameData.workers:
		if w.get("name", "") == bot_id:
			return w.get("autonomous_enabled", false)
	return false

func get_mode(bot_id: String) -> String:
	for w: Dictionary in GameData.workers:
		if w.get("name", "") == bot_id:
			return w.get("mode", "apply")
	return "apply"

func get_tool_definitions_for_mode(mode: String) -> Array:
	return _policy.filter_tools_for_mode(ToolDefinitions.get_all(), mode)

# ── Tool execution ────────────────────────────────────────────────────────────

func execute_tool(tool_call: Dictionary, folder_path: String, bot_id: String, ctx: ToolContext) -> Dictionary:
	var fn: Dictionary = tool_call.get("function", {})
	var fn_name: String = fn.get("name", "")
	var args_str: String = fn.get("arguments", "{}")
	if args_str.strip_edges().is_empty():
		args_str = "{}"
	var args_raw: Variant = JSON.parse_string(args_str)
	var args: Dictionary = args_raw if args_raw is Dictionary else {}

	ctx.tool_calls_total += 1

	# Emit world visualization event
	MessageBus.emit_signal("tool_called", bot_id, fn_name)

	# Policy check
	var policy_result: Dictionary = _policy.check(fn_name, args, ctx)
	var _p_allowed: bool = policy_result.get("allowed", true)
	var _p_reason: String = policy_result.get("reason", "") as String
	var _p_severity: String = policy_result.get("severity", "high") as String
	ctx.log_policy_event(fn_name, _p_allowed, _p_reason, _p_severity)
	if not policy_result.get("allowed", true):
		if _p_severity in ["high", "critical"]:
			MessageBus.emit_signal("approval_needed", bot_id, fn_name)
		var block_res: Dictionary = {
			"result": policy_result.get("result", "Blocked by policy."),
			"chat_icon": "🛡️",
			"chat_msg": "BLOCKED: " + fn_name + " — " + policy_result.get("reason", "")
		}
		if policy_result.has("suggestion_tool"):
			block_res["suggestion_tool"] = policy_result["suggestion_tool"]
			block_res["suggestion_args"] = policy_result.get("suggestion_args", {})
		return block_res

	var result := _dispatch(fn_name, args, folder_path, bot_id, ctx)

	# Attach risk level to any result that needs confirmation
	if result.get("needs_confirmation", false) and not result.has("risk"):
		result["risk"] = _policy.get_risk_level(fn_name)

	# Update context after successful call
	_update_context_after_call(fn_name, args, result, ctx)

	return result

func _dispatch(fn_name: String, args: Dictionary, folder_path: String, bot_id: String, ctx: ToolContext) -> Dictionary:
	# Plugin registry check first — new tools live here
	if _registry.has_tool(fn_name):
		return _registry.dispatch(fn_name, args, folder_path, bot_id, ctx)
	# All legacy handlers now route through DispatchRouter
	return _router.dispatch(fn_name, args, folder_path, bot_id, ctx)

func _update_context_after_call(fn_name: String, args: Dictionary, result: Dictionary, ctx: ToolContext) -> void:
	ctx.mark_tool_completed(fn_name)
	match fn_name:
		"get_file_info":
			if result.has("file_metadata"):
				var meta: Dictionary = result.get("file_metadata", {})
				var path: String = meta.get("path", "")
				if not path.is_empty():
					ctx.store_file_metadata(path, meta)
		"list_functions", "list_symbols":
			var path: String = result.get("function_listed_path", args.get("path", ""))
			if not path.is_empty():
				ctx.mark_function_listed(path)
				var total_lines: int = result.get("total_lines", -1)
				if total_lines > 0 and not ctx.file_metadata.has(path):
					ctx.store_file_metadata(path, {"path": path, "line_count": total_lines})
		"read_project_manifest":
			var file_data: Array = result.get("manifest_file_data", [])
			for fd: Variant in file_data:
				if fd is Dictionary:
					var fpath: String = (fd as Dictionary).get("path", "")
					var flines: int = (fd as Dictionary).get("lines", -1)
					if not fpath.is_empty() and flines >= 0:
						ctx.manifest_file_lines[fpath] = flines
		"read_file", "read_file_range":
			if result.has("read_meta"):
				var meta: Dictionary = result.get("read_meta", {})
				var path: String = meta.get("path", "")
				if not path.is_empty():
					ctx.mark_file_read(path, meta.get("mode", "full"), meta.get("chars", 0), meta.get("truncated", false))
					var tool_short := "rf" if fn_name == "read_file" else "rfr"
					ctx.store_result(ctx.model_iterations, tool_short, path, result.get("result", ""))

# ── Coordination handlers ─────────────────────────────────────────────────────

func _handle_send_to_bot(args: Dictionary, bot_id: String) -> Dictionary:
	var target: String = args.get("bot_name", "")
	var message: String = args.get("message", "")
	if target.is_empty() or message.is_empty():
		return {"result": "Error: bot_name and message are required.", "chat_icon": "📨", "chat_msg": "send_to_bot: (invalid)"}
	var target_exists := false
	for w: Dictionary in GameData.workers:
		if w.get("name", "") == target:
			target_exists = true
			break
	if not target_exists:
		return {"result": "Error: bot '" + target + "' not found.", "chat_icon": "📨", "chat_msg": "send_to_bot: " + target + " (not found)"}
	MessageBus.send(bot_id, target, message)
	return {"result": "OK: message queued for " + target + ".", "chat_icon": "📨", "chat_msg": "send_to_bot: → " + target}

func _handle_set_bot_config(args: Dictionary, bot_id: String, _ctx: ToolContext) -> Dictionary:
	var key: String = args.get("key", "")
	var value_str: String = args.get("value", "")
	var allowed := ["autonomous_enabled", "idle_timeout_minutes", "reflection_enabled"]
	if not key in allowed:
		return {"result": "Error: allowed keys are: " + ", ".join(allowed), "chat_icon": "⚙️", "chat_msg": "set_bot_config: " + key + " (not allowed)"}
	var value: Variant
	if key == "idle_timeout_minutes":
		value = int(value_str)
	else:
		value = value_str.to_lower() == "true"
	GameData.update_worker_config(bot_id, key, value)
	GameManager.push_log(bot_id + " config: " + key + " = " + str(value))
	return {"result": "OK: " + key + " = " + str(value), "chat_icon": "⚙️", "chat_msg": "set_bot_config: " + key + " = " + str(value)}

func _handle_read_project_memory(folder_path: String) -> Dictionary:
	var path := folder_path.path_join(".codebots").path_join("project_memory.md")
	if not FileAccess.file_exists(path):
		return {"result": "(no shared project memory yet — use write_project_memory)", "chat_icon": "🧠", "chat_msg": "read_project_memory: (empty)"}
	var f := FileAccess.open(path, FileAccess.READ)
	if not f:
		return {"result": "Error: could not read project memory.", "chat_icon": "🧠", "chat_msg": "read_project_memory: failed"}
	var content := f.get_as_text()
	f.close()
	return {"result": content, "chat_icon": "🧠", "chat_msg": "read_project_memory: " + str(content.length()) + " chars"}

func _handle_write_project_memory(args: Dictionary, folder_path: String, bot_id: String) -> Dictionary:
	var type: String = args.get("type", "fact")
	var content: String = args.get("content", "")
	if content.is_empty():
		return {"result": "Error: content is required.", "chat_icon": "🧠", "chat_msg": "write_project_memory: (empty)"}
	var codebots_dir := folder_path.path_join(".codebots")
	if not DirAccess.dir_exists_absolute(codebots_dir):
		DirAccess.make_dir_recursive_absolute(codebots_dir)
	var path := codebots_dir.path_join("project_memory.md")
	var t := Time.get_datetime_dict_from_system()
	var timestamp := "%04d-%02d-%02d %02d:%02d" % [t.year, t.month, t.day, t.hour, t.minute]
	var entry := "\n## [" + type.to_upper() + "] " + timestamp + " (" + bot_id + ")\n" + content + "\n"
	var f: FileAccess
	if FileAccess.file_exists(path):
		f = FileAccess.open(path, FileAccess.READ_WRITE)
		if f:
			f.seek_end(0)
	else:
		f = FileAccess.open(path, FileAccess.WRITE)
	if not f:
		return {"result": "Error: could not write project memory.", "chat_icon": "🧠", "chat_msg": "write_project_memory: failed"}
	f.store_string(entry)
	f.close()
	return {"result": "OK: project memory updated.", "chat_icon": "🧠", "chat_msg": "write_project_memory: [" + type + "] saved"}

# ── Stored result access ─────────────────────────────────────────────────────

func _handle_read_tool_result(args: Dictionary, ctx: ToolContext) -> Dictionary:
	var result_id: String = args.get("result_id", "")
	if result_id.is_empty():
		var keys := ctx.list_stored_keys()
		if keys.is_empty():
			return {"result": "(no stored results yet — read files first)",
				"chat_icon": "📦", "chat_msg": "read_tool_result: (none)"}
		return {"result": "Stored result IDs:\n" + "\n".join(keys),
			"chat_icon": "📦", "chat_msg": "read_tool_result: list (" + str(keys.size()) + ")"}
	var content := ctx.get_result(result_id)
	if content.is_empty():
		return {"result": "Error: '" + result_id + "' not found. Call read_tool_result with no argument to list IDs.",
			"chat_icon": "📦", "chat_msg": "read_tool_result: not found"}
	return {"result": content, "chat_icon": "📦",
		"chat_msg": "read_tool_result: " + result_id + " (" + str(content.length()) + " chars)"}

func _handle_validate_project_index(fp: String) -> Dictionary:
	var vpi := _verification.handle_validate_project_index(fp)
	var cache_age := _code_index.get_cache_age_seconds()
	var age_note: String = " (in-memory cache: not built — index queries will hit disk)"
	if cache_age >= 0.0:
		age_note = " (in-memory cache: %.0fs old)" % cache_age
	vpi["result"] = (vpi.get("result", "") as String) + age_note
	return vpi

# ── Router / write-gate access ────────────────────────────────────────────────

func get_router() -> DispatchRouter:
	return _router

func get_write_gate() -> WriteGate:
	return _write_gate

func execute_write_confirmed(full_path: String, content: String, bot_id: String, rel_path: String) -> Dictionary:
	return _write_gate.execute_write_confirmed(full_path, content, bot_id, rel_path, get_folder_path(bot_id))

func execute_delete_confirmed(full_path: String, bot_id: String, rel_path: String) -> Dictionary:
	return _write_gate.execute_delete_confirmed(full_path, bot_id, rel_path, get_folder_path(bot_id))

func execute_rename_confirmed(old_full: String, new_full: String, bot_id: String, old_rel: String, new_rel: String) -> Dictionary:
	return _write_gate.execute_rename_confirmed(old_full, new_full, bot_id, old_rel, new_rel, get_folder_path(bot_id))
