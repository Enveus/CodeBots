class_name BotPanel
extends Control

signal settings_requested(bot_name: String)
# Pure-view signals re-emitted from the internal controller so autonomous /
# reflection logic can live in AutonomousController instead of in this panel.
signal prompt_submitted(bot_id: String, prompt: String)
signal write_confirm_requested(exec_result: Dictionary)
signal session_finished(bot_id: String, score: Dictionary)

# ── Layout ────────────────────────────────────────────────────────────────────
const PANEL_W := 300.0
const PANEL_H := 680.0
const HEADER_H := 84.0
const PAD := 12.0                       # outer margin inside the panel
const CARD_PAD := 12.0                  # inner padding of every card
const CARD_X := PAD + CARD_PAD          # x of content inside a card
const CARD_CONTENT_W := PANEL_W - PAD * 2.0 - CARD_PAD * 2.0  # 252

# ── Cyberpunk palette ─────────────────────────────────────────────────────────
const BG_COL := Color("#0c0b1e")        # panel base
const HEADER_COL := Color("#13102b")    # header band
const CARD_COL := Color("#16142f")      # elevated card
const RECESS_COL := Color("#0a0818")    # recessed surface (chat, inputs)
const ACCENT := Color("#00e5ff")        # neon cyan
const TEXT_BRIGHT := Color("#c8e8ff")   # primary text
const TEXT_COL := Color("#8ecae6")      # body text
const DIM := Color("#5d8aa8")           # hint / meta text
const HINT_COL := "#46557a"             # chat placeholder (bbcode string)

var current_bot_id: String = ""
var is_open: bool = false
var slide_tween: Tween

var header_label: Label
var state_dot: ColorRect
var state_label: Label
var task_label: Label
var progress_bar: Dictionary          # _make_bar widget
var _chat_display: RichTextLabel
var _chat_input: LineEdit
var _send_btn: Button
var _context_bar: Dictionary          # _make_bar widget
var _context_lbl: Label
var _context_fill_style: StyleBoxFlat
var _cost_lbl: Label
var _mode_lbl: Label
var _model_lbl: Label
var _state_style: StyleBoxFlat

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
var _st_wellbeing_bar: Dictionary     # _make_bar widget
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

# ── UI construction ───────────────────────────────────────────────────────────

func _build_ui() -> void:
	# Soft neon bleed off the panel's left edge.
	var glow := ColorRect.new()
	glow.color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.10)
	glow.position = Vector2(-7, 0)
	glow.size = Vector2(7, PANEL_H)
	add_child(glow)

	# Panel body — a rounded "drawer" bubble, flush to the screen's right edge.
	var body := Panel.new()
	body.set_anchors_preset(Control.PRESET_FULL_RECT)
	var body_sb := StyleBoxFlat.new()
	body_sb.bg_color = BG_COL
	body_sb.corner_radius_top_left = 18
	body_sb.corner_radius_bottom_left = 18
	body_sb.border_width_left = 2
	body_sb.border_color = ACCENT
	body_sb.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
	body_sb.shadow_size = 14
	body.add_theme_stylebox_override("panel", body_sb)
	add_child(body)

	_build_header()
	_build_chat_tab()
	_build_stats_view()
	_update_tab_styles()

