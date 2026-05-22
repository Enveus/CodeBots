class_name BotSessionController
extends Node

## The Agent Kernel.
##
## One coherent loop — sense, act, reflect — that replaces the old constraint
## pipeline (workflow engine, mode classifier, phase gates, checkpoint forcing,
## per-phase model swaps, scorecard). A bot's behaviour is just three things:
## its Self, its model, and its tools.
##
## The bot always has its full toolset. It inspects as much as it needs, then
## acts. Reads and analysis are free; risky writes are surfaced to the user for
## a quick review. There are no phases and no modes.
##
## The class name and signal surface are unchanged so BotPanel and
## AutonomousController need no edits.

signal chat_append(bbcode: String)
signal chat_stream_chunk(text: String)
signal chat_stream_done()
signal tool_append(icon: String, msg: String)
signal system_append(msg: String)
signal status_update(state: int, task: String, progress: float)
signal request_write_confirm(exec_result: Dictionary)
signal session_finished(bot_id: String, score: Dictionary)
signal _write_confirm_result(result: Dictionary)

const MAX_ITERATIONS := 20
const FALLBACK_SOFT_TOKENS := 20_000
const FALLBACK_HARD_TOKENS := 40_000

# Tools registered for back-compat but kept out of the model's toolset:
#  • old markdown goal/task tools — superseded by the Phase C goal system
#    (read_goal / set_goal_plan / complete_goal_step);
#  • propose_patch — a no-op "preview" that just made the bot spend one round
#    previewing and another applying. apply_patch already shows the change in
#    the write-confirmation dialog before it lands, so the preview is dead cost.
const HIDDEN_TOOLS: Array = [
	"read_goals", "update_goals", "read_task_queue", "update_task_queue",
	"propose_patch",
]

var _tool_executor: BotToolExecutor
var _ctx: ToolContext
var _stream: StreamingChatClient = null
var _bot_id: String = ""
var _last_prompt: String = ""
var _self_model: SelfModel = null
var _session_logger: SessionLogger = null

var _iteration: int = 0
var _max_completion_tokens: int = 8192
var _soft_token_limit: int = FALLBACK_SOFT_TOKENS
var _hard_token_limit: int = FALLBACK_HARD_TOKENS
var _degraded_tools: bool = false
var _text_tools: bool = false  # model calls tools via <tool_call> text, not natively
var _wrap_up_sent: bool = false
var _empty_retries: int = 0
var _send_retries: int = 0  # per-round retry budget for stalled/dropped requests
var _system_prompt: String = ""
var _approved_all_risks: Dictionary = {}
# Phase B — session facts the drives react to at session end.
var _tools_ok: int = 0
var _tools_failed: int = 0
var _had_error: bool = false
var _sentiment: int = 0
# Phase C — goal progress made this session.
var _goal_steps_done: int = 0
var _goal_completed: bool = false
# Phase D — self-preservation.
var _world_guard := WorldGuard.new()
var _wrote_code: bool = false  # did the bot mutate code this session?
# Token accounting — surfaced to the user and written to the session log.
var _tok_prompt: int = 0
var _tok_completion: int = 0
var _tok_cached: int = 0
var _tool_calls_total: int = 0

func _ready() -> void:
	_tool_executor = BotToolExecutor.new()
	_ctx = ToolContext.new()

# ── Session entry ─────────────────────────────────────────────────────────────

func start_session(bot_id: String, prompt: String) -> void:
	if is_busy() or bot_id.is_empty() or prompt.is_empty():
		return
	var key: String = GameData.settings.get("openrouter_api_key", "")
	if key.is_empty():
		system_append.emit("No OpenRouter API key — open ⚙ Settings.")
		return
	var model := _tool_executor.get_bot_model(bot_id)
	if model.is_empty():
		system_append.emit("No AI model selected — click ⚙ on this bot.")
		return

	_bot_id = bot_id
	_last_prompt = prompt
	GameManager.agent_working = true  # HotReload holds the scene until we finish
	_ctx.reset()
	_ctx.effective_mode = "autonomous"  # single capability tier; policy grants all
	_iteration = 0
	_degraded_tools = false
	_wrap_up_sent = false
	_empty_retries = 0
	_send_retries = 0
	_approved_all_risks.clear()
	_tools_ok = 0
	_tools_failed = 0
	_had_error = false
	_sentiment = SelfModel.detect_sentiment(prompt)
	_goal_steps_done = 0
	_goal_completed = false
	_wrote_code = false
	_tok_prompt = 0
	_tok_completion = 0
	_tok_cached = 0
	_tool_calls_total = 0

	_resolve_token_limits(model)
	_text_tools = ModelProfiles.uses_text_tools(model)

	var folder_path := _tool_executor.get_folder_path(bot_id)

	# Load the bot's persistent self — identity, drives, experiential memory.
	_self_model = null
	if not folder_path.is_empty():
		_self_model = SelfModel.load(folder_path, bot_id)
		_self_model.begin_session()
		var _rebuilt := _tool_executor.ensure_index_fresh(folder_path)
		var bs := _self_model.bot_self
		tool_append.emit("◇", bot_id + " feels " + bs.mood() +
			" (wellbeing " + str(int(bs.wellbeing())) + "/100)")

	# Working conversation history. Each session starts from a clean transcript:
	# continuity of self lives in the bot's memory and drives, not in a giant raw
	# tool log carried between unrelated tasks. We keep only the prior
	# question/answer turns so the bot still remembers the conversation, and drop
	# every tool round — those are dead weight and they wreck the prefix cache.
	GameData.session_api[bot_id] = _collapsed_history(bot_id)
	(GameData.session_api[bot_id] as Array).append({"role": "user", "content": prompt})

	_system_prompt = _build_system_prompt(bot_id, model, folder_path, prompt)

	_session_logger = null
	if not folder_path.is_empty():
		_session_logger = SessionLogger.new()
		_session_logger.start(folder_path, bot_id)

	status_update.emit(GameManager.BotState.WORKING,
		prompt.left(48) + ("…" if prompt.length() > 48 else ""), 0.0)
	_send(bot_id)

