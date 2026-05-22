class_name BotPanel
extends Control

signal settings_requested(bot_name: String)
# Pure-view signals re-emitted from the internal controller so autonomous /
# reflection logic can live in AutonomousController instead of in this panel.
signal prompt_submitted(bot_id: String, prompt: String)
signal write_confirm_requested(exec_result: Dictionary)
signal session_finished(bot_id: String, score: Dictionary)

const PANEL_W := 300.0
const BG_COL := Color("#0c0b1e")
const HEADER_COL := Color("#100e28")
const SECTION_COL := Color("#090818")
const ACCENT := Color("#00e5ff")
const TEXT_COL := Color("#4a7090")
const DIM := Color("#192030")

var current_bot_id: String = ""
var is_open: bool = false
var slide_tween: Tween

var header_label: Label
var state_dot: ColorRect
var state_label: Label
var task_label: Label
var progress_bar: ProgressBar
var _chat_display: RichTextLabel
var _chat_input: LineEdit
var _send_btn: Button
var _context_bar: ProgressBar
var _context_lbl: Label
var _context_fill_style: StyleBoxFlat
var _cost_lbl: Label
var _mode_lbl: Label

var _controller: BotSessionController

# ── Tabs / stats view ─────────────────────────────────────────────────────────
var _active_tab: int = 0        # 0 = chat/session, 1 = AI stats
var _tab_session_btn: Button
var _tab_stats_btn: Button
var _stats_view: Control
var _stats_body: Control
var _stats_empty: Label
var _stats_self: BotSelf = null

var _st_role: Label
var _st_age: Label
var _st_mood: Label
var _st_wb_delta: Label
var _st_needs: Label
var _st_wellbeing_bar: ProgressBar
var _st_wellbeing_fill: StyleBoxFlat
var _st_drive_bars: Dictionary = {}   # drive -> {"label","bar","delta"}
var _st_goals: Label
var _st_requests: Label
var _st_tokens: Label
var _st_cost: Label
var _st_last: Label

func _ready() -> void:
	_controller = BotSessionController.new()
	_controller.name = "SessionController"
	add_child(_controller)
	_controller.chat_append.connect(_add_line)
	_controller.chat_stream_chunk.connect(_on_stream_chunk)
	_controller.chat_stream_done.connect(_on_stream_done)
	_controller.tool_append.connect(_append_tool)
	_controller.system_append.connect(_append_system)
	_controller.status_update.connect(_on_status_update)
	_controller.request_write_confirm.connect(_on_write_confirm_requested)
	_controller.session_finished.connect(_on_session_finished)
	_build_ui()

# ── Streaming display ─────────────────────────────────────────────────────────
# A single transient line at the end of the chat receives incremental content
# during streaming. On stream_done the line is committed; on chat_append (final
# rendered output) the transient line is discarded — the controller chooses one
# of: (a) emit final chat_append (e.g. structured plan), or (b) keep the streamed
# text as-is and just emit chat_stream_done.

var _stream_buf: String = ""
var _stream_line_active: bool = false

func _on_stream_chunk(text: String) -> void:
	if not _stream_line_active:
		_stream_buf = ""
		_stream_line_active = true
		# Append a placeholder line that we'll overwrite each chunk
		_add_line("[color=#00e5ff]◈" + _esc(current_bot_id) + ":[/color] ")
	_stream_buf += text
	_replace_last_line("[color=#00e5ff]◈" + _esc(current_bot_id) + ":[/color] "
		+ _esc(_clean_stream(_stream_buf)))

## Hide <tool_call> blocks from the live display — they are machine syntax,
## surfaced cleanly as ⚙ / 📄 lines instead. A no-op when there are none.
func _clean_stream(s: String) -> String:
	var out := s
	while true:
		var a := out.find("<tool_call>")
		if a < 0:
			break
		var b := out.find("</tool_call>", a)
		if b < 0:
			out = out.substr(0, a)
			break
		out = out.substr(0, a) + out.substr(b + 12)
	return out

func _on_stream_done() -> void:
	# The streamed line is the final text — it stays as-is; later tool/result
	# lines simply append after it.
	_stream_line_active = false
	_stream_buf = ""

func _replace_last_line(bbcode: String) -> void:
	if not GameData.session_chat.has(current_bot_id):
		return
	var arr: Array = GameData.session_chat[current_bot_id]
	if arr.is_empty():
		return
	arr[arr.size() - 1] = bbcode
	_chat_display.text = "\n".join(arr)
	await get_tree().process_frame
	_chat_display.scroll_to_line(_chat_display.get_line_count())