func _build_header() -> void:
	var hdr := Panel.new()
	hdr.position = Vector2.ZERO
	hdr.size = Vector2(PANEL_W, HEADER_H)
	hdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hdr_sb := StyleBoxFlat.new()
	hdr_sb.bg_color = HEADER_COL
	hdr_sb.corner_radius_top_left = 18
	add_child(hdr)

	var hdr_line := ColorRect.new()
	hdr_line.color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.32)
	hdr_line.size = Vector2(PANEL_W, 2)
	hdr_line.position = Vector2(0, HEADER_H - 2)
	add_child(hdr_line)

	header_label = Label.new()
	header_label.text = "---"
	header_label.add_theme_color_override("font_color", ACCENT)
	header_label.add_theme_font_size_override("font_size", 18)
	header_label.position = Vector2(18, 15)
	header_label.size = Vector2(180, 26)
	header_label.clip_text = true
	add_child(header_label)

	var gear_btn := _make_icon_btn("⚙", 30, 30, 15)
	gear_btn.position = Vector2(PANEL_W - 12 - 30 - 34, 16)
	gear_btn.pressed.connect(func() -> void: settings_requested.emit(current_bot_id))
	add_child(gear_btn)

	var close_btn := _make_icon_btn("✕", 30, 30, 13)
	close_btn.position = Vector2(PANEL_W - 12 - 30, 16)
	close_btn.pressed.connect(hide_panel)
	add_child(close_btn)

	# ── State pill ────────────────────────────────────────────────────────────
	_state_style = StyleBoxFlat.new()
	_state_style.bg_color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.13)
	_state_style.set_corner_radius_all(12)
	_state_style.border_width_left = 1
	_state_style.border_width_right = 1
	_state_style.border_width_top = 1
	_state_style.border_width_bottom = 1
	_state_style.border_color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.45)
	var pill := Panel.new()
	pill.position = Vector2(18, 50)
	pill.size = Vector2(110, 24)
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_theme_stylebox_override("panel", _state_style)
	add_child(pill)

	state_dot = ColorRect.new()
	state_dot.color = ACCENT
	state_dot.size = Vector2(8, 8)
	state_dot.position = Vector2(12, 8)
	pill.add_child(state_dot)

	state_label = Label.new()
	state_label.text = "IDLE"
	state_label.add_theme_color_override("font_color", ACCENT)
	state_label.add_theme_font_size_override("font_size", 10)
	state_label.position = Vector2(28, 4)
	state_label.size = Vector2(74, 16)
	state_label.clip_text = true
	pill.add_child(state_label)

	# ── Segmented tab control ─────────────────────────────────────────────────
	var strip := Panel.new()
	strip.position = Vector2(PANEL_W - 12 - 132, 50)
	strip.size = Vector2(132, 24)
	var strip_sb := StyleBoxFlat.new()
	strip_sb.bg_color = RECESS_COL
	strip_sb.set_corner_radius_all(12)
	strip_sb.border_width_left = 1
	strip_sb.border_width_right = 1
	strip_sb.border_width_top = 1
	strip_sb.border_width_bottom = 1
	strip_sb.border_color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.15)
	strip.add_theme_stylebox_override("panel", strip_sb)
	add_child(strip)

	_tab_session_btn = _make_tab_btn("CHAT", 3)
	_tab_session_btn.pressed.connect(func() -> void: _set_tab(0))
	strip.add_child(_tab_session_btn)

	_tab_stats_btn = _make_tab_btn("STATS", 66)
	_tab_stats_btn.pressed.connect(func() -> void: _set_tab(1))
	strip.add_child(_tab_stats_btn)