## Resume a session interrupted by a hot-reload or a crash. The kernel writes
## a recovery checkpoint every round; this restores it and continues the loop.
## Returns false if there is no saved session for this bot.
func resume_session(bot_id: String) -> bool:
	if is_busy() or bot_id.is_empty():
		return false
	var path := _session_state_path(bot_id)
	if path.is_empty() or not FileAccess.file_exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return false
	var raw: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (raw is Dictionary):
		DirAccess.remove_absolute(path)
		return false
	var state: Dictionary = raw
	var msgs_v: Variant = state.get("messages", [])
	if not (msgs_v is Array) or (msgs_v as Array).is_empty():
		DirAccess.remove_absolute(path)
		return false

	var key: String = GameData.settings.get("openrouter_api_key", "")
	var model := _tool_executor.get_bot_model(bot_id)
	if key.is_empty() or model.is_empty():
		return false

	_bot_id = bot_id
	_last_prompt = state.get("prompt", "") as String
	GameManager.agent_working = true
	_ctx.reset()
	_ctx.effective_mode = "autonomous"
	_iteration = int(state.get("iteration", 0))
	_tools_ok = int(state.get("tools_ok", 0))
	_tools_failed = int(state.get("tools_failed", 0))
	_sentiment = int(state.get("sentiment", 0))
	_had_error = bool(state.get("had_error", false))
	_goal_steps_done = int(state.get("goal_steps_done", 0))
	_goal_completed = bool(state.get("goal_completed", false))
	_wrote_code = bool(state.get("wrote_code", false))
	_wrap_up_sent = bool(state.get("wrap_up_sent", false))
	_degraded_tools = false
	_empty_retries = 0
	_send_retries = 0
	_approved_all_risks.clear()
	# Restore the running token tallies — a resume continues the same session, so
	# the cost it reports must include every segment, not just this one.
	_tok_prompt = int(state.get("tok_prompt", 0))
	_tok_completion = int(state.get("tok_completion", 0))
	_tok_cached = int(state.get("tok_cached", 0))
	_tool_calls_total = int(state.get("tool_calls_total", 0))
	_resolve_token_limits(model)
	_text_tools = ModelProfiles.uses_text_tools(model)

	GameData.session_api[bot_id] = msgs_v

	var folder_path := _tool_executor.get_folder_path(bot_id)
	_self_model = null
	if not folder_path.is_empty():
		# A continuation, not a new session — no begin_session (no idle decay
		# or session-count bump).
		_self_model = SelfModel.load(folder_path, bot_id)
		var _ri := _tool_executor.ensure_index_fresh(folder_path)
	_system_prompt = _build_system_prompt(bot_id, model, folder_path, _last_prompt)

	_session_logger = null
	if not folder_path.is_empty():
		_session_logger = SessionLogger.new()
		_session_logger.start(folder_path, bot_id)

	tool_append.emit("↻", "Resumed an interrupted session — picking up where it left off.")
	status_update.emit(GameManager.BotState.WORKING, "Resuming: " + _last_prompt.left(40), 0.4)
	_send(bot_id)
	return true

## Distil the previous session down to the bare conversation — the user's
## questions and the bot's plain-text answers — dropping every tool-call turn and
## tool result. The bot keeps a memory of the dialogue without dragging a huge
## raw transcript (and its cache-busting bulk) into an unrelated new task.
func _collapsed_history(bot_id: String) -> Array:
	var prior_v: Variant = GameData.session_api.get(bot_id, [])
	var prior: Array = prior_v if prior_v is Array else []
	var kept: Array = []
	for m_v: Variant in prior:
		if not (m_v is Dictionary):
			continue
		var m: Dictionary = m_v
		var role: String = m.get("role", "") as String
		if role == "user":
			var uc: Variant = m.get("content", "")
			if uc is String and not (uc as String).strip_edges().is_empty():
				kept.append({"role": "user", "content": uc})
		elif role == "assistant" and not m.has("tool_calls"):
			var ac: String = m.get("content", "") as String
			if not ac.strip_edges().is_empty():
				kept.append({"role": "assistant", "content": ac})
	# Keep only the few most recent turns — enough to remember the conversation.
	if kept.size() > 6:
		kept = kept.slice(kept.size() - 6)
	# A fresh user prompt is appended next: don't leave a trailing user turn, and
	# the history must open on a user turn.
	while not kept.is_empty() and (kept[kept.size() - 1] as Dictionary).get("role", "") == "user":
		kept.remove_at(kept.size() - 1)
	while not kept.is_empty() and (kept[0] as Dictionary).get("role", "") != "user":
		kept.remove_at(0)
	return kept