# Public API for autonomous / reflection triggers — keeps the panel a pure view.
func send_prompt(prompt: String) -> void:
	_send_message(prompt)

func is_busy() -> bool:
	return _controller != null and _controller.is_busy()

func current_bot() -> String:
	return current_bot_id

func get_controller() -> BotSessionController:
	return _controller

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = BG_COL
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)

	var border_glow := ColorRect.new()
	border_glow.color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.18)
	border_glow.size = Vector2(6, 680)
	add_child(border_glow)

	var border := ColorRect.new()
	border.color = ACCENT
	border.size = Vector2(2, 680)
	add_child(border)

	var hdr_bg := ColorRect.new()
	hdr_bg.color = HEADER_COL
	hdr_bg.size = Vector2(PANEL_W, 72)
	add_child(hdr_bg)

	var hdr_line := ColorRect.new()
	hdr_line.color = ACCENT.darkened(0.6)
	hdr_line.size = Vector2(PANEL_W, 1)
	hdr_line.position = Vector2(0, 72)
	add_child(hdr_line)

	header_label = Label.new()
	header_label.text = "---"
	header_label.add_theme_color_override("font_color", ACCENT)
	header_label.add_theme_font_size_override("font_size", 20)
	header_label.position = Vector2(14, 12)
	add_child(header_label)

	var gear_btn := Button.new()
	gear_btn.text = "⚙"
	gear_btn.flat = true
	gear_btn.size = Vector2(28, 28)
	gear_btn.position = Vector2(PANEL_W - 70, 14)
	gear_btn.add_theme_color_override("font_color", DIM)
	gear_btn.add_theme_font_size_override("font_size", 14)
	gear_btn.pressed.connect(func() -> void: settings_requested.emit(current_bot_id))
	add_child(gear_btn)

	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.flat = true
	close_btn.size = Vector2(28, 28)
	close_btn.position = Vector2(PANEL_W - 38, 14)
	close_btn.add_theme_color_override("font_color", DIM)
	close_btn.pressed.connect(hide_panel)
	add_child(close_btn)

	# ── Tab strip — switches the panel body between chat and AI stats ──────────
	_tab_session_btn = _make_tab_btn("CHAT", 150.0, 44.0, 66.0)
	_tab_session_btn.pressed.connect(func() -> void: _set_tab(0))
	add_child(_tab_session_btn)

	_tab_stats_btn = _make_tab_btn("STATS", 220.0, 44.0, 66.0)
	_tab_stats_btn.pressed.connect(func() -> void: _set_tab(1))
	add_child(_tab_stats_btn)

	var state_row := Control.new()
	state_row.position = Vector2(14, 48)
	add_child(state_row)

	state_dot = ColorRect.new()
	state_dot.color = ACCENT
	state_dot.size = Vector2(10, 10)
	state_dot.position = Vector2(0, 4)
	state_row.add_child(state_dot)

	state_label = Label.new()
	state_label.text = "IDLE"
	state_label.add_theme_color_override("font_color", ACCENT)
	state_label.add_theme_font_size_override("font_size", 12)
	state_label.position = Vector2(16, 1)
	state_row.add_child(state_label)

	var y := 80.0
	y = _section("CURRENT TASK", y)
	task_label = Label.new()
	task_label.text = "---"
	task_label.add_theme_color_override("font_color", TEXT_COL)
	task_label.add_theme_font_size_override("font_size", 12)
	task_label.position = Vector2(14, y)
	task_label.size = Vector2(PANEL_W - 28, 36)
	task_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(task_label)
	y += 42

	y = _section("PROGRESS", y)
	progress_bar = ProgressBar.new()
	progress_bar.size = Vector2(PANEL_W - 28, 18)
	progress_bar.position = Vector2(14, y)
	progress_bar.min_value = 0
	progress_bar.max_value = 100
	progress_bar.value = 0
	progress_bar.show_percentage = false
	var pb_bg := StyleBoxFlat.new()
	pb_bg.bg_color = Color("#09061a")
	pb_bg.border_width_left = 1; pb_bg.border_width_right = 1
	pb_bg.border_width_top = 1; pb_bg.border_width_bottom = 1
	pb_bg.border_color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.3)
	progress_bar.add_theme_stylebox_override("background", pb_bg)
	var pb_fill := StyleBoxFlat.new()
	pb_fill.bg_color = ACCENT
	progress_bar.add_theme_stylebox_override("fill", pb_fill)
	add_child(progress_bar)
	y += 28

	y = _section("SESSION OUTPUT", y)
	var clear_btn := Button.new()
	clear_btn.text = "CLR"
	clear_btn.flat = true
	clear_btn.size = Vector2(34, 18)
	clear_btn.position = Vector2(PANEL_W - 28 - 34 - 40, y + 4)
	clear_btn.add_theme_font_size_override("font_size", 9)
	clear_btn.add_theme_color_override("font_color", DIM)
	clear_btn.pressed.connect(_clear_chat)
	add_child(clear_btn)

	var retry_btn := Button.new()
	retry_btn.text = "↻"
	retry_btn.flat = true
	retry_btn.size = Vector2(34, 18)
	retry_btn.position = Vector2(PANEL_W - 28 - 34, y + 4)
	retry_btn.add_theme_font_size_override("font_size", 9)
	retry_btn.add_theme_color_override("font_color", DIM)
	retry_btn.pressed.connect(_on_retry_pressed)
	add_child(retry_btn)

	var chat_bg := ColorRect.new()
	chat_bg.color = SECTION_COL
	chat_bg.size = Vector2(PANEL_W - 28, 290)
	chat_bg.position = Vector2(14, y)
	add_child(chat_bg)

	_chat_display = RichTextLabel.new()
	_chat_display.bbcode_enabled = true
	_chat_display.scroll_active = true
	_chat_display.fit_content = false
	_chat_display.selection_enabled = true
	_chat_display.context_menu_enabled = true
	_chat_display.size = Vector2(PANEL_W - 32, 288)
	_chat_display.position = Vector2(16, y + 1)
	_chat_display.add_theme_color_override("default_color", TEXT_COL)
	_chat_display.add_theme_font_size_override("normal_font_size", 11)
	_chat_display.text = "[color=#1a0d3a]> No messages yet.\n> Type a prompt below.[/color]"
	add_child(_chat_display)
	y += 294

	_chat_input = LineEdit.new()
	_chat_input.placeholder_text = "Send a message to this bot..."
	_chat_input.size = Vector2(PANEL_W - 28 - 52, 32)
	_chat_input.position = Vector2(14, y)
	_chat_input.add_theme_font_size_override("font_size", 11)
	_chat_input.text_submitted.connect(_on_submit)
	add_child(_chat_input)

	_send_btn = Button.new()
	_send_btn.text = "▶"
	_send_btn.size = Vector2(48, 32)
	_send_btn.position = Vector2(14 + PANEL_W - 28 - 52 + 4, y)
	_send_btn.add_theme_font_size_override("font_size", 14)
	_send_btn.pressed.connect(_on_send_pressed)
	add_child(_send_btn)
	y += 40

	y = _section("MODEL", y)
	var model_lbl := Label.new()
	model_lbl.name = "ModelLabel"
	model_lbl.text = "---"
	model_lbl.add_theme_color_override("font_color", DIM)
	model_lbl.add_theme_font_size_override("font_size", 10)
	model_lbl.position = Vector2(14, y)
	model_lbl.size = Vector2(PANEL_W - 28, 20)
	model_lbl.clip_text = true
	add_child(model_lbl)
	y += 22

	_mode_lbl = Label.new()
	_mode_lbl.text = "mode: apply"
	_mode_lbl.add_theme_color_override("font_color", DIM)
	_mode_lbl.add_theme_font_size_override("font_size", 9)
	_mode_lbl.position = Vector2(14, y)
	_mode_lbl.size = Vector2(PANEL_W - 28, 14)
	add_child(_mode_lbl)
	y += 16

	_context_lbl = Label.new()
	_context_lbl.text = "ctx: 0 tokens"
	_context_lbl.add_theme_color_override("font_color", DIM)
	_context_lbl.add_theme_font_size_override("font_size", 9)
	_context_lbl.position = Vector2(14, y)
	_context_lbl.size = Vector2(PANEL_W - 28, 14)
	add_child(_context_lbl)
	y += 14

	_context_bar = ProgressBar.new()
	_context_bar.size = Vector2(PANEL_W - 28, 5)
	_context_bar.position = Vector2(14, y)
	_context_bar.min_value = 0
	_context_bar.max_value = 100
	_context_bar.value = 0
	_context_bar.show_percentage = false
	var ctx_bg := StyleBoxFlat.new()
	ctx_bg.bg_color = Color("#09061a")
	_context_bar.add_theme_stylebox_override("background", ctx_bg)
	_context_fill_style = StyleBoxFlat.new()
	_context_fill_style.bg_color = Color("#00cc88")
	_context_bar.add_theme_stylebox_override("fill", _context_fill_style)
	add_child(_context_bar)
	y += 7

	_cost_lbl = Label.new()
	_cost_lbl.text = "session: -- tokens"
	_cost_lbl.add_theme_color_override("font_color", DIM)
	_cost_lbl.add_theme_font_size_override("font_size", 9)
	_cost_lbl.position = Vector2(14, y)
	_cost_lbl.size = Vector2(PANEL_W - 28, 14)
	add_child(_cost_lbl)

	_build_stats_view()
	_update_tab_styles()

