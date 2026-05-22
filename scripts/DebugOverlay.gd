extends Node

# F1 toggles this overlay. Left column: bot states + game log. Right column: per-bot AI traffic.

var canvas: CanvasLayer
var panel: Control
var state_label: Label
var log_label: Label
var _ai_log_display: TextEdit
var _bot_tab_row: Control
var _ai_selected_bot: String = ""
var _known_bots: Array[String] = []
var _last_ai_log_size: int = -1
var is_open := false

func _ready() -> void:
	canvas = CanvasLayer.new()
	canvas.layer = 50
	add_child(canvas)

	panel = Control.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.visible = false
	canvas.add_child(panel)

	_build_ui()

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.0, 0.03, 0.08, 0.93)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(bg)

	var left_bg := ColorRect.new()
	left_bg.color = Color("#050d1a")
	left_bg.size = Vector2(400, 680)
	left_bg.position = Vector2(0, 40)
	left_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(left_bg)

	var right_bg := ColorRect.new()
	right_bg.color = Color("#030a12")
	right_bg.size = Vector2(876, 680)
	right_bg.position = Vector2(404, 40)
	right_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(right_bg)

	# Header bar
	var hdr := ColorRect.new()
	hdr.color = Color("#00ccff").darkened(0.85)
	hdr.size = Vector2(1280, 40)
	hdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(hdr)

	var hdr_title := Label.new()
	hdr_title.text = "[ DEBUG CONSOLE ]   Press F1 to close"
	hdr_title.add_theme_color_override("font_color", Color("#00ccff"))
	hdr_title.add_theme_font_size_override("font_size", 14)
	hdr_title.position = Vector2(12, 10)
	hdr_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(hdr_title)

	var close := Button.new()
	close.text = "CLOSE [F1]"
	close.size = Vector2(100, 30)
	close.position = Vector2(1170, 5)
	close.pressed.connect(toggle)
	panel.add_child(close)

	# ── Left column: Bot States ───────────────────────────────────────────────

	var states_hdr := Label.new()
	states_hdr.text = "BOT STATES"
	states_hdr.add_theme_color_override("font_color", Color("#ffaa00"))
	states_hdr.add_theme_font_size_override("font_size", 13)
	states_hdr.position = Vector2(12, 48)
	states_hdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(states_hdr)

	var states_div := ColorRect.new()
	states_div.color = Color("#ffaa00").darkened(0.7)
	states_div.size = Vector2(380, 1)
	states_div.position = Vector2(12, 66)
	states_div.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(states_div)

	state_label = Label.new()
	state_label.add_theme_color_override("font_color", Color("#88aabb"))
	state_label.add_theme_font_size_override("font_size", 12)
	state_label.position = Vector2(12, 72)
	state_label.size = Vector2(380, 290)
	state_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	state_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(state_label)

	# ── Left column: Game Log ─────────────────────────────────────────────────

	var game_log_hdr := Label.new()
	game_log_hdr.text = "GAME LOG"
	game_log_hdr.add_theme_color_override("font_color", Color("#ffaa00"))
	game_log_hdr.add_theme_font_size_override("font_size", 13)
	game_log_hdr.position = Vector2(12, 370)
	game_log_hdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(game_log_hdr)

	var game_log_div := ColorRect.new()
	game_log_div.color = Color("#ffaa00").darkened(0.7)
	game_log_div.size = Vector2(380, 1)
	game_log_div.position = Vector2(12, 388)
	game_log_div.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(game_log_div)

	log_label = Label.new()
	log_label.add_theme_color_override("font_color", Color("#336644"))
	log_label.add_theme_font_size_override("font_size", 11)
	log_label.position = Vector2(12, 394)
	log_label.size = Vector2(380, 310)
	log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	log_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(log_label)

	# ── Right column: AI Traffic ──────────────────────────────────────────────

	var ai_hdr := Label.new()
	ai_hdr.text = "AI TRAFFIC   (select text → Ctrl+C to copy)"
	ai_hdr.add_theme_color_override("font_color", Color("#ffaa00"))
	ai_hdr.add_theme_font_size_override("font_size", 13)
	ai_hdr.position = Vector2(416, 48)
	ai_hdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(ai_hdr)

	var ai_div := ColorRect.new()
	ai_div.color = Color("#ffaa00").darkened(0.7)
	ai_div.size = Vector2(856, 1)
	ai_div.position = Vector2(416, 66)
	ai_div.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(ai_div)

	_bot_tab_row = Control.new()
	_bot_tab_row.position = Vector2(416, 70)
	_bot_tab_row.size = Vector2(856, 28)
	panel.add_child(_bot_tab_row)

	var tab_div := ColorRect.new()
	tab_div.color = Color("#00ccff").darkened(0.7)
	tab_div.size = Vector2(856, 1)
	tab_div.position = Vector2(416, 100)
	tab_div.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(tab_div)

	_ai_log_display = TextEdit.new()
	_ai_log_display.editable = false
	_ai_log_display.context_menu_enabled = true
	_ai_log_display.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_ai_log_display.position = Vector2(416, 103)
	_ai_log_display.size = Vector2(856, 606)
	_ai_log_display.add_theme_font_size_override("font_size", 11)
	_ai_log_display.add_theme_color_override("font_color", Color("#668888"))
	var te_style := StyleBoxFlat.new()
	te_style.bg_color = Color("#030a12")
	_ai_log_display.add_theme_stylebox_override("normal", te_style)
	_ai_log_display.add_theme_stylebox_override("focus", te_style)
	panel.add_child(_ai_log_display)

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_F1:
			toggle()
			get_viewport().set_input_as_handled()