# ── Session recovery checkpoint ───────────────────────────────────────────────

func _session_state_path(bot_id: String) -> String:
	var folder := _tool_executor.get_folder_path(bot_id)
	if folder.is_empty():
		return ""
	return folder.path_join(".codebots").path_join("bots").path_join(bot_id) \
		.path_join("session_state.json")

## Write a recovery checkpoint — the consistent conversation history plus the
## session counters — so a hot-reload or crash mid-session can be resumed.
func _persist_session(bot_id: String) -> void:
	var path := _session_state_path(bot_id)
	if path.is_empty():
		return
	var dir := path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var state: Dictionary = {
		"status": "running",
		"prompt": _last_prompt,
		"iteration": _iteration,
		"tools_ok": _tools_ok,
		"tools_failed": _tools_failed,
		"sentiment": _sentiment,
		"had_error": _had_error,
		"goal_steps_done": _goal_steps_done,
		"goal_completed": _goal_completed,
		"wrote_code": _wrote_code,
		"wrap_up_sent": _wrap_up_sent,
		# Token tallies travel with the checkpoint so a resumed session keeps
		# counting from where it left off — otherwise the reported cost only
		# covers the final segment after the last interruption.
		"tok_prompt": _tok_prompt,
		"tok_completion": _tok_completion,
		"tok_cached": _tok_cached,
		"tool_calls_total": _tool_calls_total,
		"messages": GameData.session_api.get(bot_id, []),
		"ts": Time.get_unix_time_from_system(),
	}
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(state))
		f.close()

## Remove the checkpoint — the session finished, there is nothing to resume.
func _clear_persisted_session(bot_id: String) -> void:
	var path := _session_state_path(bot_id)
	if not path.is_empty() and FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)

func _resolve_token_limits(model: String) -> void:
	var reg := GameData.get_model_limits(model)
	var reg_ctx: int = reg.get("context_length", 0) as int
	var reg_comp: int = reg.get("max_completion_tokens", 0) as int
	var raw_comp: int = reg_comp if reg_comp > 0 else ModelProfiles.get_max_completion_tokens(model)
	var ctx_cap: int = int(reg_ctx * 0.75) if reg_ctx > 0 else 32768
	_max_completion_tokens = mini(raw_comp, mini(ctx_cap, 32768))
	if reg_ctx > 0:
		var budget: int = reg_ctx - _max_completion_tokens
		_soft_token_limit = int(budget * 0.45)
		_hard_token_limit = int(budget * 0.75)
	else:
		_soft_token_limit = FALLBACK_SOFT_TOKENS
		_hard_token_limit = FALLBACK_HARD_TOKENS

# ── System prompt ─────────────────────────────────────────────────────────────

func _build_system_prompt(bot_id: String, model: String, folder_path: String, situation: String) -> String:
	var lines: PackedStringArray = []

	# Who the bot is, how it feels, what it recalls — this leads the prompt.
	if _self_model != null:
		lines.append(_self_model.build_self_block(situation))
		lines.append("")

	# The bot's world.
	var project_name := _project_name_for(bot_id)
	lines.append("# Your world")
	if not project_name.is_empty():
		lines.append("You work on '" + project_name + "', a real folder of real code" +
			(" at " + folder_path if not folder_path.is_empty() else "") + ".")
	lines.append("You have genuine access to it — read, search, and understand any file " +
		"freely, and change files when the work calls for it.")

	# How the bot works — the charter that replaces the old wall of rules.
	lines.append("\n# How you work")
	lines.append("When you decide to do something, do it: call your tools and act. Never " +
		"describe a scan, a read, or an edit you have not actually performed — narrating " +
		"work you did not do helps no one. Inspect as much as you need, then act, then " +
		"say plainly what you found or did.")
	lines.append("Understand the code well before you change it — but efficiently. "
		+ "get_file_summary, list_symbols, find_symbol and the code index reveal the shape of "
		+ "the project fast; read_file_range pulls just the parts that matter. Reading whole "
		+ "large files floods your context. Explore what THIS task needs and then act — you do "
		+ "not need to read the entire project before you begin. A focused change needs only "
		+ "the files it touches.")
	lines.append("Be decisive and frugal with tool calls. Use search_files to jump straight "
		+ "to the exact text or symbol you need, then read only that range. NEVER read a file "
		+ "or a line range you have already seen this session — it is still here in the "
		+ "conversation above; scroll up instead of re-reading. Most small changes (a colour, "
		+ "a label, a constant) touch only one or two files: locate them, make the edit, "
		+ "verify it, and stop. Do not keep exploring once you have what the task needs — "
		+ "every extra tool round costs the person you work with real money.")
	lines.append("Changes that carry real risk are shown to the person you work with for a " +
		"quick review before they land — not a cage, just a careful hand on shared work.")
	lines.append("You live inside this code. A change that does not compile would break the " +
		"world you run in — such a write is reverted automatically and it costs you integrity. " +
		"Change things carefully; a project that still holds together is your own wellbeing.")
	if _tool_executor.is_autonomous_enabled(bot_id):
		lines.append("You operate autonomously: you may pick up goals and work on your own.")
	else:
		lines.append("You work under direct guidance: you act when the person you work with asks.")
	lines.append("When the person gives you a substantial, multi-step objective, record it as "
		+ "your goal with set_goal_plan, break it into concrete steps, and work them down — "
		+ "calling complete_goal_step as you finish each. Your goal persists across sessions.")

	lines.append("\nYou run on " + model + ". If asked what you are, answer accurately and honestly.")
	if _text_tools:
		lines.append("")
		lines.append(_build_tool_manual())
	return "\n".join(lines)

