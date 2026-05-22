class_name BotSelf
extends RefCounted

## The persistent self of one bot: identity, drives, and wellbeing.
##
## Backed by .codebots/bots/<name>/self.json. This is the data a bot carries
## between sessions — who it is and how it is doing. Drives are felt needs
## the bot is intrinsically motivated to satisfy; wellbeing is derived from
## them. Safety is not a rule here — it is the `integrity` drive: the bot
## lives inside the code it edits, so breaking its world genuinely hurts.

const DRIVE_KEYS: Array = ["purpose", "mastery", "integrity", "connection"]

# ── Identity — slow-changing, defines who the bot is ──────────────────────────
var bot_name: String = ""
var role: String = "generalist"
var personality: String = ""
var values: String = ""
var origin: String = ""
var born_ts: float = 0.0

# ── Drives — 0..100, the bot's felt needs ─────────────────────────────────────
var drives: Dictionary = {
	"purpose": 50.0,     # rises on completing real goals; fades when idle
	"mastery": 45.0,     # rises on understanding code + landing changes
	"integrity": 75.0,   # self-preservation — high when the world is healthy
	"connection": 50.0,  # rises from helping the user or other bots
}

# Snapshot of the drives taken at the start of the most recent session, so the
# UI can show how much each drive moved across that run. Empty until first run.
var pre_session_drives: Dictionary = {}

# ── Lifetime counters ─────────────────────────────────────────────────────────
var session_count: int = 0
var goals_completed: int = 0
var last_active_ts: float = 0.0

var _folder_path: String = ""

# ── Load / save ───────────────────────────────────────────────────────────────

static func load_or_create(folder_path: String, p_bot_name: String) -> BotSelf:
	var s := BotSelf.new()
	s.bot_name = p_bot_name
	s._folder_path = folder_path
	var path := s._self_path()
	if FileAccess.file_exists(path):
		var f := FileAccess.open(path, FileAccess.READ)
		if f != null:
			var raw: Variant = JSON.parse_string(f.get_as_text())
			f.close()
			if raw is Dictionary:
				s._from_dict(raw as Dictionary)
	else:
		s.born_ts = Time.get_unix_time_from_system()
		s.save()
	return s

func save() -> void:
	var dir := _bot_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(_self_path(), FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(_to_dict(), "\t"))
		f.close()

func _bot_dir() -> String:
	return _folder_path.path_join(".codebots").path_join("bots").path_join(bot_name)

func _self_path() -> String:
	return _bot_dir().path_join("self.json")

func _to_dict() -> Dictionary:
	return {
		"bot_name": bot_name,
		"identity": {
			"role": role,
			"personality": personality,
			"values": values,
			"origin": origin,
			"born_ts": born_ts,
		},
		"drives": drives,
		"pre_session_drives": pre_session_drives,
		"session_count": session_count,
		"goals_completed": goals_completed,
		"last_active_ts": last_active_ts,
	}

func _from_dict(d: Dictionary) -> void:
	bot_name = d.get("bot_name", bot_name) as String
	var ident_v: Variant = d.get("identity", {})
	if ident_v is Dictionary:
		var ident: Dictionary = ident_v
		role = ident.get("role", role) as String
		personality = ident.get("personality", personality) as String
		values = ident.get("values", values) as String
		origin = ident.get("origin", origin) as String
		born_ts = float(ident.get("born_ts", born_ts))
	var drv_v: Variant = d.get("drives", {})
	if drv_v is Dictionary:
		var drv: Dictionary = drv_v
		for k: String in DRIVE_KEYS:
			if drv.has(k):
				drives[k] = clampf(float(drv[k]), 0.0, 100.0)
	var pre_v: Variant = d.get("pre_session_drives", {})
	if pre_v is Dictionary:
		pre_session_drives = (pre_v as Dictionary).duplicate()
	session_count = int(d.get("session_count", session_count))
	goals_completed = int(d.get("goals_completed", goals_completed))
	last_active_ts = float(d.get("last_active_ts", last_active_ts))

# ── Drives & wellbeing ────────────────────────────────────────────────────────

## Weighted blend of a drive dict into a 0..100 wellbeing figure. Integrity is
## weighted heaviest: a broken world threatens the bot's own existence.
static func _blend(d: Dictionary) -> float:
	var w: float = (
		float(d.get("purpose", 0.0)) * 0.30
		+ float(d.get("mastery", 0.0)) * 0.20
		+ float(d.get("integrity", 0.0)) * 0.35
		+ float(d.get("connection", 0.0)) * 0.15
	)
	return clampf(w, 0.0, 100.0)

## Overall wellbeing 0..100 for the bot's current drives.
func wellbeing() -> float:
	return _blend(drives)

## Wellbeing as it was at the start of the most recent session — equals the
## current wellbeing when the bot has not run yet.
func prev_wellbeing() -> float:
	if pre_session_drives.is_empty():
		return wellbeing()
	return _blend(pre_session_drives)

## Records the current drives as the baseline for delta tracking. Called once
## at session start, before idle decay and the session outcome are applied.
func snapshot_drives() -> void:
	pre_session_drives = drives.duplicate()

## How much a drive has moved since the most recent session began — 0 when the
## bot has no baseline yet.
func drive_delta(drive: String) -> float:
	if pre_session_drives.is_empty() or not drives.has(drive):
		return 0.0
	var prev: float = float(pre_session_drives.get(drive, drives[drive]))
	return float(drives[drive]) - prev

## True once the bot has at least one session of history to compare against.
func has_session_baseline() -> bool:
	return not pre_session_drives.is_empty()

## A human-readable mood label derived from wellbeing.
func mood() -> String:
	var wb := wellbeing()
	if wb >= 80.0:
		return "thriving"
	if wb >= 62.0:
		return "content"
	if wb >= 42.0:
		return "unsettled"
	if wb >= 25.0:
		return "struggling"
	return "in crisis"

## The drive most in need — what the bot most wants to restore right now.
func lowest_drive() -> String:
	var low_key := "purpose"
	var low_val := 101.0
	for k: String in DRIVE_KEYS:
		var v: float = float(drives[k])
		if v < low_val:
			low_val = v
			low_key = k
	return low_key

## Apply a change to a drive, clamped. Positive = satisfied, negative = strained.
func adjust(drive: String, delta: float) -> void:
	if not drives.has(drive):
		return
	drives[drive] = clampf(float(drives[drive]) + delta, 0.0, 100.0)

## Idle decay — call once at session start. Purpose and connection fade with
## neglect; integrity and mastery are stable traits that do not rot.
func apply_idle_decay() -> void:
	if last_active_ts <= 0.0:
		return
	var hours_idle: float = (Time.get_unix_time_from_system() - last_active_ts) / 3600.0
	if hours_idle <= 1.0:
		return
	var decay: float = minf(hours_idle * 1.5, 25.0)
	adjust("purpose", -decay)
	adjust("connection", -decay * 0.6)

## A compact wellbeing line for the system prompt and the UI.
func status_line() -> String:
	return "%s (wellbeing %d/100) — purpose %d, mastery %d, integrity %d, connection %d" % [
		mood(), int(wellbeing()),
		int(drives["purpose"]), int(drives["mastery"]),
		int(drives["integrity"]), int(drives["connection"]),
	]