func _build_chat_tab() -> void:
	# ── Card 1 — current task + progress ──────────────────────────────────────
	_card(self, PAD, 96, PANEL_W - PAD * 2.0, 100)
	_card_title(self, "CURRENT TASK", CARD_X, 108)
	task_label = Label.new()
	task_label.text = "Awaiting orders..."
	task_label.add_theme_color_override("font_color", TEXT_COL)
	task_label.add_theme_font_size_override("font_size", 12)
	task_label.position = Vector2(CARD_X, 128)
	task_label.size = Vector2(CARD_CONTENT_W, 36)
	task_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	task_label.clip_text = true
	add_child(task_label)

	progress_bar = _make_bar(self, CARD_X, 172, CARD_CONTENT_W, 10, ACCENT)

	# ── Card 2 — session output (chat) ────────────────────────────────────────
	_card(self, PAD, 206, PANEL_W - PAD * 2.0, 316, RECESS_COL)
	_card_title(self, "SESSION OUTPUT", CARD_X, 218)

	var clear_btn := _make_icon_btn("CLR", 32, 18, 9)
	clear_btn.position = Vector2(PANEL_W - PAD - CARD_PAD - 32 - 32, 215)
	clear_btn.pressed.connect(_clear_chat)
	add_child(clear_btn)

	var retry_btn := _make_icon_btn("↻", 28, 18, 11)
	retry_btn.position = Vector2(PANEL_W - PAD - CARD_PAD - 28, 215)
	retry_btn.pressed.connect(_on_retry_pressed)
	add_child(retry_btn)

	_chat_display = RichTextLabel.new()
	_chat_display.bbcode_enabled = true
	_chat_display.scroll_active = true
	_chat_display.fit_content = false
	_chat_display.selection_enabled = true
	_chat_display.context_menu_enabled = true
	_chat_display.position = Vector2(CARD_X, 240)
	_chat_display.size = Vector2(CARD_CONTENT_W, 270)
	_chat_display.add_theme_color_override("default_color", TEXT_COL)
	_chat_display.add_theme_font_size_override("normal_font_size", 11)
	_chat_display.add_theme_constant_override("line_separation", 3)
	_chat_display.text = "[color=" + HINT_COL + "]> No messages yet.\n> Type a prompt below.[/color]"
	add_child(_chat_display)

	# ── Input row ─────────────────────────────────────────────────────────────
	_chat_input = LineEdit.new()
	_chat_input.placeholder_text = "Send a message to this bot..."
	_chat_input.position = Vector2(PAD, 534)
	_chat_input.size = Vector2(220, 38)
	_chat_input.add_theme_font_size_override("font_size", 11)
	_chat_input.add_theme_color_override("font_color", TEXT_BRIGHT)
	_chat_input.add_theme_color_override("font_placeholder_color", DIM)
	_chat_input.add_theme_color_override("caret_color", ACCENT)
	var le_norm := _input_style(0.22)
	_chat_input.add_theme_stylebox_override("normal", le_norm)
	_chat_input.add_theme_stylebox_override("read_only", le_norm)
	_chat_input.add_theme_stylebox_override("focus", _input_style(0.6))
	_chat_input.text_submitted.connect(_on_submit)
	add_child(_chat_input)

	_send_btn = Button.new()
	_send_btn.text = "▶"
	_send_btn.position = Vector2(PAD + 220 + 8, 534)
	_send_btn.size = Vector2(48, 38)
	_send_btn.add_theme_font_size_override("font_size", 14)
	_style_primary_btn(_send_btn)
	_send_btn.pressed.connect(_on_send_pressed)
	add_child(_send_btn)

	# ── Card 3 — model / context footer ───────────────────────────────────────
	_card(self, PAD, 584, PANEL_W - PAD * 2.0, 84)

	_model_lbl = Label.new()
	_model_lbl.text = "---"
	_model_lbl.add_theme_color_override("font_color", TEXT_BRIGHT)
	_model_lbl.add_theme_font_size_override("font_size", 11)
	_model_lbl.position = Vector2(CARD_X, 593)
	_model_lbl.size = Vector2(CARD_CONTENT_W, 15)
	_model_lbl.clip_text = true
	add_child(_model_lbl)

	_mode_lbl = Label.new()
	_mode_lbl.text = "user-controlled"
	_mode_lbl.add_theme_color_override("font_color", DIM)
	_mode_lbl.add_theme_font_size_override("font_size", 9)
	_mode_lbl.position = Vector2(CARD_X, 610)
	_mode_lbl.size = Vector2(CARD_CONTENT_W, 12)
	add_child(_mode_lbl)

	_context_lbl = Label.new()
	_context_lbl.text = "ctx: ~0"
	_context_lbl.add_theme_color_override("font_color", DIM)
	_context_lbl.add_theme_font_size_override("font_size", 9)
	_context_lbl.position = Vector2(CARD_X, 626)
	_context_lbl.size = Vector2(CARD_CONTENT_W, 12)
	add_child(_context_lbl)

	_context_bar = _make_bar(self, CARD_X, 641, CARD_CONTENT_W, 6, Color("#00cc88"))
	_context_fill_style = _context_bar["fill_style"] as StyleBoxFlat

	_cost_lbl = Label.new()
	_cost_lbl.text = "session: -- tokens"
	_cost_lbl.add_theme_color_override("font_color", DIM)
	_cost_lbl.add_theme_font_size_override("font_size", 9)
	_cost_lbl.position = Vector2(CARD_X, 651)
	_cost_lbl.size = Vector2(CARD_CONTENT_W, 12)
	add_child(_cost_lbl)

# ── UI builder helpers ────────────────────────────────────────────────────────

## A rounded, softly-shadowed "bubble" panel. Pure decoration — content labels
## are added as siblings on top, so existing refresh logic stays untouched.
func _card(parent: Node, x: float, y: float, w: float, h: float,
		fill: Color = CARD_COL) -> Panel:
	var card := Panel.new()
	card.position = Vector2(x, y)
	card.size = Vector2(w, h)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.set_corner_radius_all(12)
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_top = 1
	sb.border_width_bottom = 1
	sb.border_color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.14)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.33)
	sb.shadow_size = 5
	sb.shadow_offset = Vector2(0.0, 3.0)
	parent.add_child(card)
	return card