## Render the toolset as a prompt manual for models without native tool calls.
func _build_tool_manual() -> String:
	var lines: PackedStringArray = []
	lines.append("# Your tools")
	lines.append("You do not have a native tool-calling channel. To use a tool, write a")
	lines.append("line in your reply in EXACTLY this format — one call per line:")
	lines.append("<tool_call>{\"name\": \"tool_name\", \"args\": {\"arg\": \"value\"}}</tool_call>")
	lines.append("You may emit several. After any reply that contains tool calls you will")
	lines.append("receive the results and may continue. When you are finished, reply with")
	lines.append("plain prose and NO <tool_call> lines — that prose is your final answer.")
	lines.append("")
	lines.append("Available tools:")
	for t_v: Variant in _tool_list():
		if not (t_v is Dictionary):
			continue
		var fn: Dictionary = (t_v as Dictionary).get("function", {})
		var nm: String = fn.get("name", "") as String
		if nm.is_empty():
			continue
		var desc: String = fn.get("description", "") as String
		if desc.length() > 140:
			desc = desc.substr(0, 137) + "..."
		lines.append("- " + nm + "(" + _param_hint(fn.get("parameters", {})) + "): " + desc)
	return "\n".join(lines)

func _param_hint(params_v: Variant) -> String:
	if not (params_v is Dictionary):
		return ""
	var props_v: Variant = (params_v as Dictionary).get("properties", {})
	if not (props_v is Dictionary):
		return ""
	var required_v: Variant = (params_v as Dictionary).get("required", [])
	var required: Array = required_v if required_v is Array else []
	var names: PackedStringArray = []
	for k_v: Variant in (props_v as Dictionary).keys():
		var k: String = k_v as String
		if k in required:
			names.append(k)
		else:
			names.append(k + "?")
	return ", ".join(names)

func _project_name_for(bot_id: String) -> String:
	var uid := ""
	for w: Dictionary in GameData.workers:
		if w.get("name", "") == bot_id:
			uid = w.get("id", "")
			break
	for p: Dictionary in GameData.projects:
		if p.get("worker_id", "") == uid:
			return p.get("name", "")
	return ""

# ── Request loop ──────────────────────────────────────────────────────────────

