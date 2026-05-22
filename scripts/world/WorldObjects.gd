class_name WorldObjects
extends Node2D

## Manages all in-world visualization objects for a Room.
## Each object represents a real agent work concept as a drawn widget.

const WIDGET_H := 18.0
const WIDGET_W := 52.0
const COL_GAP := 4.0
const ROW_GAP := 3.0

# Colors
const C_BG       := Color("#0a1828")
const C_BORDER    := Color("#1a3050")
const C_TEXT      := Color("#7ab8d4")
const C_TEXT_DIM  := Color("#2a4860")
const C_OK        := Color("#00cc88")
const C_WARN      := Color("#ffbb33")
const C_ERR       := Color("#ff4444")
const C_ACTIVE    := Color("#00ccff")
const C_PENDING   := Color("#8855ff")

var _room_size: Vector2 = Vector2(220, 190)
var _accent: Color = C_ACTIVE
var _bot_id: String = ""
var _bot: Node2D = null

# Widget state (updated by signal callbacks)
var task_status: String = ""
var task_id: String = ""
var active_tool: String = ""
var last_tool_ts: float = 0.0
var validation_pass: bool = true
var has_pending_approval: bool = false
var pending_patch_plan: String = ""
var alert_message: String = ""
var alert_ts: float = 0.0
var workflow_phase: String = ""
var file_activity: Array = []   # recent file paths touched
var diff_preview: String = ""

var _anim_timer: float = 0.0

func _ready() -> void:
	# Listen for events from MessageBus
	if MessageBus.has_signal("tool_called"):
		MessageBus.connect("tool_called", _on_tool_called)
	if MessageBus.has_signal("task_state_changed"):
		MessageBus.connect("task_state_changed", _on_task_state_changed)
	if MessageBus.has_signal("approval_needed"):
		MessageBus.connect("approval_needed", _on_approval_needed)
	if MessageBus.has_signal("validation_complete"):
		MessageBus.connect("validation_complete", _on_validation_complete)
	if MessageBus.has_signal("patch_plan_created"):
		MessageBus.connect("patch_plan_created", _on_patch_plan_created)

func setup(bot_id: String, room_size: Vector2, accent: Color) -> void:
	_bot_id = bot_id
	_room_size = room_size
	_accent = accent
	z_index = 2  # Draw above furniture

func set_bot(b: Node2D) -> void:
	_bot = b

func _process(delta: float) -> void:
	_anim_timer += delta
	queue_redraw()

func _on_tool_called(bot_id: String, tool_name: String) -> void:
	if bot_id != _bot_id:
		return
	active_tool = tool_name
	last_tool_ts = Time.get_unix_time_from_system()
	# Track file activity
	if "file" in tool_name or "read" in tool_name or "write" in tool_name or "patch" in tool_name:
		if not tool_name in file_activity:
			file_activity.append(tool_name)
			if file_activity.size() > 5:
				file_activity.pop_front()
	if "validation" in tool_name or "verify" in tool_name:
		workflow_phase = "verifying"
	elif "patch" in tool_name or "apply" in tool_name:
		workflow_phase = "applying"
	elif "plan" in tool_name or "manifest" in tool_name:
		workflow_phase = "planning"
	elif "symbol" in tool_name or "list" in tool_name or "read" in tool_name:
		workflow_phase = "inspecting"
	_move_bot_for_tool(tool_name)

func _move_bot_for_tool(tool_name: String) -> void:
	if _bot == null:
		return
	var inner_start_x: float = _room_size.x - (WIDGET_W * 2 + COL_GAP + 8.0)
	var col1_cx: float = inner_start_x + WIDGET_W * 0.5
	var col2_cx: float = inner_start_x + WIDGET_W * 1.5 + COL_GAP
	var row1_cy: float = 40.0 + WIDGET_H * 0.5
	var row2_cy: float = row1_cy + WIDGET_H + ROW_GAP
	var row3_cy: float = row2_cy + WIDGET_H + ROW_GAP
	var row4_cy: float = row3_cy + WIDGET_H + ROW_GAP

	var dest := Vector2.ZERO
	if "task" in tool_name or "goal" in tool_name or "delegate" in tool_name:
		dest = Vector2(col1_cx, row1_cy)      # Task Board
	elif "symbol" in tool_name or "list_dir" in tool_name or "file_info" in tool_name or "index" in tool_name:
		dest = Vector2(col2_cx, row1_cy)      # File Tree
	elif "workbench" in tool_name or "workflow" in tool_name or "plan" in tool_name or "manifest" in tool_name:
		dest = Vector2(col1_cx, row2_cy)      # Workbench
	elif "patch" in tool_name or "apply" in tool_name or "diff" in tool_name or "propose" in tool_name:
		dest = Vector2(col2_cx, row2_cy)      # Diff Terminal
	elif "valid" in tool_name or "verify" in tool_name or "test" in tool_name or "replay" in tool_name:
		dest = Vector2(col1_cx, row3_cy)      # Test Console
	elif "memory" in tool_name or "bot_note" in tool_name or "persona" in tool_name or "failure" in tool_name:
		dest = Vector2(col2_cx, row3_cy)      # Memory Archive
	elif "approval" in tool_name or "approve" in tool_name or "reject" in tool_name:
		dest = Vector2(col1_cx, row4_cy)      # Approval Desk
	else:
		return
	_bot.call("move_to", dest)