func _section(title: String, y: float) -> float:
	var bg := ColorRect.new()
	bg.color = Color("#0e0c22")
	bg.size = Vector2(PANEL_W, 22)
	bg.position = Vector2(0, y)
	add_child(bg)
	var glow_line := ColorRect.new()
	glow_line.color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.45)
	glow_line.size = Vector2(PANEL_W, 1)
	glow_line.position = Vector2(0, y + 22)
	add_child(glow_line)
	var lbl := Label.new()
	lbl.text = title
	lbl.add_theme_color_override("font_color", Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.85))
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.position = Vector2(14, y + 5)
	add_child(lbl)
	return y + 26.0

# ── Tabs ──────────────────────────────────────────────────────────────────────

func _make_tab_btn(text: String, x: float, y: float, w: float) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.size = Vector2(w, 24)
	b.position = Vector2(x, y)
	b.add_theme_font_size_override("font_size", 10)
	return b

func _set_tab(idx: int) -> void:
	_active_tab = idx
	if _stats_view:
		_stats_view.visible = (idx == 1)
	_update_tab_styles()
	if idx == 1:
		_stats_self = _load_bot_self()
		_refresh_stats()

func _update_tab_styles() -> void:
	if _tab_session_btn:
		_tab_session_btn.add_theme_color_override(
			"font_color", ACCENT if _active_tab == 0 else DIM)
	if _tab_stats_btn:
		_tab_stats_btn.add_theme_color_override(
			"font_color", ACCENT if _active_tab == 1 else DIM)

