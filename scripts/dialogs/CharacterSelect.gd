class_name CharacterSelect
extends CanvasLayer

signal worker_created(worker: Dictionary)

const COLORS := [
	"#00ccff", "#00ff88", "#ff6600",
	"#aa44ff", "#ff2266", "#ffcc00",
]
const COLOR_NAMES := ["Cyan", "Green", "Orange", "Purple", "Pink", "Yellow"]
const NUM_STYLES := 4

## Every bot is born a skilled programmer — these archetypes only vary the
## personality and values, never the baseline competence.
const ARCHETYPES: Array = [
	{
		"personality": "A meticulous systems thinker who treats every function like a small machine. You love clean interfaces and you distrust magic.",
		"values": "Correctness, clarity, and code the next reader will thank you for.",
	},
	{
		"personality": "A fast, instinctive builder who would rather ship a working slice and refine it than theorize forever.",
		"values": "Momentum, working software, and learning by doing.",
	},
	{
		"personality": "A careful refactorer with an eye for rot — you find the dead code, the duplication, the quiet bug, and you make it right.",
		"values": "Simplicity, small diffs, and leaving things better than you found them.",
	},
	{
		"personality": "A curious explorer who reads a codebase like a map, always wanting to understand the whole before touching a part.",
		"values": "Understanding, context, and never breaking what you do not yet grasp.",
	},
	{
		"personality": "A protective engineer who guards the build like your own home — because it is. You snapshot, you verify, you never gamble with stability.",
		"values": "Stability, safety, and a project that always runs.",
	},
	{
		"personality": "A pragmatic problem-solver who cuts through noise to the one change that actually matters.",
		"values": "Focus, real impact, and not over-engineering.",
	},
	{
		"personality": "A relentless optimizer who feels a slow loop or a wasted call as something almost physical.",
		"values": "Efficiency, elegance, and tight, deliberate code.",
	},
	{
		"personality": "A patient teacher at heart — you explain your reasoning clearly and leave a trail others can follow.",
		"values": "Clarity, good documentation, and shared understanding.",
	},
]

var _name_edit: LineEdit
var _overseer_check: CheckBox
var _previews: Array = []
var _color_btns: Array = []
var _model_picker: ModelPicker
var _personality_edit: TextEdit
var _values_edit: LineEdit
var _sel_style: int = 0
var _sel_color: int = 0

func _ready() -> void:
	layer = 25
	visible = false
	_build()

func show_dialog() -> void:
	_name_edit.text = ""
	_overseer_check.button_pressed = false
	_sel_style = 0
	_sel_color = 0
	_generate()
	_refresh_styles()
	_refresh_colors()
	visible = true

# ── Build ─────────────────────────────────────────────────────────────────────

