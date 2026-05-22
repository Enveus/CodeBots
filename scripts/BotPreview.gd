extends Control

# Self-contained animated bot preview used in CharacterSelect.
# Handles its own click detection and selection highlight.

signal preview_clicked(style_idx: int)

const STYLE_NAMES := ["STANDARD", "SCOUT", "HEAVY", "DRONE"]

var bot_style: int = 0
var style_idx: int = 0
var bot_color: Color = Color("#00ccff")
var is_selected: bool = false
var anim_timer: float = 0.0

func _process(delta: float) -> void:
	anim_timer += delta
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		preview_clicked.emit(style_idx)

func _draw() -> void:
	var col := bot_color
	var dark := col.darkened(0.45)
	var c := size / 2.0

	# Background
	var bg := Color("#1a0d3a") if is_selected else Color("#08060f")
	draw_rect(Rect2(Vector2.ZERO, size), bg)
	if is_selected:
		# Outer glow + solid border
		draw_rect(Rect2(Vector2.ZERO, size), Color(col.r, col.g, col.b, 0.2), false, 4.0)
		draw_rect(Rect2(Vector2.ZERO, size), col, false, 1.5)
	else:
		draw_rect(Rect2(Vector2.ZERO, size), Color("#14102a"), false, 1.0)

	# Bot sprite
	match bot_style:
		0: _std(c, col, dark)
		1: _scout(c, col, dark)
		2: _heavy(c, col, dark)
		3: _drone(c, col, dark)

	# Style name
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(2, size.y - 4), STYLE_NAMES[bot_style],
		HORIZONTAL_ALIGNMENT_CENTER, size.x - 4, 9,
		Color("#00e5ff") if is_selected else Color("#2a1a4a"))

func _std(c: Vector2, col: Color, dark: Color) -> void:
	draw_rect(Rect2(c.x - 7, c.y + 8, 5, 10), dark)
	draw_rect(Rect2(c.x + 2, c.y + 8, 5, 10), dark)
	draw_rect(Rect2(c.x - 13, c.y - 4, 5, 10), dark)
	draw_rect(Rect2(c.x + 8, c.y - 4, 5, 10), dark)
	draw_rect(Rect2(c.x - 8, c.y - 6, 16, 16), col)
	draw_rect(Rect2(c.x - 6, c.y - 20, 12, 14), col)
	draw_rect(Rect2(c.x - 4, c.y - 17, 3, 3), Color.WHITE)
	draw_rect(Rect2(c.x + 1, c.y - 17, 3, 3), Color.WHITE)

func _scout(c: Vector2, col: Color, dark: Color) -> void:
	draw_rect(Rect2(c.x - 4, c.y + 9, 4, 14), dark)
	draw_rect(Rect2(c.x, c.y + 9, 4, 14), dark)
	draw_rect(Rect2(c.x - 11, c.y - 4, 3, 12), dark)
	draw_rect(Rect2(c.x + 8, c.y - 4, 3, 12), dark)
	draw_rect(Rect2(c.x - 6, c.y - 6, 12, 16), col)
	draw_rect(Rect2(c.x - 5, c.y - 23, 10, 18), col)
	draw_rect(Rect2(c.x - 4, c.y - 19, 8, 2), col.lightened(0.4))

func _heavy(c: Vector2, col: Color, dark: Color) -> void:
	draw_rect(Rect2(c.x - 9, c.y + 8, 7, 8), dark)
	draw_rect(Rect2(c.x + 2, c.y + 8, 7, 8), dark)
	draw_rect(Rect2(c.x - 16, c.y - 4, 7, 14), dark)
	draw_rect(Rect2(c.x + 9, c.y - 4, 7, 14), dark)
	draw_rect(Rect2(c.x - 10, c.y - 6, 20, 14), col)
	draw_rect(Rect2(c.x - 8, c.y - 20, 16, 14), col)
	draw_rect(Rect2(c.x - 6, c.y - 17, 5, 4), Color.WHITE)
	draw_rect(Rect2(c.x + 1, c.y - 17, 5, 4), Color.WHITE)

func _drone(c: Vector2, col: Color, dark: Color) -> void:
	var bob := sin(anim_timer * 3.0) * 2.0
	var bc := Vector2(c.x, c.y + bob - 4)
	draw_circle(Vector2(c.x, c.y + 14 + bob * 0.3), 6, col.darkened(0.7))
	draw_circle(bc, 14, col)
	draw_arc(bc, 14, 0, TAU, 32, dark, 1.5)
	draw_circle(bc, 8, col.darkened(0.2))
	draw_circle(bc + Vector2(0, -1), 5, Color("#88ccff"))
	draw_circle(bc + Vector2(0, -1), 3, Color.WHITE)
	draw_line(bc + Vector2(-5, -12), bc + Vector2(-8, -19), dark, 2.0)
	draw_line(bc + Vector2(5, -12), bc + Vector2(8, -19), dark, 2.0)
	draw_circle(bc + Vector2(-8, -19), 2, col)
	draw_circle(bc + Vector2(8, -19), 2, col)