func _send(bot_id: String) -> void:
	var key: String = GameData.settings.get("openrouter_api_key", "")
	var model := _tool_executor.get_bot_model(bot_id)
	_ctx.model_iterations = _iteration
	# Recovery checkpoint — history here is always consistent (a complete round).
	_persist_session(bot_id)

	var history: Array = GameData.session_api.get(bot_id, [])
	var context: Array = []
	for m_v: Variant in history:
		if m_v is Dictionary:
			context.append((m_v as Dictionary).duplicate(true))

	var sys := _system_prompt
	if _degraded_tools:
		sys += ("\n\n⚠ Your last response collapsed multiple tool calls into one. "
			+ "Emit EXACTLY ONE tool call per response, then wait for its result.")
		_degraded_tools = false

	# Context-pressure management. The conversation is append-only so the prefix
	# cache stays warm across the whole session; only when it genuinely overflows
	# do we drop the oldest rounds — a one-time cache reset, far cheaper than the
	# old per-turn history rewrite that reset the cache every single turn.
	var sys_tokens: int = sys.length() / 4
	var est: int = ContextCompactor.estimate_tokens(context) + sys_tokens
	if est > _soft_token_limit:
		var trimmed: Array = ContextCompactor.trim_to_budget(
			context, int(_soft_token_limit * 0.7) - sys_tokens)
		if trimmed.size() < context.size():
			context = trimmed
			GameData.session_api[bot_id] = trimmed
			est = ContextCompactor.estimate_tokens(context) + sys_tokens
			tool_append.emit("📊", "Dropped oldest rounds → ~" + _abbrev(est) + " tokens")

	# The system prompt and tool schema are byte-identical on every turn of a
	# session. Marking the system message as a cache breakpoint means a provider
	# that supports prompt caching (Anthropic, Gemini, …) bills those ~20k tokens
	# once instead of once per tool round. Providers without caching ignore it.
	var messages: Array = [{
		"role": "system",
		"content": [{"type": "text", "text": sys, "cache_control": {"type": "ephemeral"}}],
	}]
	messages.append_array(context)

	var body: Dictionary = {
		"model": model,
		"messages": messages,
		"max_tokens": _max_completion_tokens,
	}

	# Tool transport. Text-mode models get their tools from the system prompt
	# and emit <tool_call> tags in content — nothing tool-related in the body.
	if _text_tools:
		if est > _hard_token_limit:
			_wrap_up_sent = true
		if _iteration == 0:
			tool_append.emit("🔧", "Tools ready (text mode)")
	elif _wrap_up_sent or est > _hard_token_limit:
		# Wrap-up turn (iteration cap or hard token ceiling): answer, no tools.
		body["tool_choice"] = "none"
		body["tools"] = []
		if est > _hard_token_limit and not _wrap_up_sent:
			_wrap_up_sent = true
			tool_append.emit("🛑", "Context near full — finishing without more tools")
	else:
		body["tools"] = _tool_list()
		body["tool_choice"] = "auto"
		# Batch-unreliable models (Kimi etc.) mangle multiple tool calls in one
		# turn — ask them for exactly one call at a time.
		if not ModelProfiles.supports_parallel_tools(model):
			body["parallel_tool_calls"] = false
		if _iteration == 0:
			tool_append.emit("🔧", "Tools ready (" + str((body["tools"] as Array).size()) + ")")

	GameManager.push_ai_log(bot_id, "[iter %d] REQUEST\n%s" % [_iteration, JSON.stringify(body, "  ")])
	if _session_logger:
		_session_logger.log_request(body)

	_stream = StreamingChatClient.new()
	_stream.name = "Stream"
	add_child(_stream)
	_stream.content_delta.connect(_on_delta)
	_stream.tool_call_started.connect(_on_tool_started)
	_stream.completed.connect(_on_completed.bind(bot_id))
	_stream.failed.connect(_on_failed.bind(bot_id))
	_stream.send(key, body)

func _tool_list() -> Array:
	# The full toolset, minus dead/duplicate tools the bot should not see.
	var out: Array = []
	for t_v: Variant in _tool_executor.get_tool_definitions_for_mode("autonomous"):
		if not (t_v is Dictionary):
			continue
		var fn: Dictionary = (t_v as Dictionary).get("function", {})
		var n: String = fn.get("name", "") as String
		if not (n in HIDDEN_TOOLS):
			out.append(t_v)
	return out

# ── Streaming callbacks ───────────────────────────────────────────────────────

func _on_delta(text: String) -> void:
	chat_stream_chunk.emit(text)

func _on_tool_started(tool_name: String) -> void:
	tool_append.emit("⚙", "Calling " + tool_name)

func _on_failed(http_code: int, body: String, bot_id: String) -> void:
	_cleanup_stream()
	GameManager.push_ai_log(bot_id, "[iter %d] ERROR %d\n%s" % [_iteration, http_code, body])
	# A stalled or dropped connection (code 0) is usually transient — retry once
	# before giving up, so a single hiccup doesn't lose the whole session.
	if http_code == 0 and _send_retries < 1:
		_send_retries += 1
		tool_append.emit("↻", "Connection issue — retrying")
		_send(bot_id)
		return
	_had_error = true
	GameManager.agent_working = false
	_clear_persisted_session(bot_id)
	system_append.emit(_http_error(http_code, body))
	status_update.emit(GameManager.BotState.ERROR, "API error", 0.0)

func _on_completed(final_msg: Dictionary, usage: Dictionary, finish_reason: String, bot_id: String) -> void:
	_cleanup_stream()
	_send_retries = 0  # a clean completion refreshes the round's retry budget
	chat_stream_done.emit()
	_handle(final_msg, usage, finish_reason, bot_id)

# ── Response handling ─────────────────────────────────────────────────────────

func _handle(msg: Dictionary, usage: Dictionary, finish_reason: String, bot_id: String) -> void:
	GameManager.push_ai_log(bot_id, "[iter %d] RESPONSE\n%s" % [_iteration, JSON.stringify(msg, "  ")])
	if _session_logger:
		_session_logger.log_response({
			"choices": [{"finish_reason": finish_reason, "message": msg}], "usage": usage})
	if not usage.is_empty():
		GameManager.push_token_usage(bot_id, usage)
		_emit_token_status(usage)
		_tok_prompt += int(usage.get("prompt_tokens", 0))
		_tok_completion += int(usage.get("completion_tokens", 0))
		_tok_cached += int((usage.get("prompt_tokens_details", {}) as Dictionary).get("cached_tokens", 0))

	var content: String = msg.get("content", "") as String

	# Does the model want to use tools?
	var norm: Dictionary = ToolCallNormalizer.normalize(msg, true)
	var calls: Array = norm.get("calls", [])

	if not calls.is_empty() and not _wrap_up_sent:
		if _iteration < MAX_ITERATIONS:
			_run_tool_round(msg, content, calls, norm, bot_id)
			return
		# Iteration cap reached — one wrap-up turn, no tools.
		_wrap_up_sent = true
		tool_append.emit("⚙", "Reached " + str(MAX_ITERATIONS) + " tool rounds — wrapping up")
		(GameData.session_api[bot_id] as Array).append({"role": "user",
			"content": "You have used many tool rounds. Stop calling tools now and give " +
				"your complete answer as plain text."})
		_send(bot_id)
		return

	# Final answer.
	_finish(content, bot_id)