# ── AI stats view ─────────────────────────────────────────────────────────────

func _build_stats_view() -> void:
	_stats_view = Control.new()
	_stats_view.position = Vector2(0, 73)
	_stats_view.size = Vector2(PANEL_W, 607)
	_stats_view.visible = false
	add_child(_stats_view)

	var bg := ColorRect.new()
	bg.color = BG_COL
	bg.size = Vector2(PANEL_W, 607)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	_stats_view.add_child(bg)

	_stats_empty = Label.new()
	_stats_empty.text = "No AI history yet.\n\nThis worker's stats will appear\nafter it completes its first session."
	_stats_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stats_empty.add_theme_color_override("font_color", TEXT_COL)
	_stats_empty.add_theme_font_size_override("font_size", 12)
	_stats_empty.size = Vector2(PANEL_W - 28, 120)
	_stats_empty.position = Vector2(14, 170)
	_stats_empty.visible = false
	_stats_view.add_child(_stats_empty)

	_stats_body = Control.new()
	_stats_body.size = Vector2(PANEL_W, 607)
	_stats_view.add_child(_stats_body)

	var y := 0.0
	y = _stats_section("IDENTITY", y)
	_st_role = _stats_label("Role: ---", y); y += 19
	_st_age = _stats_label("---", y); y += 25

	y = _stats_section("WELLBEING", y)
	_st_mood = _stats_label("---", y)
	_st_mood.add_theme_font_size_override("font_size", 13)
	_st_mood.add_theme_color_override("font_color", ACCENT)
	_st_mood.size = Vector2(PANEL_W - 28 - 56, 18)
	_st_wb_delta = _stats_delta_label(y + 1)
	_st_wb_delta.add_theme_font_size_override("font_size", 12)
	y += 21
	var wb := _stats_bar(y, Color("#00cc88")); y += 14
	_st_wellbeing_bar = wb[0] as ProgressBar
	_st_wellbeing_fill = wb[1] as StyleBoxFlat
	_st_needs = _stats_label("", y); y += 22
	_st_needs.add_theme_color_override("font_color", DIM)
	_st_needs.add_theme_font_size_override("font_size", 10)

	y = _stats_section("DRIVES", y)
	var drive_colors: Dictionary = {
		"purpose": Color("#00e5ff"), "mastery": Color("#9500ff"),
		"integrity": Color("#00ffaa"), "connection": Color("#ff0077"),
	}
	for drive: String in BotSelf.DRIVE_KEYS:
		var dcol: Color = drive_colors.get(drive, ACCENT)
		var lbl := _stats_label(drive.capitalize(), y)
		lbl.add_theme_color_override("font_color", Color(dcol.r, dcol.g, dcol.b, 0.9))
		lbl.add_theme_font_size_override("font_size", 10)
		var dlt := _stats_delta_label(y)
		y += 15
		var bar := _stats_bar(y, dcol); y += 19
		_st_drive_bars[drive] = {"label": lbl, "bar": bar[0] as ProgressBar, "delta": dlt}

	y = _stats_section("ACTIVITY", y)
	_st_goals = _stats_label("Goals completed: 0", y); y += 18
	_st_requests = _stats_label("API requests: 0", y); y += 18
	_st_tokens = _stats_label("Tokens used: 0", y); y += 18
	_st_cost = _stats_label("Cost: ---", y); y += 18
	_st_last = _stats_label("Last active: never", y)