func _on_task_state_changed(task_id_param: String, status: String) -> void:
	task_id = task_id_param
	task_status = status

func _on_approval_needed(bot_id: String, context: String) -> void:
	if bot_id != _bot_id:
		return
	has_pending_approval = true
	alert_message = "Approval needed: " + context.left(40)
	alert_ts = Time.get_unix_time_from_system()

func _on_validation_complete(passed: bool, summary: String) -> void:
	validation_pass = passed
	alert_message = summary.left(50)
	alert_ts = Time.get_unix_time_from_system()

func _on_patch_plan_created(plan_id: String, status: String) -> void:
	pending_patch_plan = plan_id
	if status == "pending":
		has_pending_approval = true
	elif status in ["approved", "applied", "rejected"]:
		has_pending_approval = false

func _draw() -> void:
	# Calculate layout — 2 columns of widgets in bottom-right of room
	var inner_start_x: float = _room_size.x - (WIDGET_W * 2 + COL_GAP + 8.0)
	var inner_start_y: float = 40.0  # below name bar
	var col1_x: float = inner_start_x
	var col2_x: float = inner_start_x + WIDGET_W + COL_GAP

	# Row positions
	var row1_y: float = inner_start_y
	var row2_y: float = inner_start_y + WIDGET_H + ROW_GAP
	var row3_y: float = row2_y + WIDGET_H + ROW_GAP
	var row4_y: float = row3_y + WIDGET_H + ROW_GAP

	# Task Board (col1, row1)
	_draw_task_board(Rect2(col1_x, row1_y, WIDGET_W, WIDGET_H))
	# File Tree (col2, row1)
	_draw_file_tree(Rect2(col2_x, row1_y, WIDGET_W, WIDGET_H))
	# Bot Workbench (col1, row2)
	_draw_workbench(Rect2(col1_x, row2_y, WIDGET_W, WIDGET_H))
	# Diff Terminal (col2, row2)
	_draw_diff_terminal(Rect2(col2_x, row2_y, WIDGET_W, WIDGET_H))
	# Test Console (col1, row3)
	_draw_test_console(Rect2(col1_x, row3_y, WIDGET_W, WIDGET_H))
	# Memory Archive (col2, row3)
	_draw_memory_archive(Rect2(col2_x, row3_y, WIDGET_W, WIDGET_H))
	# Approval Desk (col1, row4) — only visible when needed
	if has_pending_approval:
		_draw_approval_desk(Rect2(col1_x, row4_y, WIDGET_W, WIDGET_H))
	# Alert Panel (col2, row4)
	if not alert_message.is_empty():
		var age := Time.get_unix_time_from_system() - alert_ts
		if age < 8.0:
			_draw_alert(Rect2(col2_x, row4_y, WIDGET_W, WIDGET_H))

func _widget_base(rect: Rect2, label: String, dot_color: Color) -> void:
	draw_rect(rect, C_BG)
	draw_rect(rect, C_BORDER, false, 1.0)
	# Label text
	draw_string(ThemeDB.fallback_font, rect.position + Vector2(3, 10), label,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 7, C_TEXT_DIM)
	# Status dot
	draw_circle(rect.position + Vector2(rect.size.x - 6, 6), 3.0, dot_color)

func _draw_task_board(rect: Rect2) -> void:
	var dot := C_TEXT_DIM
	if task_status == "in_progress":
		dot = _pulse(C_ACTIVE)
	elif task_status == "blocked":
		dot = C_ERR
	elif task_status == "completed":
		dot = C_OK
	elif task_status == "waiting_approval":
		dot = C_WARN
	_widget_base(rect, "TASKS", dot)
	if not task_id.is_empty():
		var short_id := task_id.right(8) if task_id.length() > 8 else task_id
		draw_string(ThemeDB.fallback_font, rect.position + Vector2(3, rect.size.y - 4),
			short_id, HORIZONTAL_ALIGNMENT_LEFT, -1, 6, C_TEXT)

