class_name AutonomousController
extends Node

## Owns all "no-user-input" session logic that used to live inside BotPanel:
##   - periodic idle-timeout sweep (autonomous_enabled bots)
##   - cost-guard skip
##   - post-session reflection trigger
##   - inter-bot message delivery (MessageBus → panel)
##
## Designed as a *peer* of BotPanel, not a child. Main attaches it and calls
## set_bot_panel(panel). The panel remains a pure view.

const IDLE_CHECK_INTERVAL := 10.0
const REFLECTION_DELAY := 2.0
const DEFAULT_MAX_AUTO_COST := 0.05

var _check_timer: float = 0.0
var _bot_panel: BotPanel = null
var _reflection_pending: Dictionary = {}  # bot_id -> seconds remaining
var _resume_checked: bool = false         # one-shot interrupted-session recovery

# Recently-fired bot_id, prevents re-firing autonomous trigger during one idle window
var _last_triggered_at: Dictionary = {}   # bot_id -> unix_ts

func set_bot_panel(panel: BotPanel) -> void:
	if _bot_panel != null and _bot_panel.session_finished.is_connected(_on_session_finished):
		_bot_panel.session_finished.disconnect(_on_session_finished)
	_bot_panel = panel
	if _bot_panel != null:
		_bot_panel.session_finished.connect(_on_session_finished)

func _process(delta: float) -> void:
	if _bot_panel == null:
		return

	# One-shot recovery: if a session was cut off by a hot-reload or crash,
	# resume it as soon as the bots are registered.
	if not _resume_checked and not GameManager.bots.is_empty():
		_resume_checked = true
		_try_resume_interrupted_session()

	# Reflection countdown
	for bid: String in _reflection_pending.keys():
		var remaining: float = _reflection_pending[bid] as float
		remaining -= delta
		if remaining <= 0.0:
			_reflection_pending.erase(bid)
			_fire_reflection(bid)
		else:
			_reflection_pending[bid] = remaining

	# Inter-bot message delivery for currently-open panel
	_process_queued_messages()

	# Idle-timeout sweep
	_check_timer += delta
	if _check_timer >= IDLE_CHECK_INTERVAL:
		_check_timer = 0.0
		if not _bot_panel.is_busy():
			_check_autonomous_triggers()

## Scan all bots for a recovery checkpoint left by an interrupted session
## (hot-reload or crash) and resume the first one found.
func _try_resume_interrupted_session() -> void:
	if _bot_panel.is_busy():
		return
	var controller := _bot_panel.get_controller()
	var executor := controller.get_executor()
	for w: Dictionary in GameData.workers:
		var bid: String = w.get("name", "")
		if bid.is_empty() or not GameManager.bots.has(bid):
			continue
		var folder: String = executor.get_folder_path(bid)
		if folder.is_empty():
			continue
		var path := folder.path_join(".codebots").path_join("bots").path_join(bid) \
			.path_join("session_state.json")
		if FileAccess.file_exists(path):
			GameManager.push_log("AutonomousController: resuming interrupted session for " + bid)
			_bot_panel.show_bot(GameManager.bots[bid])
			controller.resume_session(bid)
			return
	# Nothing to resume — clear any 'working' flag left stuck by a prior crash.
	GameManager.agent_working = false

func _process_queued_messages() -> void:
	# Delegate to panel only when it is the active view for the recipient.
	if _bot_panel.current_bot().is_empty():
		return
	var msgs := MessageBus.get_queued(_bot_panel.current_bot())
	if msgs.is_empty():
		return
	# BotPanel already drains its own queue in _process_queued_messages() on bot open.
	# We refresh it here so messages arriving while the panel is open are picked up promptly.
	_bot_panel._process_queued_messages()

func _on_session_finished(bot_id: String, _score: Dictionary) -> void:
	if _bot_panel == null:
		return
	var executor := _bot_panel.get_controller().get_executor()
	if executor.is_reflection_enabled(bot_id):
		_reflection_pending[bot_id] = REFLECTION_DELAY

func _fire_reflection(bot_id: String) -> void:
	if _bot_panel == null or _bot_panel.is_busy():
		# Re-queue: retry on next process tick
		_reflection_pending[bot_id] = 0.5
		return
	# Make sure the panel is showing this bot before sending a reflection prompt
	if _bot_panel.current_bot() != bot_id and GameManager.bots.has(bot_id):
		_bot_panel.show_bot(GameManager.bots[bot_id])
	_bot_panel.send_prompt(
		"(autonomous reflection) Briefly reflect on your last completed task. " +
		"Call write_bot_note with 2-3 sentences: what you accomplished, what worked, one improvement for next time."
	)

func _check_autonomous_triggers() -> void:
	var now := Time.get_unix_time_from_system()
	var best_bot := ""
	var best_overdue := 0.0
	for w: Dictionary in GameData.workers:
		var bid: String = w.get("name", "")
		if bid.is_empty() or not w.get("autonomous_enabled", false):
			continue
		var timeout_mins: int = w.get("idle_timeout_minutes", 0)
		if timeout_mins <= 0 or not GameManager.bots.has(bid):
			continue
		var state: int = GameManager.bots[bid].get("state", 0)
		if state != GameManager.BotState.IDLE:
			continue
		var last: float = GameManager.last_activity.get(bid, 0.0)
		if last <= 0.0:
			continue
		# Don't re-fire within the same idle window
		var last_fired: float = _last_triggered_at.get(bid, 0.0)
		if now - last_fired < float(timeout_mins) * 60.0:
			continue
		var elapsed := now - last
		var overdue := elapsed - float(timeout_mins) * 60.0
		if overdue > best_overdue:
			best_overdue = overdue
			best_bot = bid

	if best_bot.is_empty():
		return

	# Cost guard
	var max_auto_cost := DEFAULT_MAX_AUTO_COST
	for wdata: Dictionary in GameData.workers:
		if wdata.get("name", "") == best_bot:
			var mc_raw: Variant = wdata.get("max_auto_cost", DEFAULT_MAX_AUTO_COST)
			if mc_raw is float:
				max_auto_cost = mc_raw as float
			elif mc_raw is int:
				max_auto_cost = float(mc_raw as int)
			break
	if GameManager.get_session_cost(best_bot) >= max_auto_cost:
		GameManager.push_log("AutonomyCheck: " + best_bot + " over cost limit ($" +
			"%.4f" % GameManager.get_session_cost(best_bot) + " / $" +
			"%.2f" % max_auto_cost + "/hr), skipping trigger")
		return

	# Bring panel to the bot and fire the autonomous goal prompt
	if _bot_panel.current_bot() != best_bot and GameManager.bots.has(best_bot):
		_bot_panel.show_bot(GameManager.bots[best_bot])
	_last_triggered_at[best_bot] = now
	GameManager.push_log("AutonomousController: triggering session for " + best_bot)
	_bot_panel.send_prompt(
		"(autonomous) Read your goals with read_goals. Pick the first unchecked item and work on it. " +
		"If no goals exist, call list_directory to survey your project and identify one concrete improvement. " +
		"Use write_bot_note when done."
	)
