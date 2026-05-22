class_name WriteConfirmDialog
extends CanvasLayer

signal confirmed
signal confirmed_all(risk: String)
signal canceled

const RISK_COLORS: Dictionary = {
	"critical": Color("#ff1040"),
	"high": Color("#ff5500"),
	"medium": Color("#ffaa00"),
	"low": Color("#00ffaa"),
}

var _title_lbl: Label
var _path_lbl: Label
var _risk_lbl: Label
var _preview: TextEdit
var _approve_all_btn: Button
var _current_risk: String = "medium"

func _ready() -> void:
	layer = 40
	_build()

func _build() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.02, 0.0, 0.06, 0.78)
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	var panel := Control.new()
	panel.size = Vector2(520, 450)
	panel.position = Vector2((1280 - 520) / 2, (720 - 450) / 2)
	add_child(panel)

	var bg := ColorRect.new()
	bg.color = Color("#0c0b1e")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.add_child(bg)

	var border_glow := ColorRect.new()
	border_glow.color = Color(1.0, 0.0, 0.47, 0.18)
	border_glow.size = Vector2(6, 450)
	panel.add_child(border_glow)

	var border := ColorRect.new()
	border.color = Color("#ff0077")
	border.size = Vector2(2, 450)
	panel.add_child(border)

	_title_lbl = Label.new()
	_title_lbl.text = "Confirm File Write"
	_title_lbl.add_theme_color_override("font_color", Color("#ff0077"))
	_title_lbl.add_theme_font_size_override("font_size", 16)
	_title_lbl.position = Vector2(14, 10)
	panel.add_child(_title_lbl)

	_risk_lbl = Label.new()
	_risk_lbl.text = "MEDIUM RISK"
	_risk_lbl.add_theme_color_override("font_color", Color("#ffcc00"))
	_risk_lbl.add_theme_font_size_override("font_size", 11)
	_risk_lbl.position = Vector2(360, 14)
	_risk_lbl.size = Vector2(146, 18)
	panel.add_child(_risk_lbl)

	_path_lbl = Label.new()
	_path_lbl.add_theme_color_override("font_color", Color("#8ecae6"))
	_path_lbl.add_theme_font_size_override("font_size", 11)
	_path_lbl.position = Vector2(14, 40)
	_path_lbl.size = Vector2(492, 20)
	panel.add_child(_path_lbl)

	_preview = TextEdit.new()
	_preview.editable = false
	_preview.size = Vector2(492, 310)
	_preview.position = Vector2(14, 70)
	panel.add_child(_preview)

	var approve_btn := Button.new()
	approve_btn.text = "APPROVE"
	approve_btn.size = Vector2(120, 34)
	approve_btn.position = Vector2(14, 410)
	approve_btn.add_theme_font_size_override("font_size", 12)
	approve_btn.pressed.connect(func() -> void: confirmed.emit(); queue_free())
	UITheme.style_action_button(approve_btn, Color("#00ffaa"))
	panel.add_child(approve_btn)

	_approve_all_btn = Button.new()
	_approve_all_btn.text = "APPROVE ALL HIGH"
	_approve_all_btn.size = Vector2(160, 34)
	_approve_all_btn.position = Vector2(144, 410)
	_approve_all_btn.add_theme_font_size_override("font_size", 11)
	_approve_all_btn.add_theme_color_override("font_color", Color("#ffaa00"))
	_approve_all_btn.pressed.connect(func() -> void:
		confirmed_all.emit(_current_risk)
		queue_free())
	panel.add_child(_approve_all_btn)

	var reject_btn := Button.new()
	reject_btn.text = "REJECT"
	reject_btn.flat = true
	reject_btn.size = Vector2(120, 34)
	reject_btn.position = Vector2(386, 410)
	reject_btn.add_theme_font_size_override("font_size", 12)
	reject_btn.pressed.connect(func() -> void: canceled.emit(); queue_free())
	panel.add_child(reject_btn)

func show_write(path: String, preview: String, title: String = "Confirm File Write",
		risk: String = "medium") -> void:
	_current_risk = risk
	_title_lbl.text = title
	_path_lbl.text = "Path: " + path
	_preview.text = preview
	# Color risk badge
	var risk_col: Color = RISK_COLORS.get(risk, Color("#ffcc00"))
	_risk_lbl.text = risk.to_upper() + " RISK"
	_risk_lbl.add_theme_color_override("font_color", risk_col)
	# Show approve-all only for non-critical risks
	_approve_all_btn.visible = (risk != "critical")
	_approve_all_btn.text = "APPROVE ALL " + risk.to_upper()
	_approve_all_btn.add_theme_color_override("font_color", risk_col)
	visible = true