## Small uppercase section heading that sits inside a card.
func _card_title(parent: Node, txt: String, x: float, y: float,
		col: Color = ACCENT) -> Label:
	var lbl := Label.new()
	lbl.text = txt
	lbl.add_theme_color_override("font_color", Color(col.r, col.g, col.b, 0.85))
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.position = Vector2(x, y)
	parent.add_child(lbl)
	return lbl

func _mk_label(parent: Node, txt: String, x: float, y: float, w: float,
		font: int, col: Color) -> Label:
	var lbl := Label.new()
	lbl.text = txt
	lbl.position = Vector2(x, y)
	lbl.size = Vector2(w, font + 6)
	lbl.add_theme_font_size_override("font_size", font)
	lbl.add_theme_color_override("font_color", col)
	lbl.clip_text = true
	parent.add_child(lbl)
	return lbl

## A pixel-exact pill bar: a rounded track Panel with a rounded fill Panel
## nested inside. Built from Panels (not ProgressBar) because ProgressBar
## imposes a minimum height that makes thin bars render far too tall.
## Returns a dict — drive it with _set_bar(), recolour via ["fill_style"].
func _make_bar(parent: Node, x: float, y: float, w: float, h: float,
		fill_col: Color) -> Dictionary:
	var r := int(h / 2.0)
	var track := Panel.new()
	track.position = Vector2(x, y)
	track.size = Vector2(w, h)
	track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	track.clip_contents = true
	var track_sb := StyleBoxFlat.new()
	track_sb.bg_color = Color("#070512")
	track_sb.set_corner_radius_all(r)
	track_sb.border_width_left = 1
	track_sb.border_width_right = 1
	track_sb.border_width_top = 1
	track_sb.border_width_bottom = 1
	track_sb.border_color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.12)
	track.add_theme_stylebox_override("panel", track_sb)
	parent.add_child(track)

	var fill := Panel.new()
	fill.position = Vector2.ZERO
	fill.size = Vector2(0.0, h)
	fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fill_sb := StyleBoxFlat.new()
	fill_sb.bg_color = fill_col
	fill_sb.set_corner_radius_all(r)
	track.add_child(fill)
	fill.add_theme_stylebox_override("panel", fill_sb)

	return {"track": track, "fill": fill, "fill_style": fill_sb, "w": w, "h": h}

## Sets a _make_bar widget's fill to `pct` (0–100).
func _set_bar(bar: Dictionary, pct: float) -> void:
	if bar.is_empty():
		return
	var fill: Panel = bar["fill"]
	var w: float = bar["w"]
	var h: float = bar["h"]
	var p: float = clampf(pct, 0.0, 100.0) / 100.0
	fill.size = Vector2(w * p, h)

func _input_style(border_alpha: float) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = RECESS_COL
	sb.set_corner_radius_all(10)
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_top = 1
	sb.border_width_bottom = 1
	sb.border_color = Color(ACCENT.r, ACCENT.g, ACCENT.b, border_alpha)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb

func _style_primary_btn(btn: Button) -> void:
	for st: String in ["normal", "hover", "pressed"]:
		var a := 0.16
		if st == "hover":
			a = 0.28
		elif st == "pressed":
			a = 0.4
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(ACCENT.r, ACCENT.g, ACCENT.b, a)
		sb.set_corner_radius_all(10)
		sb.border_width_left = 1
		sb.border_width_right = 1
		sb.border_width_top = 1
		sb.border_width_bottom = 1
		sb.border_color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.55)
		btn.add_theme_stylebox_override(st, sb)
	btn.add_theme_color_override("font_color", ACCENT)
	btn.add_theme_color_override("font_hover_color", Color("#aef6ff"))
	btn.add_theme_color_override("font_pressed_color", ACCENT)

## Flat icon / micro button with a rounded hover wash.
func _make_icon_btn(txt: String, w: float, h: float, font_size: int) -> Button:
	var b := Button.new()
	b.text = txt
	b.flat = true
	b.size = Vector2(w, h)
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_color_override("font_color", DIM)
	b.add_theme_color_override("font_hover_color", ACCENT)
	b.add_theme_color_override("font_pressed_color", ACCENT)
	var hov := StyleBoxFlat.new()
	hov.bg_color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.12)
	hov.set_corner_radius_all(7)
	b.add_theme_stylebox_override("hover", hov)
	var prs := StyleBoxFlat.new()
	prs.bg_color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.2)
	prs.set_corner_radius_all(7)
	b.add_theme_stylebox_override("pressed", prs)
	return b

