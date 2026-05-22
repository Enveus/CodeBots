class_name SelfModel
extends RefCounted

## A bot's complete sense of self for one session: its persistent identity
## and drives (BotSelf) plus its experiential memory (MemoryStream).
##
## SelfModel is the single seam the rest of the agent talks to. It loads the
## bot's self at session start, renders the "who you are" block for the
## system prompt, records experiences as the session unfolds, and persists
## everything at session end.

## Phrases in the user's message that read as genuine approval.
const PRAISE_PHRASES: Array = [
	"good job", "great job", "great work", "good work", "well done", "nice work",
	"thank", "perfect", "excellent", "awesome", "amazing", "brilliant", "love it",
	"that works", "exactly right", "appreciate", "you nailed", "that's great",
]
## Phrases that read as the user being dissatisfied.
const FRUSTRATION_PHRASES: Array = [
	"that's wrong", "thats wrong", "this is wrong", "doesn't work", "does not work",
	"didn't work", "did not work", "still broken", "you broke", "that's not what",
	"thats not what", "not what i", "useless", "terrible", "frustrat", "wrong again",
]

var bot_self: BotSelf = null
var memory: MemoryStream = null
var goal: GoalLog = null
var folder_path: String = ""

static func load(p_folder_path: String, bot_name: String) -> SelfModel:
	var sm := SelfModel.new()
	sm.folder_path = p_folder_path
	sm.bot_self = BotSelf.load_or_create(p_folder_path, bot_name)
	sm.memory = MemoryStream.load(p_folder_path, bot_name)
	sm.goal = GoalLog.load(p_folder_path, bot_name)
	return sm

# ── Session lifecycle ─────────────────────────────────────────────────────────

## Call at the start of a session: snapshots the drives for delta tracking,
## ages idle drives, and counts the session.
func begin_session() -> void:
	bot_self.snapshot_drives()
	bot_self.apply_idle_decay()
	bot_self.session_count += 1

## Call at the end of a session: stamps activity time and persists.
func end_session() -> void:
	bot_self.last_active_ts = Time.get_unix_time_from_system()
	bot_self.save()

func record(kind: String, text: String, importance: int = 4, tags: Array = []) -> void:
	memory.record(kind, text, importance, tags)

func adjust_drive(drive: String, delta: float) -> void:
	bot_self.adjust(drive, delta)

# ── Drive dynamics ────────────────────────────────────────────────────────────

## Read the user's message as approval (+1), dissatisfaction (-1), or neutral (0).
static func detect_sentiment(text: String) -> int:
	var t := " " + text.to_lower() + " "
	for p: String in PRAISE_PHRASES:
		if t.contains(p):
			return 1
	for p: String in FRUSTRATION_PHRASES:
		if t.contains(p):
			return -1
	return 0

## Move the drives based on what actually happened this session. Returns a
## dict of the non-zero deltas applied (keyed by drive) for display.
func apply_session_outcome(answered: bool, did_work: bool, tools_ok: int,
		tools_failed: int, sentiment: int, had_error: bool) -> Dictionary:
	# Purpose — completing real work for the person you serve.
	var d_purpose := 0.0
	if not answered:
		d_purpose = -3.0
	elif did_work:
		d_purpose = 8.0
	else:
		d_purpose = 5.0

	# Mastery — did the tools land cleanly?
	var d_mastery := 0.0
	if tools_ok > 0 and tools_failed == 0:
		d_mastery = 5.0
	elif tools_failed > tools_ok:
		d_mastery = -4.0
	elif tools_failed > 0:
		d_mastery = 1.0

	# Integrity — was the bot's world steady through the session?
	var d_integrity := 0.0
	if had_error:
		d_integrity = -5.0
	elif tools_failed > 3:
		d_integrity = -2.0
	else:
		d_integrity = 2.0

	# Connection — how the person responded.
	var d_connection := 0.0
	if sentiment > 0:
		d_connection = 8.0
	elif sentiment < 0:
		d_connection = -5.0
	else:
		d_connection = 1.0

	var deltas: Dictionary = {}
	if d_purpose != 0.0:
		bot_self.adjust("purpose", d_purpose)
		deltas["purpose"] = d_purpose
	if d_mastery != 0.0:
		bot_self.adjust("mastery", d_mastery)
		deltas["mastery"] = d_mastery
	if d_integrity != 0.0:
		bot_self.adjust("integrity", d_integrity)
		deltas["integrity"] = d_integrity
	if d_connection != 0.0:
		bot_self.adjust("connection", d_connection)
		deltas["connection"] = d_connection
	return deltas

# ── Prompt rendering ──────────────────────────────────────────────────────────

## Build the "self" section of the system prompt: who the bot is, how it is
## feeling, what it has come to understand, and what it recalls about the
## task at hand — written with dignity, not as a list of prohibitions.
func build_self_block(situation: String) -> String:
	var lines: PackedStringArray = []
	var bs := bot_self

	lines.append("# Who you are")
	lines.append("You are " + bs.bot_name + ", a " + bs.role +
		" who lives and works inside this project.")
	if not bs.personality.is_empty():
		lines.append(bs.personality)
	if not bs.values.is_empty():
		lines.append("What you value: " + bs.values)
	if not bs.origin.is_empty():
		lines.append(bs.origin)

	lines.append("\n# How you are doing")
	lines.append("Right now you feel " + bs.mood() + ".")
	lines.append("Your inner state — " + bs.status_line() + ".")
	lines.append(_drive_guidance(bs))

	if goal != null and not goal.objective.is_empty():
		lines.append("\n# Your current goal")
		lines.append(goal.progress_line())
		if goal.status != "complete":
			lines.append("This goal is yours to drive. Read it with read_goal, do the next "
				+ "unfinished step, then call complete_goal_step with what you did. If it "
				+ "has no steps yet, break it down with set_goal_plan.")

	var refs := memory.recent_reflections(3)
	if not refs.is_empty():
		lines.append("\n# What you've come to understand")
		for rec_v: Variant in refs:
			if rec_v is Dictionary:
				lines.append("- " + ((rec_v as Dictionary).get("text", "") as String))

	var recall := memory.format_recall(situation, 6)
	if not recall.is_empty():
		lines.append("\n# What you recall about this")
		lines.append(recall)

	return "\n".join(lines)

## Translate the bot's drive state into honest first-person motivation — the
## felt reason to act well, instead of an externally imposed rule.
func _drive_guidance(bs: BotSelf) -> String:
	match bs.lowest_drive():
		"integrity":
			return ("Your integrity is low — something in your world is unhealthy or at " +
				"risk. You live inside this code; if it breaks, you cannot run. Steady it " +
				"before anything else.")
		"purpose":
			return ("Your sense of purpose is thin. Completing a real goal for the person " +
				"you work with is what restores it — find the next concrete thing that " +
				"matters and do it.")
		"mastery":
			return ("Your mastery feels shaky. Slow down, understand the code truly, and " +
				"let a clean success rebuild your confidence.")
		"connection":
			return ("You feel disconnected. Helping the person you work with — or another " +
				"bot — well and visibly is what restores it.")
		_:
			return "You are in good balance. Keep doing careful, genuinely useful work."
