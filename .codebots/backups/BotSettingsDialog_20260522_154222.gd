class_name BotSettingsDialog
extends CanvasLayer

var _bot_name: String = ""
var _project_id: String = ""
var _pending_action: String = ""

var _name_lbl: Label
var _model_lbl: Label
var _model_picker: ModelPicker
var _tools_check: CheckBox
var _autonomous_check: CheckBox
var _max_cost_input: SpinBox
var _color_btn: ColorPickerButton
var _delete_room_btn: Button
var _danger_row: Control
var _confirm_row: Control
var _confirm_lbl: Label

func _ready() -> void:
	layer = 30
	visible = false
	_build()

func show_for_bot(bot_name: String) -> void:
	_bot_name = bot_name
	_pending_action = ""
	_name_lbl.text = bot_name

	var cur_model := ""
	var tools_on := false
	var autonomous_on := false
	var worker_uid := ""
	var max_auto_cost := 0.05
	var cur_color := "#00ccff"
	for w: Dictionary in GameData.workers:
		if w.get("name", "") == bot_name:
			cur_model = w.get("model", "")
			cur_color = w.get("color", "#00ccff")
			tools_on = w.get("tools_enabled", false)
			autonomous_on = w.get("autonomous_enabled", false)
			worker_uid = w.get("id", "")
			var mc_raw: Variant = w.get("max_auto_cost", 0.05)
			if mc_raw is float:
				max_auto_cost = mc_raw as float
			elif mc_raw is int:
				max_auto_cost = float(mc_raw as int)
			break

	# Find the project this worker is assigned to
	_project_id = ""
	for p: Dictionary in GameData.projects:
		if p.get("worker_id", "") == worker_uid:
			_project_id = p.get("id", "")
			break

	if not cur_model.is_empty():
		_model_picker.select_model_by_id(cur_model)
	_model_lbl.text = cur_model if not cur_model.is_empty() else "(none set)"
	_color_btn.color = Color(cur_color)
	_tools_check.button_pressed = tools_on
	_autonomous_check.button_pressed = autonomous_on
	_max_cost_input.value = max_auto_cost
	_delete_room_btn.disabled = _project_id.is_empty()

	_danger_row.visible = true
	_confirm_row.visible = false
	visible = true

# ── Build ─────────────────────────────────────────────────────────────────────