func toggle() -> void:
	is_open = !is_open
	panel.visible = is_open

func _rebuild_bot_tabs() -> void:
	for child in _bot_tab_row.get_children():
		child.queue_free()
	var x := 0
	for bot_id: String in GameManager.bots:
		var btn := Button.new()
		btn.text = bot_id
		btn.size = Vector2(110, 26)
		btn.position = Vector2(x, 0)
		btn.add_theme_font_size_override("font_size", 11)
		if bot_id == _ai_selected_bot:
			btn.add_theme_color_override("font_color", Color("#00ccff"))
		else:
			btn.add_theme_color_override("font_color", Color("#334455"))
		var cb := func(bid: String) -> void:
			_ai_selected_bot = bid
			_last_ai_log_size = -1
			_rebuild_bot_tabs()
		btn.pressed.connect(cb.bind(bot_id))
		_bot_tab_row.add_child(btn)
		x += 114

func _scroll_ai_log_to_bottom() -> void:
	var vsb := _ai_log_display.get_v_scroll_bar()
	vsb.value = vsb.max_value

func _process(_delta: float) -> void:
	if not is_open:
		return

	# Refresh bot states
	var text: String = ""
	for bot_id: String in GameManager.bots:
		var bot: Dictionary = GameManager.bots[bot_id]
		var state_name: String = GameManager.get_state_name(bot.get("state", 0))
		var node_ref: Node3D = bot.get("node") as Node3D
		var gpos3: Vector3 = node_ref.global_position if is_instance_valid(node_ref) else Vector3.ZERO
		text += "%s\n  state : %s\n  pos   : (%.1f, %.1f, %.1f)\n  task  : %s\n  prog  : %.0f%%\n\n" % [
			bot_id, state_name,
			gpos3.x, gpos3.y, gpos3.z,
			str(bot.get("task", "---")),
			float(bot.get("progress", 0.0)) * 100.0,
		]
	state_label.text = text

	# Refresh game log (last 20 lines)
	var lines: Array[String] = GameManager.log_lines
	var start: int = max(0, lines.size() - 20)
	log_label.text = "\n".join(lines.slice(start))

	# Check if bot list changed → rebuild tabs
	var current_bots: Array[String] = []
	for bid: String in GameManager.bots:
		current_bots.append(bid)
	if current_bots != _known_bots:
		_known_bots = current_bots
		if _ai_selected_bot.is_empty() or not (_ai_selected_bot in _known_bots):
			_ai_selected_bot = _known_bots[0] if not _known_bots.is_empty() else ""
		_rebuild_bot_tabs()
		_last_ai_log_size = -1

	# Refresh AI traffic display
	if _ai_selected_bot.is_empty():
		if _ai_log_display.text != "(no bots registered yet)":
			_ai_log_display.text = "(no bots registered yet)"
		return
	var bot_log: Array = GameManager.ai_logs.get(_ai_selected_bot, [])
	var log_size: int = bot_log.size()
	if log_size != _last_ai_log_size:
		_last_ai_log_size = log_size
		_ai_log_display.text = "\n\n".join(bot_log) if not bot_log.is_empty() else \
			"(no AI traffic yet for " + _ai_selected_bot + " — send a message to this bot)"
		_scroll_ai_log_to_bottom.call_deferred()
