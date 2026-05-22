extends CanvasLayer

# ── State ─────────────────────────────────────────────────────────────────────
var _project_data: Dictionary = {}
var _confirming_delete: bool = false

# ── UI refs ───────────────────────────────────────────────────────────────────
var _name_lbl:       Label
var _path_lbl:       Label
var _worker_lbl:     Label
var _status_lbl:     Label
var _delete_btn:     Button
var _confirm_bar:    Control
var _confirm_yes:    Button
var _confirm_no:     Button
var _warn_lbl:       Label

func _ready() -> void:
	layer = 30
	visible = false
	_build()

func show_for_room(project_data: Dictionary) -> void:
	_project_data    = project_data
	_confirming_delete = false
	_refresh()
	visible = true

func _refresh() -> void:
	var proj_name: String = _project_data.get("name", "Unnamed Project") as String
	var folder:    String = _project_data.get("folder_path", "(no path set)") as String
	var worker_id: String = _project_data.get("worker_id", "") as String

	_name_lbl.text = proj_name.to_upper()

	# Truncate long paths for display
	_path_lbl.text = folder if folder.length() <= 52 else "…" + folder.right(49)

	if worker_id.is_empty():
		_worker_lbl.text = "Unassigned"
		_status_lbl.text = "EMPTY"
		_status_lbl.add_theme_color_override("font_color", Color("#ffaa00"))
		_delete_btn.text = "⚠  DELETE ROOM"
	else:
		var worker: Dictionary = GameData.get_worker(worker_id)
		var wname: String = worker.get("name", worker_id) as String
		_worker_lbl.text = wname
		_status_lbl.text = "OCCUPIED"
		_status_lbl.add_theme_color_override("font_color", Color("#00ff44"))
		_delete_btn.text = "⚠  DELETE ROOM + WORKER"

	# Show the exact folder that will be trashed in the confirm bar
	if _warn_lbl:
		var short_folder: String = folder if folder.length() <= 45 else "…" + folder.right(42)
		_warn_lbl.text = "Move to trash: " + short_folder

	# The Overseer Office is permanent — its room can never be deleted.
	if _project_data.get("is_overseer", false):
		_delete_btn.text = "◆  PERMANENT — OVERSEER OFFICE"
		_delete_btn.disabled = true
	else:
		_delete_btn.disabled = false

	_set_confirming(false)

# ── Build ─────────────────────────────────────────────────────────────────────