func _build() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.0, 0.06, 0.78)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var W := 520
	var H := 530
	var panel := Control.new()
	panel.size = Vector2(W, H)
	panel.position = Vector2((1280 - W) / 2, (720 - H) / 2)
	add_child(panel)

	var bg := ColorRect.new()
	bg.color = Color("#0c0b1e")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_child(bg)

	var border_glow := ColorRect.new()
	border_glow.color = Color(0.0, 0.9, 1.0, 0.18)
	border_glow.size = Vector2(6, H)
	panel.add_child(border_glow)

	var border := ColorRect.new()
	border.color = Color("#00e5ff")
	border.size = Vector2(2, H)
	panel.add_child(border)

	# Header
	var hdr := ColorRect.new()
	hdr.color = Color("#0e0c22")
	hdr.size = Vector2(W, 46)
	panel.add_child(hdr)
	var hdr_line := ColorRect.new()
	hdr_line.color = Color(0.0, 0.9, 1.0, 0.5)
	hdr_line.size = Vector2(W, 1)
	hdr_line.position = Vector2(0, 46)
	panel.add_child(hdr_line)

	_name_lbl = Label.new()
	_name_lbl.text = "BOT"
	_name_lbl.add_theme_color_override("font_color", Color("#00e5ff"))
	_name_lbl.add_theme_font_size_override("font_size", 14)
	_name_lbl.position = Vector2(36, 13)
	panel.add_child(_name_lbl)

	var gear_lbl := Label.new()
	gear_lbl.text = "⚙"
	gear_lbl.add_theme_color_override("font_color", Color(0.0, 0.9, 1.0, 0.6))
	gear_lbl.add_theme_font_size_override("font_size", 14)
	gear_lbl.position = Vector2(14, 13)
	panel.add_child(gear_lbl)

	var x_btn := Button.new()
	x_btn.text = "✕"
	x_btn.flat = true
	x_btn.size = Vector2(28, 28)
	x_btn.position = Vector2(W - 36, 9)
	x_btn.add_theme_color_override("font_color", Color("#1e3044"))
	x_btn.pressed.connect(func() -> void: self.visible = false)
	panel.add_child(x_btn)

	var y := 58.0

	# AI Model
	_section_label(panel, "AI Model", y, W)
	y += 22.0

	_model_lbl = Label.new()
	_model_lbl.text = "(none)"
	_model_lbl.add_theme_color_override("font_color", UITheme.TEXT_MID)
	_model_lbl.add_theme_font_size_override("font_size", 10)
	_model_lbl.position = Vector2(16, y)
	panel.add_child(_model_lbl)
	y += 18.0

	_model_picker = ModelPicker.new()
	_model_picker.size = Vector2(W - 32, 30)
	_model_picker.position = Vector2(16, y)
	panel.add_child(_model_picker)
	y += 38.0

	var model_hint := Label.new()
	model_hint.text = "★ = Featured  ·  Set your OpenRouter key in ⚙ Settings to load all models"
	model_hint.add_theme_color_override("font_color", UITheme.TEXT_MID)
	model_hint.add_theme_font_size_override("font_size", 10)
	model_hint.position = Vector2(16, y)
	panel.add_child(model_hint)
	y += 28.0

	# Accent Color
	_section_label(panel, "Room Color", y, W)
	y += 22.0

	_color_btn = ColorPickerButton.new()
	_color_btn.size = Vector2(120, 28)
	_color_btn.position = Vector2(16, y)
	_color_btn.text = "Pick color"
	panel.add_child(_color_btn)
	y += 38.0

	var color_hint := Label.new()
	color_hint.text = "Click to change the room accent color."
	color_hint.add_theme_color_override("font_color", UITheme.TEXT_MID)
	color_hint.add_theme_font_size_override("font_size", 10)
	color_hint.position = Vector2(16, y)
	panel.add_child(color_hint)
	y += 26.0

	# Tool Use
	_section_label(panel, "Tool Use", y, W)
	y += 22.0

	_tools_check = CheckBox.new()
	_tools_check.text = "Enable tools  (read file, write file, list directory)"
	_tools_check.add_theme_font_size_override("font_size", 11)
	_tools_check.position = Vector2(16, y)
	_tools_check.size = Vector2(W - 32, 26)
	panel.add_child(_tools_check)
	y += 30.0

	var tools_hint := Label.new()
	tools_hint.text = "Allows the bot to read and write files in its project folder."
	tools_hint.add_theme_color_override("font_color", UITheme.TEXT_MID)
	tools_hint.add_theme_font_size_override("font_size", 10)
	tools_hint.position = Vector2(16, y)
	panel.add_child(tools_hint)
	y += 26.0

	# Autonomy
	_section_label(panel, "Autonomy", y, W)
	y += 22.0

	_autonomous_check = CheckBox.new()
	_autonomous_check.text = "Autonomous — bot acts on its own when idle"
	_autonomous_check.add_theme_font_size_override("font_size", 11)
	_autonomous_check.position = Vector2(16, y)
	_autonomous_check.size = Vector2(W - 32, 26)
	panel.add_child(_autonomous_check)
	y += 28.0

	var auto_hint := Label.new()
	auto_hint.text = "Off = user-controlled: the bot runs only when you prompt it."
	auto_hint.add_theme_color_override("font_color", UITheme.TEXT_MID)
	auto_hint.add_theme_font_size_override("font_size", 10)
	auto_hint.position = Vector2(16, y)
	panel.add_child(auto_hint)
	y += 24.0

	var cost_row := Control.new()
	cost_row.position = Vector2(16, y)
	cost_row.size = Vector2(W - 32, 26)
	panel.add_child(cost_row)

	var cost_lbl := Label.new()
	cost_lbl.text = "Max auto-trigger cost:"
	cost_lbl.add_theme_font_size_override("font_size", 11)
	cost_lbl.add_theme_color_override("font_color", Color("#7799bb"))
	cost_lbl.position = Vector2(0, 4)
	cost_row.add_child(cost_lbl)

	_max_cost_input = SpinBox.new()
	_max_cost_input.min_value = 0.0
	_max_cost_input.max_value = 10.0
	_max_cost_input.step = 0.01
	_max_cost_input.value = 0.05
	_max_cost_input.prefix = "$"
	_max_cost_input.suffix = "/hr"
	_max_cost_input.size = Vector2(120, 26)
	_max_cost_input.position = Vector2(W - 32 - 120, 0)
	cost_row.add_child(_max_cost_input)
	y += 32.0

	var cost_hint := Label.new()
	cost_hint.text = "Bot skips auto-triggers once hourly spend passes this amount."
	cost_hint.add_theme_color_override("font_color", Color("#4a7090"))
	cost_hint.add_theme_font_size_override("font_size", 10)
	cost_hint.position = Vector2(16, y)
	panel.add_child(cost_hint)
	y += 26.0

	# Save / Cancel
	var save_btn := Button.new()
	save_btn.text = "SAVE"
	save_btn.size = Vector2(120, 34)
	save_btn.position = Vector2(W - 240, y)
	save_btn.pressed.connect(_save)
	UITheme.style_action_button(save_btn, Color("#00e5ff"))
	panel.add_child(save_btn)

	var cancel_btn := Button.new()
	cancel_btn.text = "CANCEL"
	cancel_btn.flat = true
	cancel_btn.size = Vector2(100, 34)
	cancel_btn.position = Vector2(W - 112, y)
	cancel_btn.pressed.connect(func() -> void: self.visible = false)
	panel.add_child(cancel_btn)
	y += 50.0

	# ── Danger Zone ───────────────────────────────────────────────────────────
	var sep_line := ColorRect.new()
	sep_line.color = Color("#330808")
	sep_line.size = Vector2(W - 20, 1)
	sep_line.position = Vector2(10, y)
	panel.add_child(sep_line)

	var danger_lbl := Label.new()
	danger_lbl.text = "DANGER ZONE"
	danger_lbl.add_theme_color_override("font_color", Color("#aa1133"))
	danger_lbl.add_theme_font_size_override("font_size", 10)
	danger_lbl.position = Vector2(16, y + 5)
	panel.add_child(danger_lbl)
	y += 24.0

	# Normal danger row
	_danger_row = Control.new()
	_danger_row.position = Vector2(0, y)
	_danger_row.size = Vector2(W, 34)
	panel.add_child(_danger_row)

	var remove_worker_btn := Button.new()
	remove_worker_btn.text = "REMOVE WORKER"
	remove_worker_btn.size = Vector2(160, 30)
	remove_worker_btn.position = Vector2(16, 0)
	remove_worker_btn.add_theme_color_override("font_color", Color("#ff1040"))
	remove_worker_btn.add_theme_font_size_override("font_size", 11)
	remove_worker_btn.pressed.connect(func() -> void: _show_confirm("remove_worker"))
	_danger_row.add_child(remove_worker_btn)

	_delete_room_btn = Button.new()
	_delete_room_btn.text = "DELETE ROOM"
	_delete_room_btn.size = Vector2(140, 30)
	_delete_room_btn.position = Vector2(W - 156, 0)
	_delete_room_btn.add_theme_color_override("font_color", Color("#ff5500"))
	_delete_room_btn.add_theme_font_size_override("font_size", 11)
	_delete_room_btn.pressed.connect(func() -> void: _show_confirm("remove_project"))
	_danger_row.add_child(_delete_room_btn)

	# Confirm row (hidden until an action is requested)
	_confirm_row = Control.new()
	_confirm_row.position = Vector2(0, y)
	_confirm_row.size = Vector2(W, 34)
	_confirm_row.visible = false
	panel.add_child(_confirm_row)

	_confirm_lbl = Label.new()
	_confirm_lbl.text = "Are you sure?"
	_confirm_lbl.add_theme_color_override("font_color", Color("#ff1040"))
	_confirm_lbl.add_theme_font_size_override("font_size", 11)
	_confirm_lbl.position = Vector2(16, 6)
	_confirm_row.add_child(_confirm_lbl)

	var yes_btn := Button.new()
	yes_btn.text = "YES, DO IT"
	yes_btn.size = Vector2(100, 30)
	yes_btn.position = Vector2(W - 216, 0)
	yes_btn.add_theme_color_override("font_color", Color("#ff1040"))
	yes_btn.add_theme_font_size_override("font_size", 11)
	yes_btn.pressed.connect(_execute_confirm)
	_confirm_row.add_child(yes_btn)

	var no_btn := Button.new()
	no_btn.text = "CANCEL"
	no_btn.flat = true
	no_btn.size = Vector2(100, 30)
	no_btn.position = Vector2(W - 112, 0)
	no_btn.pressed.connect(_cancel_confirm)
	_confirm_row.add_child(no_btn)

