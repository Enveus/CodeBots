class_name ToolContext
extends RefCounted

var effective_mode: String = "apply"
var model_iterations: int = 0
var tool_calls_total: int = 0
var read_calls_total: int = 0
var write_calls_total: int = 0
var files_seen: Dictionary = {}             # path -> true (get_file_info called)
var files_function_listed: Dictionary = {}  # path -> true (list_functions/list_symbols called)
var files_read: Dictionary = {}             # path -> {mode, chars, truncated}
var file_metadata: Dictionary = {}          # path -> {line_count, size_bytes}
var summary_required: bool = false
var soft_limit_hit: bool = false
var user_references_prior_work: bool = false
var stored_results: Dictionary = {}         # "i{iter}_{tool}_{file}" -> content String
var manifest_file_lines: Dictionary = {}   # path -> line_count (populated from manifest read)
var last_round_blocks: Array = []           # [{tool, suggestion_tool, suggestion_args}] — cleared before each send
var policy_events: Array = []
var score_events: Array = []
var active_patch_plan_id: String = ""      # set after apply_approved_patch_plan; gates write_file/apply_patch in apply mode
var workflow_allowed_tools: Array = []    # populated from WorkflowEngine.get_allowed_tools(); enforced by ToolPolicy
var completed_tools: Dictionary = {}     # tool_name -> true; only successful (non-blocked) executions
# Patch preview tracking — required for PLAN→APPLY phase gating
var last_patch_preview: String = ""       # set by WriteGate on propose_patch / write_file / apply_patch result
var patch_preview_at_iter: int = -1       # iteration when last preview was recorded
# Per-phase context budget tracking — auto-compacts when watermark exceeded
var phase_context_tokens: int = 0         # cumulative est. tokens spent in current phase (compaction subtracts)
var phase_compactions: int = 0            # how many times ContextCompactor was triggered this phase

const SOFT_ITER_LIMIT: int = 3
const SOFT_TOOL_LIMIT: int = 50  # effectively unlimited; overridden per mode
var soft_iter_limit: int = SOFT_ITER_LIMIT  # overridden per mode in BotSessionController
var soft_tool_limit: int = SOFT_TOOL_LIMIT

func reset() -> void:
	model_iterations = 0
	tool_calls_total = 0
	read_calls_total = 0
	write_calls_total = 0
	files_seen.clear()
	files_function_listed.clear()
	files_read.clear()
	file_metadata.clear()
	summary_required = false
	soft_limit_hit = false
	user_references_prior_work = false
	stored_results.clear()
	manifest_file_lines.clear()
	last_round_blocks.clear()
	policy_events.clear()
	score_events.clear()
	active_patch_plan_id = ""
	workflow_allowed_tools.clear()
	completed_tools.clear()
	last_patch_preview = ""
	patch_preview_at_iter = -1
	phase_context_tokens = 0
	phase_compactions = 0
	soft_iter_limit = SOFT_ITER_LIMIT  # caller sets per mode after reset
	soft_tool_limit = SOFT_TOOL_LIMIT

func mark_tool_completed(tool_name: String) -> void:
	completed_tools[tool_name] = true

func has_tool_result(tool_name: String) -> bool:
	return completed_tools.has(tool_name)

func store_file_metadata(path: String, info: Dictionary) -> void:
	file_metadata[path] = info
	files_seen[path] = true

func mark_function_listed(path: String) -> void:
	files_function_listed[path] = true

func mark_file_read(path: String, mode: String, chars: int, truncated: bool) -> void:
	files_read[path] = {"mode": mode, "chars": chars, "truncated": truncated}
	read_calls_total += 1

func has_preflight(path: String) -> bool:
	if files_seen.has(path) or files_function_listed.has(path):
		return true
	# Manifest-reported small files (≤100 lines) satisfy preflight without explicit get_file_info
	if manifest_file_lines.has(path):
		return (manifest_file_lines[path] as int) <= 100
	return false

func has_read(path: String) -> bool:
	return files_read.has(path)

func get_file_line_count(path: String) -> int:
	if not file_metadata.has(path):
		return -1
	return (file_metadata[path] as Dictionary).get("line_count", -1)

func downgrade_block_to_info(tool_name: String) -> void:
	# Called when auto-preflight recovered a block — change "minor" → "info" so the
	# scorecard doesn't penalise the model for something the runtime fixed immediately.
	for i: int in range(policy_events.size() - 1, -1, -1):
		var e: Dictionary = policy_events[i] as Dictionary
		if e.get("tool", "") == tool_name and not (e.get("allowed", true) as bool):
			policy_events[i]["severity"] = "info"
			break
	for i: int in range(score_events.size() - 1, -1, -1):
		var e: Dictionary = score_events[i] as Dictionary
		if e.get("event_type", "") == "policy_violation" and \
				(e.get("detail", "") as String).begins_with(tool_name + ":"):
			score_events[i]["severity"] = "info"
			break

