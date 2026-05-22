class_name AddProjectDialog
extends CanvasLayer

signal request_char_select

var _name_edit: LineEdit
var _path_edit: LineEdit
var _worker_option: OptionButton
var _pending_worker: Dictionary = {}   # filled by receive_worker()
# While true, the folder path tracks the project name (<base>/<Name>).
# Set false once the user types a path or picks one via Browse.
var _path_auto: bool = true

func _ready() -> void:
	layer = 20
	visible = false
	_build()

func show_dialog() -> void:
	_name_edit.text = ""
	_path_edit.text = ""
	_path_auto = true
	_pending_worker = {}
	_populate_workers()
	visible = true

func receive_worker(worker: Dictionary) -> void:
	_pending_worker = worker
	_name_edit.text = ""
	_path_edit.text = ""
	_path_auto = true
	_populate_workers()
	# Select the new worker in the option button
	for i in range(_worker_option.item_count):
		if _worker_option.get_item_text(i) == worker.get("name", ""):
			_worker_option.selected = i
			break
	visible = true

# ── Build ─────────────────────────────────────────────────────────────────────

func _build() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.0, 0.06, 0.78)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var W := 560
	var H := 340
	var panel := Control.new()
	panel.size = Vector2(W, H)
	panel.position = Vector2((1280 - W) / 2, (720 - H) / 2)
	add_child(panel)

	var bg := ColorRect.new()
	bg.color = Color("#0c0b1e")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_child(bg)

	var border_glow := ColorRect.new()
	border_glow.color = Color(0.0, 1.0, 0.67, 0.18)
	border_glow.size = Vector2(6, H)
	panel.add_child(border_glow)

	var border := ColorRect.new()
	border.color = Color("#00ffaa")
	border.size = Vector2(2, H)
	panel.add_child(border)

	# Header
	var hdr := ColorRect.new()
	hdr.color = Color("#0e0c22")
	hdr.size = Vector2(W, 46)
	panel.add_child(hdr)
	var hdr_line := ColorRect.new()
	hdr_line.color = Color(0.0, 1.0, 0.67, 0.5)
	hdr_line.size = Vector2(W, 1)
	hdr_line.position = Vector2(0, 46)
	panel.add_child(hdr_line)
	var title := Label.new()
	title.text = "✦  ADD PROJECT"
	title.add_theme_color_override("font_color", Color("#00ffaa"))
	title.add_theme_font_size_override("font_size", 15)
	title.position = Vector2(14, 12)
	panel.add_child(title)
	var x_btn := Button.new()
	x_btn.text = "✕"
	x_btn.flat = true
	x_btn.size = Vector2(28, 28)
	x_btn.position = Vector2(W - 36, 9)
	x_btn.add_theme_color_override("font_color", Color("#1e3044"))
	x_btn.pressed.connect(func() -> void: self.visible = false)
	panel.add_child(x_btn)

	var y := 58.0

	# Project Name
	_section_label(panel, "Project Name", y, W)
	y += 22.0
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "e.g. MY_APP, API_SERVICE…"
	_name_edit.size = Vector2(W - 32, 30)
	_name_edit.position = Vector2(16, y)
	_name_edit.text_changed.connect(_on_name_changed)
	panel.add_child(_name_edit)
	y += 44.0

	# Folder Path
	_section_label(panel, "Project Folder", y, W)
	y += 22.0
	_path_edit = LineEdit.new()
	_path_edit.placeholder_text = "Auto-set from project name — or Browse to override…"
	_path_edit.size = Vector2(W - 128, 30)
	_path_edit.position = Vector2(16, y)
	_path_edit.text_changed.connect(func(_t: String) -> void: _path_auto = false)
	panel.add_child(_path_edit)
	var browse := Button.new()
	browse.text = "Browse…"
	browse.size = Vector2(96, 30)
	browse.position = Vector2(W - 112, y)
	browse.pressed.connect(_browse)
	panel.add_child(browse)
	y += 44.0

	# Worker selection
	_section_label(panel, "Assign Worker", y, W)
	y += 22.0
	_worker_option = OptionButton.new()
	_worker_option.size = Vector2(W - 144, 30)
	_worker_option.position = Vector2(16, y)
	panel.add_child(_worker_option)
	var new_w_btn := Button.new()
	new_w_btn.text = "+ New Worker"
	new_w_btn.size = Vector2(108, 30)
	new_w_btn.position = Vector2(W - 124, y)
	new_w_btn.pressed.connect(_request_new_worker)
	panel.add_child(new_w_btn)
	y += 52.0

	# Action row
	var create := Button.new()
	create.text = "ADD PROJECT"
	create.size = Vector2(140, 36)
	create.position = Vector2(W - 260, y)
	create.pressed.connect(_confirm)
	UITheme.style_action_button(create, Color("#00ffaa"))
	panel.add_child(create)
	var cancel := Button.new()
	cancel.text = "CANCEL"
	cancel.flat = true
	cancel.size = Vector2(100, 36)
	cancel.position = Vector2(W - 112, y)
	cancel.pressed.connect(func() -> void: self.visible = false)
	panel.add_child(cancel)

	_populate_workers()