# ── Tabs ──────────────────────────────────────────────────────────────────────

func _make_tab_btn(txt: String, x: float) -> Button:
	var b := Button.new()
	b.text = txt
	b.flat = true
	b.size = Vector2(63, 24)
	b.position = Vector2(x, 0)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.add_theme_font_size_override("font_size", 11)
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
	for i: int in 2:
		var btn: Button = _tab_session_btn if i == 0 else _tab_stats_btn
		if btn == null:
			continue
		var active := (_active_tab == i)
		var sb := StyleBoxFlat.new()
		sb.content_margin_left = 0
		sb.content_margin_right = 0
		sb.content_margin_top = 0
		sb.content_margin_bottom = 0
		sb.set_corner_radius_all(11)
		if active:
			sb.bg_color = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.22)
			sb.border_width_bottom = 2
			sb.border_color = ACCENT
		else:
			sb.bg_color = Color(0.0, 0.0, 0.0, 0.0)
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_stylebox_override("hover", sb)
		btn.add_theme_stylebox_override("pressed", sb)
		btn.add_theme_color_override("font_color", TEXT_BRIGHT if active else DIM)

# ── AI stats view ─────────────────────────────────────────────────────────────

func _build_stats_view() -> void:
	_stats_view = Control.new()
	_stats_view.position = Vector2(0, HEADER_H)
	_stats_view.size = Vector2(PANEL_W, PANEL_H - HEADER_H)
	_stats_view.visible = false
	add_child(_stats_view)

	var bg := ColorRect.new()
	bg.color = BG_COL
	bg.size = _stats_view.size
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	_stats_view.add_child(bg)

	_stats_empty = Label.new()
	_stats_empty.text = "No AI history yet.\n\nThis worker's stats will appear\nafter it completes its first session."
	_stats_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_stats_empty.add_theme_color_override("font_color", DIM)
	_stats_empty.add_theme_font_size_override("font_size", 12)
	_stats_empty.size = Vector2(PANEL_W - PAD * 2.0, 120)
	_stats_empty.position = Vector2(PAD, 190)
	_stats_empty.visible = false
	_stats_view.add_child(_stats_empty)

	_stats_body = Control.new()
	_stats_body.size = _stats_view.size
	_stats_view.add_child(_stats_body)

	# ── Identity card ─────────────────────────────────────────────────────────
	_card(_stats_body, PAD, 12, PANEL_W - PAD * 2.0, 66)
	_card_title(_stats_body, "IDENTITY", CARD_X, 22)
	_st_role = _mk_label(_stats_body, "Role: ---", CARD_X, 40, CARD_CONTENT_W, 11, TEXT_BRIGHT)
	_st_age = _mk_label(_stats_body, "---", CARD_X, 57, CARD_CONTENT_W, 10, DIM)

	# ── Wellbeing card ────────────────────────────────────────────────────────
	_card(_stats_body, PAD, 88, PANEL_W - PAD * 2.0, 100)
	_card_title(_stats_body, "WELLBEING", CARD_X, 98)
	_st_mood = _mk_label(_stats_body, "---", CARD_X, 115, CARD_CONTENT_W - 60, 13, ACCENT)
	_st_wb_delta = _make_delta_label(_stats_body, 116)
	_st_wb_delta.add_theme_font_size_override("font_size", 12)
	_st_wellbeing_bar = _make_bar(_stats_body, CARD_X, 140, CARD_CONTENT_W, 10, Color("#00cc88"))
	_st_wellbeing_fill = _st_wellbeing_bar["fill_style"] as StyleBoxFlat
	_st_needs = _mk_label(_stats_body, "", CARD_X, 160, CARD_CONTENT_W, 10, DIM)

	# ── Drives card ───────────────────────────────────────────────────────────
	var drives_h := 38.0 + BotSelf.DRIVE_KEYS.size() * 36.0
	_card(_stats_body, PAD, 198, PANEL_W - PAD * 2.0, drives_h)
	_card_title(_stats_body, "DRIVES", CARD_X, 208)
	var drive_colors: Dictionary = {
		"purpose": Color("#00e5ff"), "mastery": Color("#9500ff"),
		"integrity": Color("#00ffaa"), "connection": Color("#ff0077"),
	}
	var dy := 232.0
	for drive: String in BotSelf.DRIVE_KEYS:
		var dcol: Color = drive_colors.get(drive, ACCENT)
		var lbl := _mk_label(_stats_body, drive.capitalize(), CARD_X, dy,
			CARD_CONTENT_W - 76, 11, Color(dcol.r, dcol.g, dcol.b, 0.95))
		var dlt := _make_delta_label(_stats_body, dy)
		var bar := _make_bar(_stats_body, CARD_X, dy + 18, CARD_CONTENT_W, 8, dcol)
		_st_drive_bars[drive] = {"label": lbl, "bar": bar, "delta": dlt}
		dy += 36.0

	# ── Activity card ─────────────────────────────────────────────────────────
	var act_y := 198.0 + drives_h + 10.0
	_card(_stats_body, PAD, act_y, PANEL_W - PAD * 2.0, 142)
	_card_title(_stats_body, "ACTIVITY", CARD_X, act_y + 10)
	var ay := act_y + 32.0
	_st_goals = _mk_label(_stats_body, "Goals completed: 0", CARD_X, ay, CARD_CONTENT_W, 11, TEXT_COL)
	_st_requests = _mk_label(_stats_body, "API requests: 0", CARD_X, ay + 20, CARD_CONTENT_W, 11, TEXT_COL)
	_st_tokens = _mk_label(_stats_body, "Tokens used: 0", CARD_X, ay + 40, CARD_CONTENT_W, 11, TEXT_COL)
	_st_cost = _mk_label(_stats_body, "Cost: ---", CARD_X, ay + 60, CARD_CONTENT_W, 11, TEXT_COL)
	_st_last = _mk_label(_stats_body, "Last active: never", CARD_X, ay + 80, CARD_CONTENT_W, 11, DIM)

