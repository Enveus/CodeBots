class_name ToolPolicy
extends RefCounted

const SAFE_READ_LINES := 150

# Declarative tool dependency graph — each tool requires one of the listed
# predecessor tools to have been called (per ToolContext.completed_tools) before
# it is allowed. Path-bound dependencies (preflight for read_file_range) are
# enforced separately because they need to compare arg-paths.
const TOOL_DEPENDENCIES: Dictionary = {
	"apply_patch":               ["propose_patch"],
	"apply_approved_patch_plan": ["preview_patch_plan", "create_patch_plan"],
	"approve_patch_plan":        ["preview_patch_plan", "create_patch_plan"],
	"refresh_code_index":        ["validate_project_index", "analyze_project", "read_project_manifest"],
	"get_call_graph":            ["refresh_code_index", "validate_project_index", "find_symbol", "query_code_index", "summarize_architecture"],
}

# Risk levels for write-confirmation dialog (critical = no approve-all)
const TOOL_RISK: Dictionary = {
	"delete_file": "critical",
	"restore_backup": "critical",
	"write_file": "high",
	"apply_patch": "high",
	"apply_approved_patch_plan": "high",
	"create_directory": "high",
	"rename_file": "high",
	"update_goals": "medium",
	"update_persona": "medium",
	"update_task_queue": "medium",
	"write_bot_note": "medium",
	"log_failure": "medium",
	"write_project_memory": "medium",
	"write_project_memory_entry": "medium",
	"memory_write": "medium",
	"memory_update": "medium",
	"memory_delete": "medium",
	"set_bot_config": "medium",
	"approve_patch_plan": "medium",
	"assign_bot_role": "low",
	"refresh_code_index": "low",
}

# These tools are preferred as the first call in autonomous sessions.
# Blocked at iteration 0 in manual sessions unless user mentions prior work.
const AUTONOMOUS_PREFERRED: Array = [
	"read_goals", "read_task_queue", "read_bot_note", "read_failures", "memory_query",
]

const INSPECT_BLOCKED: Array = [
	"write_file", "apply_patch", "update_goals", "update_persona",
	"list_backups", "restore_backup", "set_bot_config",
	"create_directory", "delete_file", "rename_file", "update_task_queue",
	"write_bot_note", "log_failure", "write_project_memory",
	"write_project_memory_entry", "memory_write", "memory_update", "memory_delete",
	"create_task", "update_task_status", "assign_task",
	"create_patch_plan", "approve_patch_plan", "reject_patch_plan", "apply_approved_patch_plan",
	"delegate_task", "respond_to_delegation", "assign_bot_role", "refresh_code_index",
	"advance_workflow_phase",
]
# PLAN: full read access (includes memory/context reads), all writes hidden.
const PLAN_BLOCKED: Array = [
	"write_file", "apply_patch", "update_goals", "update_persona",
	"restore_backup", "set_bot_config",
	"create_directory", "delete_file", "rename_file", "update_task_queue",
	"write_bot_note", "log_failure", "write_project_memory",
	"memory_write", "memory_update", "memory_delete",
	"apply_approved_patch_plan", "approve_patch_plan",
	# Phase-upgrade writes — must not be exposed in PLAN: mutate memory/roles
	"write_project_memory_entry", "assign_bot_role",
]
const PROPOSE_BLOCKED: Array = [
	"write_file", "apply_patch", "restore_backup", "delete_file", "rename_file",
	"create_directory", "apply_approved_patch_plan",
]
# propose_patch is read-only (produces diff, never mutates) — always allowed
const ALWAYS_ALLOWED: Array = [
	"propose_patch", "get_file_info", "list_functions", "list_symbols",
	"analyze_project", "validate_tools", "get_game_log", "get_ai_log",
	"get_bot_stats", "read_bot_note", "read_goals", "read_failures",
	"read_task_queue", "git_status", "git_diff", "git_log", "git_show",
	"search_files", "list_directory",
	"read_tool_result", "read_project_manifest", "update_project_manifest",
	"run_replay_test", "record_session_as_replay", "list_recorded_sessions",
	# Code index reads
	"query_batch", "query_code_index", "get_file_summary", "find_symbol", "find_callers", "find_tool_owner",
	"find_implementations", "get_call_graph", "summarize_architecture",
	# Verification reads
	"run_validation", "validate_tool_registry", "validate_mode_exposure",
	"validate_no_duplicate_class_names", "validate_project_index",
	# Task reads
	"list_tasks", "get_task",
	# Memory reads
	"search_project_memory", "get_recent_decisions", "get_known_risks", "get_open_questions",
	"memory_query",
	# Patch plan reads
	"preview_patch_plan",
	# Delegation reads
	"get_delegation_queue", "get_bot_role",
	# Workflow reads
	"get_workflow_status",
]