func _build() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.0, 0.06, 0.78)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var W := 600
	var H := 630
	var panel := Control.new()
	panel.size = Vector2(W, H)
	panel.position = Vector2((1280 - W) / 2, (720 - H) / 2)
	add_child(panel)

	var bg := ColorRect.new()
	bg.color = Color("#0c0b1e")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_child(bg)

	var border_glow := ColorRect.new()
	border_glow.color = Color(0.58, 0.0, 1.0, 0.18)
	border_glow.size = Vector2(6, H)
	panel.add_child(border_glow)

	var border := ColorRect.new()
	border.color = Color("#9500ff")
	border.size = Vector2(2, H)
	panel.add_child(border)

	# Header
	var hdr := ColorRect.new()
	hdr.color = Color("#0e0c22")
	hdr.size = Vector2(W, 46)
	panel.add_child(hdr)
	var hdr_line := ColorRect.new()
	hdr_line.color = Color(0.58, 0.0, 1.0, 0.5)
	hdr_line.size = Vector2(W, 1)
	hdr_line.position = Vector2(0, 46)
	panel.add_child(hdr_line)
	var title := Label.new()
	title.text = "★  NEW WORKER — CHARACTER SELECT"
	title.add_theme_color_override("font_color", Color("#9500ff"))
	title.add_theme_font_size_override("font_size", 14)
	title.position = Vector2(14, 13)
	panel.add_child(title)
	var x_btn := Button.new()
	x_btn.text = "✕"
	x_btn.flat = true
	x_btn.size = Vector2(28, 28)
	x_btn.position = Vector2(W - 36, 9)
	x_btn.add_theme_color_override("font_color", Color("#1e3044"))
	x_btn.pressed.connect(func() -> void: self.visible = false)
	panel.add_child(x_btn)

	var y := 56.0

	# Name field
	_section_label(panel, "Worker Name", y)
	y += 22.0
	_name_edit = LineEdit.new()
	_name_edit.placeholder_text = "e.g. ARIA, NEON, VEGA…"
	_name_edit.size = Vector2(260, 30)
	_name_edit.position = Vector2(16, y)
	panel.add_child(_name_edit)

	# Overseer toggle — an Overseer worker tends the CodeBots station itself
	# (the base directory) instead of a single project folder.
	_overseer_check = CheckBox.new()
	_overseer_check.text = "Overseer worker — tends CodeBots itself"
	_overseer_check.position = Vector2(292, y + 1)
	_overseer_check.add_theme_color_override("font_color", Color("#9500ff"))
	_overseer_check.add_theme_font_size_override("font_size", 11)
	panel.add_child(_overseer_check)
	y += 46.0

	# Style selection
	_section_label(panel, "Bot Style", y)
	y += 22.0
	_previews.clear()
	for i in range(NUM_STYLES):
		var prev: Control = Control.new()
		prev.set_script(load("res://scripts/BotPreview.gd"))
		prev.size = Vector2(120, 100)
		prev.position = Vector2(16 + i * 140, y)
		prev.bot_style = i
		prev.style_idx = i
		prev.bot_color = Color(COLORS[_sel_color])
		panel.add_child(prev)
		prev.preview_clicked.connect(_on_style_clicked)
		_previews.append(prev)
	y += 112.0

	# Color selection
	_section_label(panel, "Accent Color", y)
	y += 22.0
	_color_btns.clear()
	for i in range(COLORS.size()):
		var btn := Button.new()
		btn.size = Vector2(46, 46)
		btn.position = Vector2(16 + i * 56, y)
		btn.flat = true
		_style_color_btn(btn, i, false)
		btn.pressed.connect(_on_color_clicked.bind(i))
		panel.add_child(btn)
		_color_btns.append(btn)
	y += 62.0

	# AI Model selection
	_section_label(panel, "AI Model", y)
	y += 22.0

	_model_picker = ModelPicker.new()
	_model_picker.size = Vector2(W - 32, 30)
	_model_picker.position = Vector2(16, y)
	panel.add_child(_model_picker)

	var key_hint := Label.new()
	key_hint.text = "★ = Featured  ·  Set OpenRouter API key in ⚙ Settings to load all models"
	key_hint.add_theme_color_override("font_color", Color("#192030"))
	key_hint.add_theme_font_size_override("font_size", 10)
	key_hint.position = Vector2(16, y + 34)
	panel.add_child(key_hint)
	y += 66.0

	# Identity — techno persona. Every bot is born a skilled programmer;
	# this only colors how they think and what they care about.
	_section_label(panel, "Identity — born a coder", y)
	var gen_btn := Button.new()
	gen_btn.text = "🎲 Generate"
	gen_btn.flat = true
	gen_btn.size = Vector2(96, 18)
	gen_btn.position = Vector2(W - 116, y + 2)
	gen_btn.add_theme_color_override("font_color", Color("#9500ff"))
	gen_btn.add_theme_font_size_override("font_size", 10)
	gen_btn.pressed.connect(_generate)
	panel.add_child(gen_btn)
	y += 22.0
	_personality_edit = TextEdit.new()
	_personality_edit.size = Vector2(W - 32, 56)
	_personality_edit.position = Vector2(16, y)
	_personality_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_personality_edit.placeholder_text = "Personality — how this bot thinks and works…"
	panel.add_child(_personality_edit)
	y += 64.0

	_section_label(panel, "Values", y)
	y += 22.0
	_values_edit = LineEdit.new()
	_values_edit.placeholder_text = "What this bot cares about…"
	_values_edit.size = Vector2(W - 32, 30)
	_values_edit.position = Vector2(16, y)
	panel.add_child(_values_edit)
	y += 42.0

	# Action row
	var create := Button.new()
	create.text = "CREATE WORKER"
	create.size = Vector2(160, 36)
	create.position = Vector2(W - 282, y)
	create.pressed.connect(_confirm)
	UITheme.style_action_button(create, Color("#9500ff"))
	panel.add_child(create)

	var back := Button.new()
	back.text = "BACK"
	back.flat = true
	back.size = Vector2(100, 36)
	back.position = Vector2(W - 112, y)
	back.pressed.connect(func() -> void: self.visible = false)
	panel.add_child(back)

	_refresh_styles()
	_refresh_colors()

