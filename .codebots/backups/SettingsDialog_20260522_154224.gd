class_name SettingsDialog
extends CanvasLayer

var _dir_edit: LineEdit
var _key_edit: LineEdit
var _fast_picker: ModelPicker
var _smart_picker: ModelPicker

func _ready() -> void:
	layer = 20
	visible = false
	_build()

func show_dialog() -> void:
	_dir_edit.text = GameData.settings.get("projects_base_dir", "")
	_key_edit.text = GameData.settings.get("openrouter_api_key", "")
	if _fast_picker:
		_fast_picker.select_model_by_id(GameData.settings.get("model_fast", ""))
	if _smart_picker:
		_smart_picker.select_model_by_id(GameData.settings.get("model_smart", ""))
	visible = true

# ── Build UI ──────────────────────────────────────────────────────────────────

func _build() -> void:
	var backdrop := _backdrop()
	add_child(backdrop)

	var panel := _panel(560, 470)
	add_child(panel)

	_hdr(panel, 560, "⚙  SETTINGS")

	var y := 56.0

	_lbl(panel, "Default Projects Base Directory", y)
	y += 22.0

	_dir_edit = LineEdit.new()
	_dir_edit.placeholder_text = "e.g. C:\\Users\\You\\Projects"
	_dir_edit.size = Vector2(428, 30)
	_dir_edit.position = Vector2(16, y)
	panel.add_child(_dir_edit)

	var browse := Button.new()
	browse.text = "Browse…"
	browse.size = Vector2(96, 30)
	browse.position = Vector2(448, y)
	browse.pressed.connect(_browse)
	panel.add_child(browse)
	y += 46.0

	_lbl(panel, "New project folders will be created here by default.", y, Color("#192030"), 11)
	y += 28.0

	_lbl(panel, "OpenRouter API Key", y)
	y += 22.0

	_key_edit = LineEdit.new()
	_key_edit.placeholder_text = "sk-or-v1-…"
	_key_edit.secret = true
	_key_edit.size = Vector2(528, 30)
	_key_edit.position = Vector2(16, y)
	panel.add_child(_key_edit)
	y += 46.0

	_lbl(panel, "Used to load AI models and run bot sessions via OpenRouter.", y, Color("#192030"), 11)
	y += 32.0

	# ── Phase-tiered models (optional overrides) ──────────────────────────────
	_lbl(panel, "Fast Model (overview / code-index / verify phases)", y)
	y += 22.0
	_fast_picker = ModelPicker.new()
	_fast_picker.size = Vector2(528, 30)
	_fast_picker.position = Vector2(16, y)
	panel.add_child(_fast_picker)
	y += 38.0

	_lbl(panel, "Smart Model (synthesis / final_plan / patch phases)", y)
	y += 22.0
	_smart_picker = ModelPicker.new()
	_smart_picker.size = Vector2(528, 30)
	_smart_picker.position = Vector2(16, y)
	panel.add_child(_smart_picker)
	y += 36.0

	_lbl(panel, "Leave blank to use each bot's configured model for all phases.", y, Color("#192030"), 11)
	y += 28.0

	_btns(panel, 560, y, "SAVE", _save, func() -> void: visible = false)

func _browse() -> void:
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.dir_selected.connect(func(d: String) -> void:
		_dir_edit.text = d
		fd.queue_free()
	)
	add_child(fd)
	fd.popup_centered(Vector2i(700, 500))

func _save() -> void:
	GameData.update_setting("projects_base_dir", _dir_edit.text.strip_edges())
	GameData.update_setting("openrouter_api_key", _key_edit.text.strip_edges())
	if _fast_picker:
		GameData.update_setting("model_fast", _fast_picker.get_selected_model_id())
	if _smart_picker:
		GameData.update_setting("model_smart", _smart_picker.get_selected_model_id())
	visible = false

# ── Shared helpers ────────────────────────────────────────────────────────────

func _backdrop() -> ColorRect:
	var r := ColorRect.new()
	r.color = Color(0.02, 0.0, 0.06, 0.78)
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_STOP
	return r

func _panel(w: int, h: int) -> Control:
	var p := Control.new()
	p.size = Vector2(w, h)
	p.position = Vector2((1280 - w) / 2, (720 - h) / 2)
	var bg := ColorRect.new()
	bg.color = Color("#0c0b1e")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	p.add_child(bg)
	var border_glow := ColorRect.new()
	border_glow.color = Color(0.0, 0.9, 1.0, 0.18)
	border_glow.size = Vector2(6, h)
	p.add_child(border_glow)
	var border := ColorRect.new()
	border.color = Color("#00e5ff")
	border.size = Vector2(2, h)
	p.add_child(border)
	return p

func _hdr(panel: Control, w: int, title: String) -> void:
	var hdr := ColorRect.new()
	hdr.color = Color("#0e0c22")
	hdr.size = Vector2(w, 46)
	panel.add_child(hdr)
	var hdr_line := ColorRect.new()
	hdr_line.color = Color(0.0, 0.9, 1.0, 0.5)
	hdr_line.size = Vector2(w, 1)
	hdr_line.position = Vector2(0, 46)
	panel.add_child(hdr_line)
	var lbl := Label.new()
	lbl.text = title
	lbl.add_theme_color_override("font_color", Color("#00e5ff"))
	lbl.add_theme_font_size_override("font_size", 15)
	lbl.position = Vector2(14, 12)
	panel.add_child(lbl)
	var x := Button.new()
	x.text = "✕"
	x.flat = true
	x.size = Vector2(28, 28)
	x.position = Vector2(w - 36, 9)
	x.add_theme_color_override("font_color", Color("#1e3044"))
	x.pressed.connect(func() -> void: self.visible = false)
	panel.add_child(x)

func _lbl(parent: Control, text: String, y: float,
		col := Color("#4a7090"), sz := 12) -> void:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", col)
	l.add_theme_font_size_override("font_size", sz)
	l.position = Vector2(16, y)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)

func _btns(parent: Control, panel_w: int, y: float,
		ok_text: String, ok_fn: Callable, cancel_fn: Callable) -> void:
	var ok := Button.new()
	ok.text = ok_text
	ok.size = Vector2(120, 34)
	ok.position = Vector2(panel_w - 240, y)
	ok.pressed.connect(ok_fn)
	UITheme.style_action_button(ok, Color("#00e5ff"))
	parent.add_child(ok)
	var cancel := Button.new()
	cancel.text = "CANCEL"
	cancel.flat = true
	cancel.size = Vector2(100, 34)
	cancel.position = Vector2(panel_w - 112, y)
	cancel.pressed.connect(cancel_fn)
	parent.add_child(cancel)