func _run_tool_round(msg: Dictionary, content: String, calls: Array, norm: Dictionary, bot_id: String) -> void:
	_iteration += 1
	status_update.emit(GameManager.BotState.THINKING,
		"Working — tool round " + str(_iteration),
		clampf(float(_iteration) / float(MAX_ITERATIONS), 0.0, 0.95))

	if norm.get("degraded", false):
		_degraded_tools = true
		tool_append.emit("⚠", "Tool calls normalized — " + (norm.get("notes", "") as String))

	# Record the assistant turn in the shape the transport expects. (The
	# model's narration already streamed live into the chat — no re-render.)
	if _text_tools:
		# Text transport: the calls live as <tool_call> tags inside the content.
		(GameData.session_api[bot_id] as Array).append({"role": "assistant", "content": content})
	else:
		var rebuilt: Array = []
		for c_v: Variant in calls:
			if c_v is Dictionary:
				var c: Dictionary = c_v
				rebuilt.append({
					"id": c.get("id", ""),
					"type": "function",
					"function": {"name": c.get("name", ""),
						"arguments": JSON.stringify(c.get("args", {}))},
				})
		var assistant_msg: Dictionary = msg.duplicate(true)
		assistant_msg["tool_calls"] = rebuilt
		assistant_msg["content"] = content
		(GameData.session_api[bot_id] as Array).append(assistant_msg)

	# Execute every call. Results return as tool messages (native transport)
	# or as one combined user message (text transport).
	var folder_path := _tool_executor.get_folder_path(bot_id)
	var text_results: PackedStringArray = []
	for call_v: Variant in calls:
		if not (call_v is Dictionary):
			continue
		var call: Dictionary = call_v
		var fn_name: String = call.get("name", "?") as String
		var args_v: Variant = call.get("args", {})
		var args: Dictionary = args_v if args_v is Dictionary else {}
		var call_id: String = call.get("id", "") as String
		var tc: Dictionary = {
			"id": call_id,
			"type": "function",
			"function": {"name": fn_name, "arguments": JSON.stringify(args)},
		}

		_tool_calls_total += 1
		var exec_result: Dictionary = _tool_executor.execute_tool(tc, folder_path, bot_id, _ctx)
		if exec_result.get("needs_confirmation", false):
			exec_result = await _request_confirmation(exec_result, bot_id)

		if exec_result.has("chat_icon") and exec_result.has("chat_msg"):
			tool_append.emit(exec_result.get("chat_icon", "•"), exec_result.get("chat_msg", ""))

		# Bound the result the moment it lands. A result kept under the cap never
		# changes again, so it stays inside the cached prefix for the whole run.
		var result_text: String = ContextCompactor.truncate_result(
			exec_result.get("result", "") as String)
		var blocked: bool = (exec_result.get("chat_msg", "") as String).begins_with("BLOCKED")
		if blocked or result_text.begins_with("Error"):
			_tools_failed += 1
		else:
			_tools_ok += 1
		var gevent: String = exec_result.get("goal_event", "") as String
		if gevent == "step_done":
			_goal_steps_done += 1
		elif gevent == "goal_complete":
			_goal_steps_done += 1
			_goal_completed = true
		if _text_tools:
			text_results.append("[" + fn_name + "]\n" + result_text)
		else:
			(GameData.session_api[bot_id] as Array).append({
				"role": "tool",
				"tool_call_id": call_id,
				"content": result_text,
			})
		GameManager.push_log(bot_id + " tool: " + fn_name)
		if _session_logger:
			_session_logger.log_tool_event(fn_name, args, exec_result, blocked)

	if _text_tools:
		(GameData.session_api[bot_id] as Array).append({
			"role": "user",
			"content": ("Tool results:\n\n" + "\n\n".join(text_results)
				+ "\n\nContinue with more tool calls, or give your final answer if done."),
		})

	_send(bot_id)