func _build() -> void:
	# Dim backdrop
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.0, 0.0, 0.05, 0.72)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	backdrop.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and (e as InputEventMouseButton).pressed:
			if not _confirming_delete:
				visible = false)
	add_child(backdrop)

	var W := 480
	var H := 310
	var panel := Control.new()
	panel.size    = Vector2(W, H)
	panel.position = Vector2((1280 - W) / 2.0, (720 - H) / 2.0)
	add_child(panel)

	# Panel background
	var bg := ColorRect.new()
	bg.color = Color("#0c0b1e")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_child(bg)

	# Left accent bar
	var bar := ColorRect.new()
	bar.color = Color("#ff2244")
	bar.size  = Vector2(4, H)
	panel.add_child(bar)

	# Top glow
	var glow := ColorRect.new()
	glow.color    = Color(1.0, 0.13, 0.27, 0.12)
	glow.size     = Vector2(W, 48)
	panel.add_child(glow)

	# Header label
	var hdr := Label.new()
	hdr.text = "ROOM DETAILS"
	hdr.add_theme_color_override("font_color", Color("#ff2244"))
	hdr.add_theme_font_size_override("font_size", 15)
	hdr.position = Vector2(16, 14)
	panel.add_child(hdr)

	# Close ✕
	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.flat = true
	close_btn.size = Vector2(32, 32)
	close_btn.position = Vector2(W - 38, 8)
	close_btn.add_theme_color_override("font_color", Color("#886688"))
	close_btn.pressed.connect(func() -> void: visible = false)
	panel.add_child(close_btn)

	# Divider
	var div := ColorRect.new()
	div.color    = Color("#ff2244")
	div.size     = Vector2(W - 16, 1)
	div.position = Vector2(8, 46)
	panel.add_child(div)

	# Info rows
	var y := 60.0
	_name_lbl   = _info_row(panel, "PROJECT", "", y);          y += 36.0
	_status_lbl = _info_row(panel, "STATUS",  "", y);          y += 36.0
	_worker_lbl = _info_row(panel, "WORKER",  "", y);          y += 36.0
	_path_lbl   = _info_row(panel, "FOLDER",  "", y);          y += 46.0

	# ── Delete button ─────────────────────────────────────────────────────────
	_delete_btn = Button.new()
	_delete_btn.size     = Vector2(W - 32, 36)
	_delete_btn.position = Vector2(16, y)
	_delete_btn.add_theme_color_override("font_color", Color("#ff2244"))
	_delete_btn.add_theme_font_size_override("font_size", 13)
	UITheme.style_action_button(_delete_btn, Color("#ff2244"))
	_delete_btn.pressed.connect(_on_delete_pressed)
	panel.add_child(_delete_btn)
	y += 46.0

	# ── Confirmation bar (hidden until delete clicked) ─────────────────────────
	_confirm_bar = Control.new()
	_confirm_bar.size     = Vector2(W - 32, 36)
	_confirm_bar.position = Vector2(16, y)
	_confirm_bar.visible  = false
	panel.add_child(_confirm_bar)

	var confirm_bg := ColorRect.new()
	confirm_bg.color = Color(0.35, 0.02, 0.05, 0.85)
	confirm_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_confirm_bar.add_child(confirm_bg)

	_warn_lbl = Label.new()
	_warn_lbl.text = "Move to trash: (no path)"
	_warn_lbl.add_theme_color_override("font_color", Color("#ffaa00"))
	_warn_lbl.add_theme_font_size_override("font_size", 12)
	_warn_lbl.position = Vector2(8, 10)
	_warn_lbl.size = Vector2(W - 32 - 230, 28)
	_warn_lbl.clip_text = true
	_confirm_bar.add_child(_warn_lbl)

	_confirm_yes = Button.new()
	_confirm_yes.text     = "Yes, trash it"
	_confirm_yes.size     = Vector2(110, 26)
	_confirm_yes.position = Vector2(W - 32 - 220, 5)
	_confirm_yes.add_theme_color_override("font_color", Color("#ff4444"))
	_confirm_yes.pressed.connect(func() -> void: _do_delete(true))
	_confirm_bar.add_child(_confirm_yes)

	_confirm_no = Button.new()
	_confirm_no.text     = "Keep folder"
	_confirm_no.size     = Vector2(100, 26)
	_confirm_no.position = Vector2(W - 32 - 106, 5)
	_confirm_no.add_theme_color_override("font_color", Color("#00ffaa"))
	_confirm_no.pressed.connect(func() -> void: _do_delete(false))
	_confirm_bar.add_child(_confirm_no)

# ── Helpers ───────────────────────────────────────────────────────────────────

func _info_row(parent: Control, key: String, val: String, y: float) -> Label:
	var key_lbl := Label.new()
	key_lbl.text = key
	key_lbl.add_theme_color_override("font_color", Color("#446688"))
	key_lbl.add_theme_font_size_override("font_size", 11)
	key_lbl.position = Vector2(16, y)
	parent.add_child(key_lbl)

	var val_lbl := Label.new()
	val_lbl.text = val
	val_lbl.add_theme_color_override("font_color", Color("#ccddee"))
	val_lbl.add_theme_font_size_override("font_size", 13)
	val_lbl.position = Vector2(110, y - 1)
	val_lbl.size     = Vector2(350, 28)
	val_lbl.clip_text = true
	parent.add_child(val_lbl)

	# Row separator
	var sep := ColorRect.new()
	sep.color    = Color(1.0, 1.0, 1.0, 0.04)
	sep.size     = Vector2(parent.size.x - 16, 1)
	sep.position = Vector2(8, y + 26)
	parent.add_child(sep)

	return val_lbl

func _set_confirming(on: bool) -> void:
	_confirming_delete = on
	_confirm_bar.visible = on
	_delete_btn.visible  = not on

func _on_delete_pressed() -> void:
	if _project_data.get("is_overseer", false):
		return  # the Overseer Office cannot be deleted
	var folder: String = _project_data.get("folder_path", "") as String
	if folder.is_empty() or not DirAccess.dir_exists_absolute(folder):
		# No folder to ask about — just delete the project record
		_do_delete(false)
	else:
		_set_confirming(true)

func _do_delete(delete_folder: bool) -> void:
	var pid: String = _project_data.get("id", "") as String
	if not pid.is_empty():
		GameData.remove_project(pid, delete_folder)
	visible = false