func _stats_section(title: String, y: float) -> float:
	var bg := ColorRect.new()
	bg.color = Color("#0e0c22")
	bg.size = Vector2(PANEL_W, 22)
	bg.position = Vector2(0, y)
	_stats_body.add_child(bg)
	var glow := ColorRect.new()
	glow.color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.45)
	glow.size = Vector2(PANEL_W, 1)
	glow.position = Vector2(0, y + 22)
	_stats_body.add_child(glow)
	var lbl := Label.new()
	lbl.text = title
	lbl.add_theme_color_override("font_color", Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.85))
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.position = Vector2(14, y + 5)
	_stats_body.add_child(lbl)
	return y + 30.0

func _stats_label(text: String, y: float) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_color_override("font_color", TEXT_COL)
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.position = Vector2(14, y)
	lbl.size = Vector2(PANEL_W - 28, 16)
	lbl.clip_text = true
	_stats_body.add_child(lbl)
	return lbl

## A small right-aligned label for the "+N since last session" deltas.
func _stats_delta_label(y: float) -> Label:
	var lbl := Label.new()
	lbl.add_theme_color_override("font_color", DIM)
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lbl.size = Vector2(72, 14)
	lbl.position = Vector2(PANEL_W - 14 - 72, y)
	_stats_body.add_child(lbl)
	return lbl

## Returns [ProgressBar, fill StyleBoxFlat] so callers can recolour the fill.
func _stats_bar(y: float, fill_col: Color) -> Array:
	var bar := ProgressBar.new()
	bar.size = Vector2(PANEL_W - 28, 8)
	bar.position = Vector2(14, y)
	bar.min_value = 0
	bar.max_value = 100
	bar.value = 0
	bar.show_percentage = false
	var box_bg := StyleBoxFlat.new()
	box_bg.bg_color = Color("#09061a")
	bar.add_theme_stylebox_override("background", box_bg)
	var fill := StyleBoxFlat.new()
	fill.bg_color = fill_col
	bar.add_theme_stylebox_override("fill", fill)
	_stats_body.add_child(bar)
	return [bar, fill]

func _health_color(frac: float) -> Color:
	if frac >= 0.66:
		return Color("#00cc88")
	if frac >= 0.4:
		return Color("#cc8800")
	return Color("#cc1133")

## Formats a session-over-session delta. `show` is false when the bot has no
## prior session to compare against, in which case nothing is shown.
func _delta_str(d: float, show: bool) -> String:
	if not show:
		return ""
	var n: int = int(round(d))
	if n > 0:
		return "▲ +" + str(n)
	if n < 0:
		return "▼ " + str(n)
	return "—"

func _delta_color(d: float, show: bool) -> Color:
	if not show:
		return DIM
	var n: int = int(round(d))
	if n > 0:
		return Color("#00cc88")
	if n < 0:
		return Color("#cc4455")
	return DIM