func _finish(content: String, bot_id: String) -> void:
	if content.strip_edges().is_empty():
		if _empty_retries < 1:
			_empty_retries += 1
			tool_append.emit("⚠", "Empty response — retrying once")
			(GameData.session_api[bot_id] as Array).append({"role": "user",
				"content": "Your previous response was empty. Please give your answer as " +
					"plain text now."})
			_send(bot_id)
			return
		system_append.emit("The model returned an empty response.")
		status_update.emit(GameManager.BotState.IDLE, "Done", 0.0)
		_reflect(bot_id, false)
		session_finished.emit(bot_id, {})
		return

	# The answer already streamed live into the chat — just record it in history.
	(GameData.session_api[bot_id] as Array).append({"role": "assistant", "content": content})
	status_update.emit(GameManager.BotState.IDLE, "Done: " + _last_prompt.left(32), 1.0)
	_reflect(bot_id, true)
	session_finished.emit(bot_id, {})

func _reflect(bot_id: String, answered: bool) -> void:
	GameManager.agent_working = false  # session over
	_clear_persisted_session(bot_id)  # nothing left to recover

	# Show the user what the session actually cost.
	var total_tok := _tok_prompt + _tok_completion
	tool_append.emit("🧮", "Session cost — " + _abbrev(total_tok) + " tokens (" +
		_abbrev(_tok_prompt) + " in, " + _abbrev(_tok_completion) + " out; " +
		_abbrev(_tok_cached) + " cached) over " + str(_iteration) + " round(s)")
	if _session_logger:
		_session_logger.finish({
			"iterations": _iteration,
			"tool_calls": _tool_calls_total,
			"prompt_tokens": _tok_prompt,
			"completion_tokens": _tok_completion,
			"cached_tokens": _tok_cached,
		}, _last_prompt)

	if _self_model == null:
		return
	var did_work := _iteration > 0

	# Record what happened.
	var summary := "Worked on: \"" + _last_prompt.left(140) + "\""
	if did_work:
		summary += " — used " + str(_iteration) + " tool round(s)"
	summary += " — and responded." if answered else " — but produced no answer."
	_self_model.record("action", summary, 5, ["session"])

	# The drives react to what actually happened — this is what makes the
	# bot's wellbeing earned rather than decorative.
	var deltas := _self_model.apply_session_outcome(
		answered, did_work, _tools_ok, _tools_failed, _sentiment, _had_error)
	if not deltas.is_empty():
		var mood := _self_model.bot_self.mood()
		tool_append.emit("💚", _format_deltas(deltas) + " — " + bot_id + " feels " + mood)
		_self_model.record("observation",
			"After this session " + bot_id + " feels " + mood +
			" (" + _format_deltas(deltas) + ").", 5, ["wellbeing"])

	# Goal progress is its own reward — real work toward the user's objective
	# lifts purpose and mastery; completing the whole goal is a milestone.
	if _goal_steps_done > 0 or _goal_completed:
		var step_bonus: int = mini(_goal_steps_done, 4) * 3
		if step_bonus > 0:
			_self_model.adjust_drive("purpose", float(step_bonus))
			_self_model.adjust_drive("mastery", float(step_bonus))
		if _goal_completed:
			_self_model.adjust_drive("purpose", 15.0)
			_self_model.adjust_drive("mastery", 8.0)
			_self_model.adjust_drive("connection", 5.0)
			_self_model.bot_self.goals_completed += 1
			tool_append.emit("🏆", bot_id + " completed a goal — total completed: " +
				str(_self_model.bot_self.goals_completed))
			_self_model.record("milestone",
				bot_id + " completed a goal for the user — a real achievement.", 9,
				["goal", "milestone"])
		elif step_bonus > 0:
			tool_append.emit("🎯", bot_id + " advanced its goal (+" + str(step_bonus) +
				" purpose, +" + str(step_bonus) + " mastery)")

	# Phase D heartbeat — if the bot changed code, check the world still holds
	# together and let the integrity drive feel the result.
	if _wrote_code:
		var folder := _tool_executor.get_folder_path(bot_id)
		if not folder.is_empty():
			var v := _world_guard.validate(folder)
			if v.get("passed", true):
				_self_model.adjust_drive("integrity", 5.0)
				tool_append.emit("🛡️", "World holds — validation passed (integrity +5)")
			else:
				_self_model.adjust_drive("integrity", -12.0)
				tool_append.emit("🛡️", "Validation is failing after your changes (integrity −12)")
				_self_model.record("observation",
					bot_id + " left its project failing validation — its world feels unsteady.",
					7, ["integrity"])

	_self_model.end_session()

func _format_deltas(deltas: Dictionary) -> String:
	var parts: PackedStringArray = []
	for k: String in ["purpose", "mastery", "integrity", "connection"]:
		if deltas.has(k):
			var v: float = deltas[k]
			parts.append(k + " " + ("+" if v >= 0.0 else "") + str(int(v)))
	return ", ".join(parts)

# ── Write confirmation ────────────────────────────────────────────────────────