# ── Workers ───────────────────────────────────────────────────────────────────

func _populate_workers() -> void:
	_worker_option.clear()
	var has_pending := not _pending_worker.is_empty()
	if has_pending:
		_worker_option.add_item(_pending_worker.get("name", "NEW WORKER"))
	for w: Dictionary in GameData.workers:
		if has_pending and w.get("id", "") == _pending_worker.get("id", ""):
			continue  # already shown above
		var label: String = w.get("name", "?")
		var proj_id: String = w.get("current_project_id", "")
		if proj_id != "":
			label += "  [busy]"
		_worker_option.add_item(label)

func _request_new_worker() -> void:
	visible = false
	request_char_select.emit()

# ── Actions ───────────────────────────────────────────────────────────────────

func _browse() -> void:
	var fd := FileDialog.new()
	fd.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.dir_selected.connect(func(d: String) -> void:
		_path_edit.text = d
		_path_auto = false
		fd.queue_free()
	)
	add_child(fd)
	fd.popup_centered(Vector2i(700, 500))

## Live-updates the folder preview as the user types the project name, unless
## they have already overridden the path manually.
func _on_name_changed(new_text: String) -> void:
	if _path_auto:
		_path_edit.text = _derive_path(new_text)

## Builds <base>/<sanitized name>. Returns "" for an empty name.
func _derive_path(proj_name: String) -> String:
	var clean := proj_name.strip_edges().replace(" ", "_")
	for ch: String in ["\\", "/", ":", "*", "?", "\"", "<", ">", "|"]:
		clean = clean.replace(ch, "")
	if clean.is_empty():
		return ""
	return GameData.get_base_dir().path_join(clean)

func _confirm() -> void:
	var proj_name := _name_edit.text.strip_edges()
	if proj_name.is_empty():
		return
	var proj_path := _path_edit.text.strip_edges()
	if proj_path.is_empty():
		proj_path = _derive_path(proj_name)
	if proj_path.is_empty():
		return

	var worker_id := ""
	var new_bot_name := ""

	if not _pending_worker.is_empty():
		# New worker just created via CharacterSelect — register it now
		new_bot_name = str(_pending_worker.get("name", "WORKER"))
		var w: Dictionary = GameData.add_worker(
			new_bot_name,
			_pending_worker.get("color", "#00ccff"),
			int(_pending_worker.get("style", 0)),
			str(_pending_worker.get("model", "")),
			str(_pending_worker.get("personality", "")),
			str(_pending_worker.get("values", ""))
		)
		worker_id = w.get("id", "")
		_pending_worker = {}
	else:
		# Pick from existing workers (option index maps to GameData.workers)
		var idx: int = _worker_option.selected
		if idx >= 0 and idx < GameData.workers.size():
			worker_id = GameData.workers[idx].get("id", "")

	if worker_id.is_empty():
		return

	GameData.add_project(proj_name, proj_path, worker_id)

	# Seed the persistent self for a brand-new bot now that its world (the
	# project folder) exists. This is the bot's "birth".
	if not new_bot_name.is_empty():
		_seed_bot_self(new_bot_name, proj_path, proj_name)

	visible = false

## Write the initial self.json + birth memory for a newly created bot.
func _seed_bot_self(bot_name: String, folder: String, proj_name: String) -> void:
	if folder.is_empty():
		return
	var w := _find_worker(bot_name)
	var bs := BotSelf.load_or_create(folder, bot_name)
	bs.role = "skilled programmer"
	var personality: String = w.get("personality", "") as String
	var vals: String = w.get("values", "") as String
	if not personality.is_empty():
		bs.personality = personality
	if not vals.is_empty():
		bs.values = vals
	bs.origin = ("You came online inside the project '" + proj_name +
		"' — it is the world you live in and the work you tend.")
	bs.save()
	var mem := MemoryStream.load(folder, bot_name)
	mem.record("milestone",
		bot_name + " came online inside '" + proj_name +
		"', born a skilled programmer, ready to help.", 9, ["birth"])

func _find_worker(bot_name: String) -> Dictionary:
	for w: Dictionary in GameData.workers:
		if w.get("name", "") == bot_name:
			return w
	return {}

# ── Helpers ───────────────────────────────────────────────────────────────────

func _section_label(parent: Control, text: String, y: float, panel_w: int) -> void:
	var bg := ColorRect.new()
	bg.color = Color("#0e0c22")
	bg.size = Vector2(panel_w - 20, 22)
	bg.position = Vector2(10, y)
	parent.add_child(bg)
	var sep := ColorRect.new()
	sep.color = Color(0.0, 1.0, 0.67, 0.45)
	sep.size = Vector2(panel_w - 20, 1)
	sep.position = Vector2(10, y + 22)
	parent.add_child(sep)
	var lbl := Label.new()
	lbl.text = text.to_upper()
	lbl.add_theme_color_override("font_color", Color("#00ffaa"))
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.position = Vector2(16, y + 5)
	parent.add_child(lbl)