## Resolves the project folder the current worker is assigned to, so its
## persistent self.json can be located on disk.
func _bot_folder_path() -> String:
	for w: Dictionary in GameData.workers:
		if w.get("name", "") == current_bot_id:
			var pid: String = w.get("current_project_id", "") as String
			if pid.is_empty():
				return ""
			for p: Dictionary in GameData.projects:
				if p.get("id", "") == pid:
					return p.get("folder_path", "") as String
	return ""

## Loads the current bot's persisted self — read-only: returns null (rather
## than creating a fresh file) when the worker has no history yet.
func _load_bot_self() -> BotSelf:
	if current_bot_id.is_empty():
		return null
	var folder := _bot_folder_path()
	if folder.is_empty():
		return null
	var self_path := folder.path_join(".codebots").path_join("bots") \
		.path_join(current_bot_id).path_join("self.json")
	if not FileAccess.file_exists(self_path):
		return null
	return BotSelf.load_or_create(folder, current_bot_id)

func _refresh_stats() -> void:
	if _stats_body == null:
		return
	if _stats_self == null:
		_stats_body.visible = false
		_stats_empty.visible = true
		return
	_stats_body.visible = true
	_stats_empty.visible = false
	var bs := _stats_self

	_st_role.text = "Role: " + (bs.role if not bs.role.is_empty() else "generalist")
	var age_str := "newly created"
	if bs.born_ts > 0.0:
		var days: float = (Time.get_unix_time_from_system() - bs.born_ts) / 86400.0
		if days >= 1.0:
			age_str = "%.1f days old" % days
		else:
			age_str = "%d hrs old" % int(days * 24.0)
	_st_age.text = age_str + "  ·  " + str(bs.session_count) + " sessions"

	# Deltas compare against the drive snapshot taken when the last session began.
	var has_base: bool = bs.has_session_baseline()

	var wb_val: int = int(bs.wellbeing())
	_st_mood.text = bs.mood().capitalize() + "  ·  wellbeing " + str(wb_val) + "/100"
	_st_wellbeing_bar.value = wb_val
	_st_wellbeing_fill.bg_color = _health_color(float(wb_val) / 100.0)
	var wb_delta: float = bs.wellbeing() - bs.prev_wellbeing()
	_st_wb_delta.text = _delta_str(wb_delta, has_base)
	_st_wb_delta.add_theme_color_override("font_color", _delta_color(wb_delta, has_base))
	_st_needs.text = "Most wants to restore: " + (bs.lowest_drive() as String).capitalize()

	for drive: String in BotSelf.DRIVE_KEYS:
		if not _st_drive_bars.has(drive):
			continue
		var refs: Dictionary = _st_drive_bars[drive]
		var v: int = int(bs.drives[drive])
		(refs["label"] as Label).text = drive.capitalize() + "  —  " + str(v)
		(refs["bar"] as ProgressBar).value = v
		var dd: float = bs.drive_delta(drive)
		var dlt := refs["delta"] as Label
		dlt.text = _delta_str(dd, has_base)
		dlt.add_theme_color_override("font_color", _delta_color(dd, has_base))

	_st_goals.text = "Goals completed: " + str(bs.goals_completed)
	var reqs := 0
	var toks := 0
	var cost := 0.0
	for entry: Dictionary in GameManager.token_usage_log:
		if entry.get("bot_id", "") != current_bot_id:
			continue
		reqs += 1
		toks += int(entry.get("prompt_tokens", 0)) + int(entry.get("completion_tokens", 0))
		var c_raw: Variant = entry.get("cost", 0.0)
		if c_raw is float:
			cost += c_raw as float
		elif c_raw is int:
			cost += float(c_raw as int)
	_st_requests.text = "API requests: " + str(reqs)
	_st_tokens.text = "Tokens used: ~" + _abbrev(toks)
	_st_cost.text = ("Cost: $%.4f" % cost) if cost > 0.0 else "Cost: ---"

	if bs.last_active_ts > 0.0:
		var mins: float = (Time.get_unix_time_from_system() - bs.last_active_ts) / 60.0
		if mins < 1.0:
			_st_last.text = "Last active: just now"
		elif mins < 60.0:
			_st_last.text = "Last active: %dm ago" % int(mins)
		else:
			_st_last.text = "Last active: %.1fh ago" % (mins / 60.0)
	else:
		_st_last.text = "Last active: never"

# ── Panel lifecycle ───────────────────────────────────────────────────────────

