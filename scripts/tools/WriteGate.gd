class_name WriteGate
extends RefCounted

## Single gating object that ALL disk mutations must route through.
##
## Responsibilities:
##   1. Path safety: re-validate paths before any FileOps call (defense in depth —
##      FileOps already does this, but the gate guarantees no future caller
##      bypasses safety by reaching into FileOps directly).
##   2. Risk tagging: every confirmation-required result is annotated with the
##      ToolPolicy-derived risk level so the UI can render the right badge.
##   3. Patch preview recording: when a write/patch produces a confirm_preview,
##      the gate stashes it into ToolContext.last_patch_preview so the workflow
##      engine can require a non-empty preview before transitioning PLAN→APPLY.
##   4. Backup + confirm-then-write: confirmed-write paths still flow through
##      FileOps' execute_*_confirmed methods, but the gate is the single
##      callable surface exposed to BotToolExecutor.
##
## Net effect: BotToolExecutor no longer touches FileOps for mutations — only
## reads (read_file, list_directory, etc.) stay in FileOps.

var _file_ops: FileOps
var _policy: ToolPolicy

func _init(file_ops: FileOps, policy: ToolPolicy) -> void:
	_file_ops = file_ops
	_policy = policy

# ── Pre-confirmation handlers (return needs_confirmation=true) ────────────────

func handle_write_file(args: Dictionary, folder_path: String, _bot_id: String, ctx: ToolContext) -> Dictionary:
	if not _safe_path_ok(args.get("path", ""), folder_path):
		return _escape_error("write_file", args.get("path", ""))
	var result := _file_ops.handle_write_file(args, folder_path)
	return _annotate(result, "write_file", ctx)

func handle_apply_patch(args: Dictionary, folder_path: String, _bot_id: String, ctx: ToolContext) -> Dictionary:
	if not _safe_path_ok(args.get("path", ""), folder_path):
		return _escape_error("apply_patch", args.get("path", ""))
	var result := _file_ops.handle_apply_patch(args, folder_path)
	return _annotate(result, "apply_patch", ctx)

func handle_delete_file(args: Dictionary, folder_path: String, _bot_id: String, ctx: ToolContext) -> Dictionary:
	if not _safe_path_ok(args.get("path", ""), folder_path):
		return _escape_error("delete_file", args.get("path", ""))
	var result := _file_ops.handle_delete_file(args, folder_path)
	return _annotate(result, "delete_file", ctx)

func handle_rename_file(args: Dictionary, folder_path: String, _bot_id: String, ctx: ToolContext) -> Dictionary:
	if not _safe_path_ok(args.get("old_path", ""), folder_path):
		return _escape_error("rename_file", args.get("old_path", ""))
	if not _safe_path_ok(args.get("new_path", ""), folder_path):
		return _escape_error("rename_file", args.get("new_path", ""))
	var result := _file_ops.handle_rename_file(args, folder_path)
	return _annotate(result, "rename_file", ctx)

func handle_create_directory(args: Dictionary, folder_path: String, bot_id: String, ctx: ToolContext) -> Dictionary:
	if not _safe_path_ok(args.get("path", ""), folder_path):
		return _escape_error("create_directory", args.get("path", ""))
	var result := _file_ops.handle_create_directory(args, folder_path, bot_id)
	return _annotate(result, "create_directory", ctx)

func handle_restore_backup(args: Dictionary, folder_path: String, _bot_id: String, ctx: ToolContext) -> Dictionary:
	if not _safe_path_ok(args.get("path", ""), folder_path):
		return _escape_error("restore_backup", args.get("path", ""))
	var result := _file_ops.handle_restore_backup(args, folder_path)
	return _annotate(result, "restore_backup", ctx)

func handle_propose_patch(args: Dictionary, folder_path: String, _bot_id: String, ctx: ToolContext) -> Dictionary:
	# propose_patch is read-only (never writes) — but it IS the canonical
	# "patch preview" mechanism, so the gate stashes the result for PLAN→APPLY gating.
	if not _safe_path_ok(args.get("path", ""), folder_path):
		return _escape_error("propose_patch", args.get("path", ""))
	var result := _file_ops.handle_propose_patch(args, folder_path)
	var result_text: String = result.get("result", "") as String
	if not result_text.begins_with("Error"):
		ctx.last_patch_preview = result_text
		ctx.patch_preview_at_iter = ctx.model_iterations
	return result

# ── Post-confirmation execution (called by BotSessionController) ──────────────

func execute_write_confirmed(full_path: String, content: String, bot_id: String,
		rel_path: String, folder_path: String) -> Dictionary:
	return _file_ops.execute_write_confirmed(full_path, content, bot_id, rel_path, folder_path)

func execute_delete_confirmed(full_path: String, bot_id: String,
		rel_path: String, folder_path: String) -> Dictionary:
	return _file_ops.execute_delete_confirmed(full_path, bot_id, rel_path, folder_path)

func execute_rename_confirmed(old_full: String, new_full: String, bot_id: String,
		old_rel: String, new_rel: String, folder_path: String) -> Dictionary:
	return _file_ops.execute_rename_confirmed(old_full, new_full, bot_id, old_rel, new_rel, folder_path)

# ── Internal helpers ──────────────────────────────────────────────────────────

func _safe_path_ok(rel: String, folder_path: String) -> bool:
	if rel == null:
		return false
	var s: String = rel as String
	if s.is_empty():
		return false
	var resolved := PathSafety.safe_path(folder_path, s)
	return not resolved.is_empty()

func _escape_error(tool_name: String, rel: String) -> Dictionary:
	return {
		"result": "Error: path escapes project folder (blocked by WriteGate): " + rel,
		"chat_icon": "🛡️",
		"chat_msg": tool_name + ": path-escape rejected",
	}

func _annotate(result: Dictionary, tool_name: String, ctx: ToolContext) -> Dictionary:
	# Attach risk tag for confirmation dialog
	if result.get("needs_confirmation", false):
		result["risk"] = _policy.get_risk_level(tool_name)
		# Stash preview so PLAN→APPLY gating can require it
		var preview: String = result.get("confirm_preview", "") as String
		if not preview.is_empty():
			ctx.last_patch_preview = preview
			ctx.patch_preview_at_iter = ctx.model_iterations
	return result