func get_risk_level(tool_name: String) -> String:
	return TOOL_RISK.get(tool_name, "low")

static func user_mentions_prior_work(prompt: String) -> bool:
	var p := prompt.to_lower()
	for kw: String in ["continue", "pick up", "where we left", "from before", "last time",
			"previous", "keep going", "resume", "as discussed", "like before",
			"my goals", "my notes", "my failures", "my tasks", "read my", "check my"]:
		if p.contains(kw):
			return true
	return false

## The Agent Kernel grants every tool. Reads and analysis are always free;
## risky writes are surfaced to the user for confirmation by the executor
## (see ToolContext / WriteGate), not blocked here. There are no modes, no
## phases, and no preflight rituals — the bot is trusted to use its own
## judgement, and the constants above are kept only for reference/cleanup.
func check(tool_name: String, _args: Dictionary, _ctx: ToolContext) -> Dictionary:
	return _allow(tool_name)

func _allow(tool_name: String) -> Dictionary:
	return {"allowed": true, "tool": tool_name}

func _block(tool_name: String, reason: String, severity: String = "high") -> Dictionary:
	return {"allowed": false, "tool": tool_name, "reason": reason, "severity": severity,
		"result": "Blocked by policy:\n" + reason}

func _block_with_suggestion(tool_name: String, reason: String, suggest_tool: String, suggest_args: Dictionary, severity: String = "minor") -> Dictionary:
	var suggestion := "\nNext call: " + suggest_tool + "(" + JSON.stringify(suggest_args) + ")"
	return {"allowed": false, "tool": tool_name, "reason": reason, "severity": severity,
		"result": "Blocked by policy:\n" + reason + suggestion,
		"suggestion_tool": suggest_tool, "suggestion_args": suggest_args}

func filter_tools_for_mode(all_tools: Array, mode: String) -> Array:
	var blocked: Array = []
	match mode:
		"inspect": blocked = INSPECT_BLOCKED
		"plan":    blocked = PLAN_BLOCKED
		"propose": blocked = PROPOSE_BLOCKED
		_: return all_tools
	return all_tools.filter(func(t: Dictionary) -> bool:
		return not ((t.get("function", {}) as Dictionary).get("name", "") in blocked))

static func classify_request_mode(prompt: String, default_mode: String) -> String:
	var p := prompt.to_lower()
	# Explicit no-writes → inspect (strictest read-only, fewest tools)
	for kw: String in ["don't modify", "do not modify", "just tell me", "what would you do",
			"review only", "no changes", "don't change", "just read", "read only",
			"just tell", "don't write", "do not write", "don't touch", "not modify",
			"without modifying", "without changing", "don't make any changes",
			"don't make changes", "no modifications", "without making"]:
		if p.contains(kw):
			return "inspect"
	# "Inspect freely, writes deferred" → plan (full reads, all writes hidden)
	for kw: String in ["until i approve", "until approved", "just don't make",
			"don't apply yet", "learn the codebase", "learn my codebase",
			"understand the codebase", "make a plan", "build a plan", "create a plan",
			"write a plan", "write me a plan", "plan for", "read and plan",
			"inspect and plan", "learn and plan", "go ahead and learn", "understand first",
			"don't implement yet", "do not implement yet",
			"explore the", "explore your", "explore and", "explore my",
			"investigate", "survey the", "audit the", "analyze and plan",
			"read the codebase", "read my codebase", "read the code",
			"just explore"]:
		if p.contains(kw):
			return "plan"
	# Diff/preview signals → propose
	for kw: String in ["propose", "draft a plan", "what changes would you", "how would you fix",
			"outline the changes"]:
		if p.contains(kw):
			return "propose"
	# Explicit apply/write signals → apply (escalates out of sticky plan/propose)
	for kw: String in ["apply it", "apply the", "apply that", "make the change", "make the changes",
			"implement it", "implement the", "go ahead and modify", "go ahead and write",
			"go ahead and apply", "go ahead and make", "write the file", "execute it",
			"commit the changes", "do it now", "yes do it", "go for it"]:
		if p.contains(kw):
			return "apply"
	# Full autonomy signals → autonomous
	for kw: String in ["work autonomously", "run autonomously", "keep working on it",
			"run on your own", "work on your own"]:
		if p.contains(kw):
			return "autonomous"
	return default_mode