func show_bot(bot_data: Dictionary) -> void:
	current_bot_id = bot_data.get("id", "")
	_set_tab(0)  # every bot opens on the chat tab
	_refresh()
	_restore_chat()
	if not is_open:
		is_open = true
		_slide(980.0)
	_process_queued_messages()

func hide_panel() -> void:
	if is_open:
		is_open = false
		current_bot_id = ""
		GameManager.deselect_bot()
		_slide(1280.0)

func _slide(target_x: float) -> void:
	if slide_tween:
		slide_tween.kill()
	slide_tween = create_tween()
	slide_tween.set_ease(Tween.EASE_OUT if is_open else Tween.EASE_IN)
	slide_tween.set_trans(Tween.TRANS_CUBIC)
	slide_tween.tween_property(self, "position:x", target_x, 0.28)

# ── Display updates ───────────────────────────────────────────────────────────

func _on_status_update(state: int, task: String, progress: float) -> void:
	if current_bot_id.is_empty():
		return
	GameManager.set_bot_state(current_bot_id, state)
	GameManager.set_bot_task(current_bot_id, task)
	GameManager.set_bot_progress(current_bot_id, progress)
	_refresh()

func _refresh() -> void:
	if current_bot_id.is_empty():
		return
	if not _worker_exists():
		if is_open:
			hide_panel()
		return
	if not GameManager.bots.has(current_bot_id):
		return
	var data: Dictionary = GameManager.bots[current_bot_id]
	var state: int = data.get("state", 0)
	var state_col := GameManager.get_state_color(state)
	header_label.text = data.get("name", "???")
	header_label.add_theme_color_override("font_color", state_col)
	state_dot.color = state_col
	state_label.text = GameManager.get_state_name(state)
	state_label.add_theme_color_override("font_color", state_col)
	task_label.text = data.get("task", "---")
	progress_bar.value = data.get("progress", 0.0) * 100.0

	var executor := _controller.get_executor()
	var ml := get_node_or_null("ModelLabel")
	if ml:
		var model := executor.get_bot_model(current_bot_id)
		var tools_on: bool = executor.tools_enabled(current_bot_id)
		var mode_str := executor.get_mode(current_bot_id)
		(ml as Label).text = model + ("  [tools/" + mode_str + "]" if tools_on else "")
	if _mode_lbl:
		_mode_lbl.text = "autonomous" if executor.is_autonomous_enabled(current_bot_id) else "user-controlled"

	# Context pressure
	var api_msgs: Array = GameData.session_api.get(current_bot_id, [])
	var total_chars := 0
	for m: Dictionary in api_msgs:
		var c_raw: Variant = m.get("content", "")
		if c_raw is String:
			total_chars += (c_raw as String).length()
	var est_tokens := total_chars / 4
	var ctx_pct := clampf(float(est_tokens) / 80000.0, 0.0, 1.0)
	if _context_lbl:
		_context_lbl.text = "ctx: ~" + _abbrev(est_tokens)
	if _context_bar:
		_context_bar.value = ctx_pct * 100.0
	if _context_fill_style:
		if ctx_pct < 0.5:
			_context_fill_style.bg_color = Color("#00cc88")
		elif ctx_pct < 0.75:
			_context_fill_style.bg_color = Color("#cc8800")
		else:
			_context_fill_style.bg_color = Color("#cc1133")

	# Session token counter
	if _cost_lbl:
		var session_tokens := 0
		for entry: Dictionary in GameManager.token_usage_log:
			if entry.get("bot_id", "") == current_bot_id:
				session_tokens += entry.get("prompt_tokens", 0) + entry.get("completion_tokens", 0)
		_cost_lbl.text = ("session: ~" + _abbrev(session_tokens) + " tokens" if session_tokens > 0 else "session: -- tokens")

	_send_btn.disabled = _controller.is_busy()
	_chat_input.editable = not _controller.is_busy()

func _process(_delta: float) -> void:
	if is_open and not current_bot_id.is_empty():
		_refresh()
		if _active_tab == 1:
			_refresh_stats()

# ── Chat helpers ──────────────────────────────────────────────────────────────

func _restore_chat() -> void:
	if not GameData.session_chat.has(current_bot_id):
		_chat_display.text = "[color=#1a0d3a]> No messages yet.\n> Type a prompt below.[/color]"
		return
	_chat_display.text = "\n".join(GameData.session_chat[current_bot_id])
	await get_tree().process_frame
	_chat_display.scroll_to_line(_chat_display.get_line_count())

