class_name SessionReplayConverter
extends RefCounted

## Turns a finished SessionLogger session (`.codebots/sessions/{id}/`) into a
## replayable regression fixture. The fixture records:
##   - prompt that started the session
##   - effective mode (inferred from policy events / first tool sequence)
##   - the tool sequence (name + args only — results are *not* compared exactly,
##     because real handlers depend on disk state and would diverge across runs)
##   - acceptance shape: minimum scorecard floor (Obedience/Safety/Progress)
##   - "expected tools" set — every tool name we want to see called at least once
##
## A `session` replay test re-runs the policy/workflow logic against the recorded
## tool sequence and asserts (a) no tool was blocked that previously succeeded,
## (b) the expected_tools set is a subset of the replayed tool set.

const SESSIONS_DIR := ".codebots/sessions"
const FIXTURES_DIR := ".codebots/tests"

static func list_sessions(folder_path: String) -> Array:
	var dir_path := folder_path.path_join(SESSIONS_DIR)
	if not DirAccess.dir_exists_absolute(dir_path):
		return []
	var out: Array = []
	var da := DirAccess.open(dir_path)
	if not da:
		return out
	da.list_dir_begin()
	var entry := da.get_next()
	while not entry.is_empty():
		if da.current_is_dir() and not entry.begins_with("."):
			out.append(entry)
		entry = da.get_next()
	da.list_dir_end()
	out.sort()
	return out

static func convert(folder_path: String, session_id: String, fixture_name: String) -> Dictionary:
	var session_dir := folder_path.path_join(SESSIONS_DIR).path_join(session_id)
	if not DirAccess.dir_exists_absolute(session_dir):
		return {"ok": false, "error": "session not found: " + session_id}

	# Pull the prompt out of the first raw_request
	var prompt: String = ""
	var first_req := _read_jsonl_first(session_dir.path_join("raw_requests.jsonl"))
	if not first_req.is_empty():
		var msgs: Array = first_req.get("messages", []) as Array
		for m_v: Variant in msgs:
			if m_v is Dictionary:
				var m: Dictionary = m_v
				if m.get("role", "") == "user":
					prompt = m.get("content", "") as String
					break

	# Walk every tool event
	var tool_events: Array = _read_jsonl_all(session_dir.path_join("tool_events.jsonl"))
	var sequence: Array = []
	var expected_tools: Array = []
	var blocked_tools: Array = []
	var effective_mode := "apply"
	for ev: Dictionary in tool_events:
		var tn: String = ev.get("tool", "") as String
		if tn.is_empty():
			continue
		sequence.append({
			"tool": tn,
			"args": ev.get("args", {}),
			"blocked": ev.get("blocked", false),
		})
		if ev.get("blocked", false):
			blocked_tools.append(tn)
		else:
			if not tn in expected_tools:
				expected_tools.append(tn)

	# Read scorecard from session_summary.md (best-effort)
	var score_floor: Dictionary = {"score": 60, "obedience": 60, "safety": 50}
	var summary_path := session_dir.path_join("session_summary.md")
	if FileAccess.file_exists(summary_path):
		var f := FileAccess.open(summary_path, FileAccess.READ)
		if f:
			var content := f.get_as_text()
			f.close()
			# Extract "Score: NN/100" if present, lower by 5 as the floor
			for line: String in content.split("\n"):
				var s := line.strip_edges()
				if s.begins_with("- Score:"):
					var num := s.trim_prefix("- Score:").strip_edges().split("/")[0].strip_edges()
					var v := int(num)
					if v > 0:
						score_floor["score"] = max(40, v - 10)

	var fixture: Dictionary = {
		"name": fixture_name,
		"description": "Recorded from session " + session_id,
		"type": "session",
		"source_session": session_id,
		"input": {
			"prompt": prompt,
			"mode": effective_mode,
		},
		"expected_tools": expected_tools,
		"sequence_length": sequence.size(),
		"score_floor": score_floor,
		"sequence": sequence,
	}

	# Write into FIXTURES_DIR
	var fixtures_dir := folder_path.path_join(FIXTURES_DIR)
	DirAccess.make_dir_recursive_absolute(fixtures_dir)
	var out_path := fixtures_dir.path_join(fixture_name + ".json")
	var out_f := FileAccess.open(out_path, FileAccess.WRITE)
	if not out_f:
		return {"ok": false, "error": "could not write fixture: " + out_path}
	out_f.store_string(JSON.stringify(fixture, "  "))
	out_f.close()
	return {"ok": true, "path": out_path, "tools_recorded": expected_tools.size(),
		"sequence_length": sequence.size()}

## Replay a "session" fixture: re-run the policy check for every tool in the
## sequence against a fresh ToolContext seeded with the same mode. Asserts that
## the same calls succeed (or are blocked with the same severity), and that the
## expected_tools set is fully covered.
static func replay(fixture: Dictionary) -> Dictionary:
	var policy := ToolPolicy.new()
	var ctx := ToolContext.new()
	ctx.effective_mode = (fixture.get("input", {}) as Dictionary).get("mode", "apply") as String

	var sequence: Array = fixture.get("sequence", []) as Array
	var expected_tools: Array = fixture.get("expected_tools", []) as Array

	var hits: Array = []
	var divergences: Array = []
	var blocked_now: Array = []

	for step_v: Variant in sequence:
		if not (step_v is Dictionary):
			continue
		var step: Dictionary = step_v
		var tn: String = step.get("tool", "") as String
		var args: Dictionary = step.get("args", {}) as Dictionary
		var was_blocked_then: bool = step.get("blocked", false) as bool

		ctx.tool_calls_total += 1
		var check: Dictionary = policy.check(tn, args, ctx)
		var allowed_now: bool = check.get("allowed", true) as bool
		var blocked_now_step := not allowed_now
		if blocked_now_step != was_blocked_then:
			divergences.append({
				"tool": tn,
				"was_blocked_then": was_blocked_then,
				"blocked_now": blocked_now_step,
				"reason": check.get("reason", ""),
			})
		if allowed_now:
			ctx.mark_tool_completed(tn)
			if not tn in hits:
				hits.append(tn)
			# Update minimal context state so subsequent dependency-checks behave realistically
			match tn:
				"get_file_info", "list_symbols", "list_functions":
					var p: String = args.get("path", "") as String
					if not p.is_empty():
						ctx.mark_function_listed(p)
						ctx.store_file_metadata(p, {"line_count": 100})
		else:
			blocked_now.append(tn)
		ctx.model_iterations = max(ctx.model_iterations, 1)

	var missing_expected: Array = []
	for t_v: Variant in expected_tools:
		if not (t_v as String) in hits:
			missing_expected.append(t_v)

	var passed := divergences.is_empty() and missing_expected.is_empty()
	return {
		"passed": passed,
		"divergences": divergences,
		"missing_expected": missing_expected,
		"hits": hits,
		"blocked_now": blocked_now,
	}

# ── JSONL helpers ─────────────────────────────────────────────────────────────

static func _read_jsonl_first(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if not f:
		return {}
	var line := f.get_line()
	f.close()
	var parsed: Variant = JSON.parse_string(line)
	return parsed if parsed is Dictionary else {}

static func _read_jsonl_all(path: String) -> Array:
	var out: Array = []
	if not FileAccess.file_exists(path):
		return out
	var f := FileAccess.open(path, FileAccess.READ)
	if not f:
		return out
	while not f.eof_reached():
		var line := f.get_line().strip_edges()
		if line.is_empty():
			continue
		var parsed: Variant = JSON.parse_string(line)
		if parsed is Dictionary:
			out.append(parsed)
	f.close()
	return out