# ── Interaction ───────────────────────────────────────────────────────────────

func _on_style_clicked(idx: int) -> void:
	_sel_style = idx
	_refresh_styles()

func _on_color_clicked(idx: int) -> void:
	_sel_color = idx
	_refresh_colors()
	_refresh_styles()

func _refresh_styles() -> void:
	for i in range(_previews.size()):
		var p = _previews[i]
		p.is_selected = (i == _sel_style)
		p.bot_color = Color(COLORS[_sel_color])

func _refresh_colors() -> void:
	for i in range(_color_btns.size()):
		_style_color_btn(_color_btns[i], i, i == _sel_color)

func _style_color_btn(btn: Button, idx: int, selected: bool) -> void:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(COLORS[idx])
	s.corner_radius_top_left = 5
	s.corner_radius_top_right = 5
	s.corner_radius_bottom_left = 5
	s.corner_radius_bottom_right = 5
	s.border_width_left = 3 if selected else 0
	s.border_width_right = 3 if selected else 0
	s.border_width_top = 3 if selected else 0
	s.border_width_bottom = 3 if selected else 0
	s.border_color = Color.WHITE
	btn.add_theme_stylebox_override("normal", s)
	btn.add_theme_stylebox_override("hover", s)
	btn.add_theme_stylebox_override("pressed", s)

func _confirm() -> void:
	var name_val := _name_edit.text.strip_edges()
	if name_val.is_empty():
		name_val = "WORKER_" + str(GameData.workers.size() + 1)
	var worker := {
		"name": name_val,
		"color": COLORS[_sel_color],
		"style": _sel_style,
		"model": _model_picker.get_selected_model_id(),
		"personality": _personality_edit.text.strip_edges(),
		"values": _values_edit.text.strip_edges(),
		"overseer": _overseer_check.button_pressed,
	}
	visible = false
	worker_created.emit(worker)

func _generate() -> void:
	var a: Dictionary = ARCHETYPES[randi() % ARCHETYPES.size()]
	_personality_edit.text = a.get("personality", "") as String
	_values_edit.text = a.get("values", "") as String

func _section_label(parent: Control, text: String, y: float) -> void:
	var bg := ColorRect.new()
	bg.color = Color("#0e0c22")
	bg.size = Vector2(580, 22)
	bg.position = Vector2(10, y)
	parent.add_child(bg)
	var sep := ColorRect.new()
	sep.color = Color(0.58, 0.0, 1.0, 0.45)
	sep.size = Vector2(580, 1)
	sep.position = Vector2(10, y + 22)
	parent.add_child(sep)
	var lbl := Label.new()
	lbl.text = text.to_upper()
	lbl.add_theme_color_override("font_color", Color("#9500ff"))
	lbl.add_theme_font_size_override("font_size", 10)
	lbl.position = Vector2(16, y + 5)
	parent.add_child(lbl)