func _append_tool(icon: String, msg: String) -> void:
	_add_line("[color=#cc6600]" + icon + " " + _esc(msg) + "[/color]")

func _append_system(msg: String) -> void:
	_add_line("[color=#aa1133]⚠ " + _esc(msg) + "[/color]")

func _add_line(bbcode: String) -> void:
	if not GameData.session_chat.has(current_bot_id):
		GameData.session_chat[current_bot_id] = []
	(GameData.session_chat[current_bot_id] as Array).append(bbcode)
	if _chat_display.text.begins_with("[color=#1a0d3a]"):
		_chat_display.text = bbcode
	else:
		_chat_display.text += "\n" + bbcode
	await get_tree().process_frame
	_chat_display.scroll_to_line(_chat_display.get_line_count())

func _esc(s: String) -> String:
	return s.replace("[", "\\[")

func _clear_chat() -> void:
	GameData.session_chat.erase(current_bot_id)
	GameData.session_api.erase(current_bot_id)
	_controller.clear_session_mode()
	_chat_display.text = "[color=#1a0d3a]> Chat cleared.[/color]"

# ── Input ─────────────────────────────────────────────────────────────────────

func _on_submit(text: String) -> void:
	_send_message(text.strip_edges())
	_chat_input.grab_focus()

func _on_send_pressed() -> void:
	_send_message(_chat_input.text.strip_edges())

func _on_retry_pressed() -> void:
	var last := _controller.get_last_prompt()
	if not last.is_empty():
		_send_message(last)

func _send_message(prompt: String) -> void:
	if prompt.is_empty() or _controller.is_busy() or current_bot_id.is_empty():
		return
	_chat_input.text = ""
	_add_line("[color=#2a6088]▷ You:[/color] " + _esc(prompt))
	prompt_submitted.emit(current_bot_id, prompt)
	_controller.start_session(current_bot_id, prompt)

# ── Write confirmation flow ───────────────────────────────────────────────────

func _on_write_confirm_requested(exec_result: Dictionary) -> void:
	write_confirm_requested.emit(exec_result)
	var dialog := WriteConfirmDialog.new()
	dialog.name = "WriteConfirmDialog"
	add_child(dialog)
	var title_str: String
	match exec_result.get("tool_name", ""):
		"apply_patch": title_str = "Confirm File Patch"
		"delete_file": title_str = "Confirm File Delete"
		"rename_file": title_str = "Confirm Rename/Move"
		"restore_backup": title_str = "Confirm Restore Backup"
		_: title_str = "Confirm File Write"
	var risk: String = exec_result.get("risk", "medium")
	dialog.show_write(exec_result.get("full_path", ""), exec_result.get("confirm_preview", ""), title_str, risk)
	dialog.confirmed.connect(func() -> void:
		_controller.confirm_write({"approved": true, "approve_all": false, "risk": risk}))
	dialog.confirmed_all.connect(func(r: String) -> void:
		_controller.confirm_write({"approved": true, "approve_all": true, "risk": r}))
	dialog.canceled.connect(func() -> void:
		_controller.confirm_write({"approved": false, "approve_all": false, "risk": ""}))

# ── Session events ────────────────────────────────────────────────────────────

func _on_session_finished(bot_id: String, score: Dictionary) -> void:
	# Re-emit so AutonomousController (peer node) can schedule reflection.
	session_finished.emit(bot_id, score)
	# A finished session updates the bot's persisted self — refresh the stats tab.
	if bot_id == current_bot_id and _active_tab == 1:
		_stats_self = _load_bot_self()
		_refresh_stats()

# ── Queued messages ───────────────────────────────────────────────────────────

func _process_queued_messages() -> void:
	if current_bot_id.is_empty():
		return
	var msgs := MessageBus.get_queued(current_bot_id)
	if msgs.is_empty():
		return
	var msg: Dictionary = msgs[0]
	MessageBus.mark_read(current_bot_id, 0)
	var sender: String = msg.get("sender", "?")
	var content: String = msg.get("content", "")
	if not content.is_empty():
		_append_system("📨 Message from " + sender + ":")
		_send_message(content)

# ── Helpers ───────────────────────────────────────────────────────────────────

func _worker_exists() -> bool:
	for w: Dictionary in GameData.workers:
		if w.get("name", "") == current_bot_id:
			return true
	return false

func _abbrev(n: int) -> String:
	if n < 1000:
		return str(n)
	return "%.1fk" % (float(n) / 1000.0)