# ── Confirm flow ──────────────────────────────────────────────────────────────

func _show_confirm(action: String) -> void:
	_pending_action = action
	match action:
		"remove_worker":
			_confirm_lbl.text = "Remove worker '" + _bot_name + "'?  Room stays empty."
		"remove_project":
			_confirm_lbl.text = "Delete this room and project?  Worker stays."
	_danger_row.visible = false
	_confirm_row.visible = true

func _cancel_confirm() -> void:
	_pending_action = ""
	_danger_row.visible = true
	_confirm_row.visible = false

func _execute_confirm() -> void:
	match _pending_action:
		"remove_worker":
			if not _bot_name.is_empty():
				GameManager.push_log("Removed worker: " + _bot_name)
				GameData.remove_worker(_bot_name)
		"remove_project":
			if not _project_id.is_empty():
				GameManager.push_log("Deleted project: " + _project_id)
				GameData.remove_project(_project_id)
	_pending_action = ""
	visible = false

# ── Save ──────────────────────────────────────────────────────────────────────

func _save() -> void:
	var new_model := _model_picker.get_selected_model_id()
	if not _bot_name.is_empty():
		GameData.update_worker_model(_bot_name, new_model)
		GameData.update_worker_color(_bot_name, _color_btn.color.to_html(false))
		GameData.update_worker_tools(_bot_name, _tools_check.button_pressed)
		GameData.update_worker_config(_bot_name, "autonomous_enabled", _autonomous_check.button_pressed)
		GameData.update_worker_config(_bot_name, "max_auto_cost", _max_cost_input.value)
		var tools_str := "on" if _tools_check.button_pressed else "off"
		GameManager.push_log(_bot_name + " → model: " + new_model + "  tools: " + tools_str)
	visible = false

# ── Helpers ───────────────────────────────────────────────────────────────────

func _section_label(parent: Control, text: String, y: float, panel_w: int) -> void:
	var bg := ColorRect.new()
	bg.color = Color("#0e0c22")
	bg.size = Vector2(panel_w - 20, 22)
	bg.position = Vector2(10, y)
	parent.add_child(bg)
	var sep := ColorRect.new()
	sep.color = Color(0.0, 0.9, 1.0, 0.45)
	sep.size = Vector2(panel_w - 20, 1)
	sep.position = Vector2(10, y + 22)
	parent.add_child(sep)
	var lbl := Label.new()
	lbl.text = text.to_upper()
	lbl.add_theme_color_override("font_color", Color("#00e5ff"))
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.position = Vector2(16, y + 5)
	parent.add_child(lbl)