## A small right-aligned label for the "+N since last session" deltas.
func _make_delta_label(parent: Node, y: float) -> Label:
	var lbl := Label.new()
	lbl.add_theme_color_override("font_color", DIM)
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lbl.size = Vector2(72, 14)
	lbl.position = Vector2(PANEL_W - PAD - CARD_PAD - 72, y)
	parent.add_child(lbl)
	return lbl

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
	_st_mood.text = bs.mood().capitalize()
	_set_bar(_st_wellbeing_bar, float(wb_val))
	_st_wellbeing_fill.bg_color = _health_color(float(wb_val) / 100.0)
	var wb_delta: float = bs.wellbeing() - bs.prev_wellbeing()
	_st_wb_delta.text = _delta_str(wb_delta, has_base)
	_st_wb_delta.add_theme_color_override("font_color", _delta_color(wb_delta, has_base))
	_st_needs.text = "wellbeing " + str(wb_val) + " / 100   ·   restore " \
		+ (bs.lowest_drive() as String).capitalize()

	for drive: String in BotSelf.DRIVE_KEYS:
		if not _st_drive_bars.has(drive):
			continue
		var refs: Dictionary = _st_drive_bars[drive]
		var v: int = int(bs.drives[drive])
		(refs["label"] as Label).text = drive.capitalize() + "  —  " + str(v)
		_set_bar(refs["bar"] as Dictionary, float(v))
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
	if _state_style:
		_state_style.bg_color = Color(state_col.r, state_col.g, state_col.b, 0.13)
		_state_style.border_color = Color(state_col.r, state_col.g, state_col.b, 0.45)
	task_label.text = data.get("task", "---")
	_set_bar(progress_bar, float(data.get("progress", 0.0)) * 100.0)

	var executor := _controller.get_executor()
	if _model_lbl:
		var model := executor.get_bot_model(current_bot_id)
		var tools_on: bool = executor.tools_enabled(current_bot_id)
		var mode_str := executor.get_mode(current_bot_id)
		_model_lbl.text = model + ("  [tools/" + mode_str + "]" if tools_on else "")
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
	if not _context_bar.is_empty():
		_set_bar(_context_bar, ctx_pct * 100.0)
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
		_chat_display.text = "[color=" + HINT_COL + "]> No messages yet.\n> Type a prompt below.[/color]"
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
	if _chat_display.text.begins_with("[color=" + HINT_COL):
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
	_chat_display.text = "[color=" + HINT_COL + "]> Chat cleared.[/color]"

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