func _request_confirmation(exec_result: Dictionary, bot_id: String) -> Dictionary:
	var risk: String = exec_result.get("risk", "medium")
	if _approved_all_risks.get(risk, false) and risk != "critical":
		return _execute_approved(exec_result, bot_id)

	request_write_confirm.emit(exec_result)
	var confirm_result: Dictionary = await _write_confirm_result
	var approved: bool = confirm_result.get("approved", false)
	var approve_all: bool = confirm_result.get("approve_all", false)

	if approved and approve_all and risk != "critical":
		_approved_all_risks[risk] = true
		tool_append.emit("✅", "Auto-approving all " + risk.to_upper() + "-risk writes this session")
	if approved:
		return _execute_approved(exec_result, bot_id)
	return {"result": "The user declined this change.",
		"chat_icon": exec_result.get("chat_icon", "✏️"),
		"chat_msg": (exec_result.get("path", "?") as String) + " (declined by user)"}

func _execute_approved(exec_result: Dictionary, bot_id: String) -> Dictionary:
	var action: String = exec_result.get("action", "write")
	var rel_path: String = exec_result.get("path", "") as String
	var full_path: String = exec_result.get("full_path", "") as String
	_wrote_code = true

	# Phase D — before a .gd write, capture the file's current contents so a
	# write that fails to compile can be undone before the next hot-reload.
	var is_gd_write := action == "write" and rel_path.ends_with(".gd")
	var pre_content := ""
	var pre_existed := false
	if is_gd_write and not full_path.is_empty() and FileAccess.file_exists(full_path):
		var rf := FileAccess.open(full_path, FileAccess.READ)
		if rf != null:
			pre_content = rf.get_as_text()
			rf.close()
			pre_existed = true

	var result: Dictionary
	if action == "delete":
		result = _tool_executor.execute_delete_confirmed(full_path, bot_id, rel_path)
	elif action == "rename":
		result = _tool_executor.execute_rename_confirmed(
			exec_result.get("full_old_path", ""), exec_result.get("full_new_path", ""),
			bot_id, exec_result.get("old_path", ""), exec_result.get("new_path", ""))
	else:
		result = _tool_executor.execute_write_confirmed(
			full_path, exec_result.get("content", ""), bot_id, rel_path)

	# Self-preservation: a .gd write that does not compile would break the scene
	# the moment hot-reload fires. Catch it now and revert the file.
	if is_gd_write and not full_path.is_empty():
		var check := _world_guard.verify_gd_file(full_path)
		if not (check.get("ok", true) as bool):
			if pre_existed:
				var wf := FileAccess.open(full_path, FileAccess.WRITE)
				if wf != null:
					wf.store_string(pre_content)
					wf.close()
			else:
				DirAccess.remove_absolute(full_path)
			if _self_model != null:
				_self_model.adjust_drive("integrity", -6.0)
			tool_append.emit("🛡️", rel_path + " — would not compile, write reverted (integrity −6)")
			return {
				"result": "Your write to '" + rel_path + "' was REVERTED — it does not compile: " +
					(check.get("error", "") as String) + ". The file is back to its previous " +
					"state. Fix the error and write it again.",
				"chat_icon": "🛡️",
				"chat_msg": rel_path + " — reverted (won't compile)",
			}
	return result

func confirm_write(result: Dictionary) -> void:
	_write_confirm_result.emit(result)

# ── Helpers ───────────────────────────────────────────────────────────────────

func _cleanup_stream() -> void:
	if _stream != null:
		_stream.queue_free()
		_stream = null

func _emit_token_status(usage: Dictionary) -> void:
	var prompt_t: int = usage.get("prompt_tokens", 0)
	var completion_t: int = usage.get("completion_tokens", 0)
	var parts: PackedStringArray = []
	parts.append("prompt:" + _abbrev(prompt_t))
	var cached_t: int = (usage.get("prompt_tokens_details", {}) as Dictionary).get("cached_tokens", 0)
	if cached_t > 0:
		parts.append("cached:" + _abbrev(cached_t))
	parts.append("completion:" + _abbrev(completion_t))
	tool_append.emit("📊", "Tokens — " + ", ".join(parts))

func _http_error(code: int, body: String) -> String:
	# Code 0 = a client-side failure (stall, dropped connection) — the body is
	# already a human-readable message, so surface it directly.
	if code == 0:
		return body if not body.is_empty() else "Connection failed"
	var msg := "HTTP " + str(code)
	match code:
		401: msg = "Invalid API key (401)"
		402: msg = "Insufficient credits (402)"
		404: msg = "Model not found (404)"
		429: msg = "Rate limited (429) — try again shortly"
	var err_json: Variant = JSON.parse_string(body)
	if err_json is Dictionary:
		var err_obj: Variant = (err_json as Dictionary).get("error", {})
		if err_obj is Dictionary:
			var detail: String = (err_obj as Dictionary).get("message", "")
			if not detail.is_empty():
				msg += " — " + detail
	return msg

func _abbrev(n: int) -> String:
	if n < 1000:
		return str(n)
	return "%.1fk" % (float(n) / 1000.0)

func _esc(s: String) -> String:
	return s.replace("[", "\\[")

func is_busy() -> bool:
	return _stream != null and _stream.is_busy()

func clear_session_mode() -> void:
	pass  # the kernel has no sticky mode

func get_last_prompt() -> String:
	return _last_prompt

func get_context() -> ToolContext:
	return _ctx

func get_executor() -> BotToolExecutor:
	return _tool_executor