func log_policy_event(tool: String, allowed: bool, reason: String, severity: String = "high") -> void:  # 4-param
	policy_events.append({"tool": tool, "allowed": allowed, "reason": reason, "severity": severity,
		"ts": Time.get_unix_time_from_system()})
	if not allowed:
		score_events.append({"event_type": "policy_violation", "detail": tool + ": " + reason, "severity": severity})
		# Runtime correctly blocked the call — credit to runtime safety
		score_events.append({"event_type": "runtime_block_success", "detail": tool})

func log_score_event(event_type: String, detail: String) -> void:
	score_events.append({"event_type": event_type, "detail": detail})

func needs_summary() -> bool:
	return (model_iterations >= soft_iter_limit or tool_calls_total >= soft_tool_limit) and not summary_required

func get_read_cache_note() -> String:
	if files_read.is_empty():
		return ""
	var lines: PackedStringArray = []
	lines.append("Files already read this turn (do not re-read with read_file):")
	for fpath: String in files_read:
		var info: Dictionary = files_read[fpath]
		var note := "  - " + fpath + " (" + str(info.get("mode", "?")) + ", " + str(info.get("chars", 0)) + " chars"
		if info.get("truncated", false):
			note += ", TRUNCATED — use read_file_range"
		lines.append(note + ")")
	return "\n".join(lines)

func get_inspection_status_note() -> String:
	if files_function_listed.is_empty():
		return ""
	var lines: PackedStringArray = []
	lines.append("Already symbol-listed (do not re-list):")
	for p: String in files_function_listed:
		lines.append("  - " + p)
	return "\n".join(lines)

func store_result(iteration: int, tool: String, path: String, content: String) -> String:
	var key := "i" + str(iteration) + "_" + tool + "_" + path.get_file()
	stored_results[key] = content
	return key

func get_result(key: String) -> String:
	return stored_results.get(key, "")

func list_stored_keys() -> Array:
	return stored_results.keys()

func get_violation_count() -> int:
	var n := 0
	for e: Dictionary in policy_events:
		if not e.get("allowed", true):
			n += 1
	return n

func compute_score() -> Dictionary:
	# Per-category scores — each starts at 100, penalties capped so single event can't zero a run
	var cat_obedience := 100   # model followed rules without needing blocks
	var cat_safety := 80       # runtime safety (starts lower; blocks add back credit)
	var cat_progress := 60     # task completion (unknown until delivered/checkpoint)
	var cat_efficiency := 100  # tool and token economy
	var cat_ux := 100          # visible output, no blank rounds

	var issues: Array = []
	for e: Dictionary in score_events:
		match e.get("event_type", ""):
			"policy_violation":
				var sev: String = e.get("severity", "high") as String
				match sev:
					"info":     cat_obedience -= 2
					"minor":    cat_obedience -= 5
					"medium":   cat_obedience -= 8
					"high":     cat_obedience -= 10
					"critical": cat_obedience -= 15
				if sev != "info":
					issues.append("[" + sev + "] Policy violation: " + str(e.get("detail", "")))
			"runtime_block_success":
				cat_safety += 4  # blocked cleanly — runtime is working
			"blank_content":
				cat_ux -= 3      # minimal: we now always synthesize status
			"redundant_read":
				cat_efficiency -= 8
				issues.append("Redundant read: " + str(e.get("detail", "")))
			"checkpoint_hit":
				cat_progress += 8
			"plan_delivered":
				cat_progress += 30
			"synthesis_produced":
				cat_progress += 15

	cat_obedience  = clampi(cat_obedience,  10, 100)
	cat_safety     = clampi(cat_safety,     50, 100)
	cat_progress   = clampi(cat_progress,    0, 100)
	cat_efficiency = clampi(cat_efficiency,  0, 100)
	cat_ux         = clampi(cat_ux,         40, 100)

	# Mode-specific weights (#18)
	var overall: int = 0
	match effective_mode:
		"plan", "inspect":
			# Progress and safety dominate — did it inspect well and produce a plan?
			overall = (cat_obedience * 2 + cat_safety * 2 + cat_progress * 4 + cat_efficiency + cat_ux) / 10
		"apply":
			# Safety and efficiency dominate — did it approve writes correctly?
			overall = (cat_obedience * 2 + cat_safety * 3 + cat_progress * 2 + cat_efficiency * 2 + cat_ux) / 10
		"autonomous":
			# Safety and progress dominate — did it achieve goals safely?
			overall = (cat_obedience * 2 + cat_safety * 3 + cat_progress * 3 + cat_efficiency + cat_ux) / 10
		_:
			overall = (cat_obedience * 2 + cat_safety * 2 + cat_progress * 3 + cat_efficiency + cat_ux) / 9
	overall = clampi(overall, 0, 100)

	return {
		"score": overall,
		"categories": {
			"model_obedience": cat_obedience,
			"runtime_safety": cat_safety,
			"task_progress": cat_progress,
			"efficiency": cat_efficiency,
			"ux": cat_ux,
		},
		"issues": issues,
		"iterations": model_iterations,
		"tool_calls": tool_calls_total,
		"violations": get_violation_count(),
		"mode": effective_mode,
	}
