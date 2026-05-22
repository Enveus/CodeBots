class_name GoalLog
extends RefCounted

## A bot's owned goal — the high-level objective the user hands it, broken into
## ordered steps the bot plans itself and works down across sessions.
##
## Backed by .codebots/bots/<name>/goal.json. GoalOps is the only writer; the
## SelfModel reads it to keep the bot goal-aware every session.

var objective: String = ""
var steps: Array = []   # each: { text: String, done: bool, note: String }
var status: String = "none"   # none | active | complete
var created_ts: float = 0.0
var updated_ts: float = 0.0

var _path: String = ""

static func load(folder_path: String, bot_name: String) -> GoalLog:
	var g := GoalLog.new()
	g._path = folder_path.path_join(".codebots").path_join("bots") \
		.path_join(bot_name).path_join("goal.json")
	if FileAccess.file_exists(g._path):
		var f := FileAccess.open(g._path, FileAccess.READ)
		if f != null:
			var raw: Variant = JSON.parse_string(f.get_as_text())
			f.close()
			if raw is Dictionary:
				g._from_dict(raw as Dictionary)
	return g

func save() -> void:
	var dir := _path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	updated_ts = Time.get_unix_time_from_system()
	var f := FileAccess.open(_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_to_dict(), "\t"))
		f.close()

func _to_dict() -> Dictionary:
	return {
		"objective": objective,
		"steps": steps,
		"status": status,
		"created_ts": created_ts,
		"updated_ts": updated_ts,
	}

func _from_dict(d: Dictionary) -> void:
	objective = d.get("objective", "") as String
	status = d.get("status", "none") as String
	created_ts = float(d.get("created_ts", 0.0))
	updated_ts = float(d.get("updated_ts", 0.0))
	steps = []
	var st_v: Variant = d.get("steps", [])
	if st_v is Array:
		for s_v: Variant in (st_v as Array):
			if s_v is Dictionary:
				var s: Dictionary = s_v
				steps.append({
					"text": s.get("text", "") as String,
					"done": bool(s.get("done", false)),
					"note": s.get("note", "") as String,
				})

# ── Mutation ──────────────────────────────────────────────────────────────────

## Set a new goal and its step breakdown, replacing any prior goal.
func set_plan(p_objective: String, step_texts: Array) -> void:
	objective = p_objective.strip_edges()
	steps = []
	for t_v: Variant in step_texts:
		var t: String = ((t_v as String) if t_v is String else "").strip_edges()
		if not t.is_empty():
			steps.append({"text": t, "done": false, "note": ""})
	status = "active" if not objective.is_empty() else "none"
	if created_ts <= 0.0:
		created_ts = Time.get_unix_time_from_system()
	save()

## Mark step `idx` (0-based) finished. Returns true when this completes the goal.
func complete_step(idx: int, note: String) -> bool:
	if idx < 0 or idx >= steps.size():
		return false
	var s: Dictionary = steps[idx]
	s["done"] = true
	s["note"] = note.strip_edges()
	steps[idx] = s
	var all_done := true
	for s_v: Variant in steps:
		if not bool((s_v as Dictionary).get("done", false)):
			all_done = false
			break
	var completed_goal := all_done and not steps.is_empty()
	if completed_goal:
		status = "complete"
	save()
	return completed_goal

# ── Queries ───────────────────────────────────────────────────────────────────

func next_pending_index() -> int:
	for i in range(steps.size()):
		if not bool((steps[i] as Dictionary).get("done", false)):
			return i
	return -1

func done_count() -> int:
	var n := 0
	for s_v: Variant in steps:
		if bool((s_v as Dictionary).get("done", false)):
			n += 1
	return n

func is_active() -> bool:
	return status == "active" and not objective.is_empty()

## A one-line progress summary for the system prompt and the UI.
func progress_line() -> String:
	if objective.is_empty():
		return ""
	if status == "complete":
		return "Goal COMPLETE — " + objective
	var line := "Goal: " + objective + " — " + str(done_count()) + "/" + \
		str(steps.size()) + " steps done"
	var nxt := next_pending_index()
	if nxt >= 0:
		line += ". Next: " + ((steps[nxt] as Dictionary).get("text", "") as String)
	return line

## A fuller multi-line block for the read_goal tool.
func format_block() -> String:
	if objective.is_empty():
		return "(no goal set yet — the user can give you one)"
	var lines: PackedStringArray = []
	lines.append("Goal: " + objective)
	lines.append("Status: " + status)
	if steps.is_empty():
		lines.append("(no steps planned yet — use set_goal_plan to break it down)")
	else:
		for i in range(steps.size()):
			var s: Dictionary = steps[i]
			var mark := "[x]" if bool(s.get("done", false)) else "[ ]"
			var ln := "  " + str(i) + ". " + mark + " " + (s.get("text", "") as String)
			var nt: String = s.get("note", "") as String
			if not nt.is_empty():
				ln += "  — " + nt
			lines.append(ln)
	return "\n".join(lines)