func _draw_file_tree(rect: Rect2) -> void:
	var dot := C_TEXT_DIM
	if not file_activity.is_empty():
		var age := Time.get_unix_time_from_system() - last_tool_ts
		if age < 3.0:
			dot = _pulse(Color("#44aaff"))
	_widget_base(rect, "FILES", dot)
	# Show mini bars for file activity
	var bar_w: float = (rect.size.x - 6.0) / 5.0
	for i: int in range(mini(file_activity.size(), 5)):
		var bx: float = rect.position.x + 3.0 + float(i) * bar_w
		var bh: float = 3.0 + float(i % 3) * 1.5
		draw_rect(Rect2(bx, rect.position.y + rect.size.y - bh - 3, bar_w - 1, bh), C_ACTIVE.darkened(0.4))

func _draw_workbench(rect: Rect2) -> void:
	var dot := C_TEXT_DIM
	if not active_tool.is_empty():
		var age := Time.get_unix_time_from_system() - last_tool_ts
		if age < 5.0:
			dot = _pulse(C_ACTIVE)
	_widget_base(rect, "WORKBENCH", dot)
	if not workflow_phase.is_empty():
		draw_string(ThemeDB.fallback_font, rect.position + Vector2(3, rect.size.y - 4),
			workflow_phase.left(9), HORIZONTAL_ALIGNMENT_LEFT, -1, 6, C_TEXT)

func _draw_diff_terminal(rect: Rect2) -> void:
	var dot := C_TEXT_DIM
	if not pending_patch_plan.is_empty():
		dot = C_WARN
	_widget_base(rect, "DIFF", dot)
	if not pending_patch_plan.is_empty():
		draw_string(ThemeDB.fallback_font, rect.position + Vector2(3, rect.size.y - 4),
			"plan pending", HORIZONTAL_ALIGNMENT_LEFT, -1, 6, C_WARN.darkened(0.2))

func _draw_test_console(rect: Rect2) -> void:
	var dot := C_OK if validation_pass else C_ERR
	_widget_base(rect, "TESTS", dot)
	var status_text := "pass" if validation_pass else "FAIL"
	var text_col := C_OK if validation_pass else C_ERR
	draw_string(ThemeDB.fallback_font, rect.position + Vector2(3, rect.size.y - 4),
		status_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 6, text_col)

func _draw_memory_archive(rect: Rect2) -> void:
	_widget_base(rect, "MEMORY", C_TEXT_DIM)
	# Subtle pulse to show memory is alive
	var pulse := _pulse(C_PENDING.darkened(0.5))
	draw_circle(rect.position + Vector2(rect.size.x * 0.5, rect.size.y * 0.65), 2.5, pulse)

func _draw_approval_desk(rect: Rect2) -> void:
	# Bright flashing widget when approval is needed
	var blink := int(_anim_timer * 3) % 2 == 0
	var bg_col := C_WARN.darkened(0.7) if blink else C_BG
	draw_rect(rect, bg_col)
	draw_rect(rect, C_WARN, false, 1.5)
	draw_string(ThemeDB.fallback_font, rect.position + Vector2(3, 10),
		"APPROVAL", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, C_WARN)
	draw_string(ThemeDB.fallback_font, rect.position + Vector2(3, rect.size.y - 4),
		"needed", HORIZONTAL_ALIGNMENT_LEFT, -1, 6, C_WARN.lightened(0.2))

func _draw_alert(rect: Rect2) -> void:
	var age: float = Time.get_unix_time_from_system() - alert_ts
	var alpha: float = 1.0 - (age / 8.0)
	var col := C_OK if validation_pass else C_ERR
	draw_rect(rect, col.darkened(0.85))
	draw_rect(rect, Color(col.r, col.g, col.b, alpha), false, 1.0)
	draw_string(ThemeDB.fallback_font, rect.position + Vector2(3, 10),
		"ALERT", HORIZONTAL_ALIGNMENT_LEFT, -1, 7, Color(C_TEXT.r, C_TEXT.g, C_TEXT.b, alpha))
	draw_string(ThemeDB.fallback_font, rect.position + Vector2(3, rect.size.y - 4),
		alert_message.left(9), HORIZONTAL_ALIGNMENT_LEFT, -1, 6, Color(col.r, col.g, col.b, alpha))

func _pulse(base_color: Color) -> Color:
	var t: float = (sin(_anim_timer * 4.0) + 1.0) * 0.5
	return base_color.lerp(base_color.lightened(0.4), t)
