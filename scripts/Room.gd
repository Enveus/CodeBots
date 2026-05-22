extends Node3D

# ── Data ──────────────────────────────────────────────────────────────────────
var project_data: Dictionary = {}
var worker_data: Dictionary = {}
var room_size: Vector2 = Vector2(4.0, 4.0)
var accent_color: Color = Color("#00ccff")

# ── Animated material handles ─────────────────────────────────────────────────
var _anim_timer: float = 0.0
var _room_light: OmniLight3D = null
var _screen_mat: StandardMaterial3D = null
var _scan_mat: StandardMaterial3D = null
var _led_mats: Array[StandardMaterial3D] = []

# ── Translucent wall materials (camera-facing walls fade out) ─────────────────
var _wall_back_mi:     MeshInstance3D = null      # main slab (fades alpha)
var _wall_left_mi:     MeshInstance3D = null
var _wall_right_mi:    MeshInstance3D = null
var _wall_back_mat:    StandardMaterial3D = null
var _wall_left_mat:    StandardMaterial3D = null
var _wall_right_mat:   StandardMaterial3D = null
var _wall_back_nodes:  Array[Node3D] = []         # decorations (toggle visible)
var _wall_left_nodes:  Array[Node3D] = []
var _wall_right_nodes: Array[Node3D] = []
var _wall_back_alpha:  float = 1.0
var _wall_left_alpha:  float = 1.0
var _wall_right_alpha: float = 1.0
var _wall_back_target: float = 1.0
var _wall_left_target: float = 1.0
var _wall_right_target: float = 1.0

func _ready() -> void:
	pass

func setup(p_project: Dictionary, p_worker: Dictionary, p_size: Vector2) -> void:
	project_data = p_project
	worker_data  = p_worker
	room_size    = p_size
	accent_color = Color(worker_data.get("color", "#00ccff") as String)
	add_to_group("rooms")
	_build()

# ═══════════════════════════════════════════════════════════════════════════════
# Build
# ═══════════════════════════════════════════════════════════════════════════════

func _build() -> void:
	var W: float = room_size.x
	var D: float = room_size.y
	var WALL_H := 2.4
	var WALL_T := 0.09
	var ac := accent_color
	var ac_dark := ac.darkened(0.7)

	# ── FLOOR ─────────────────────────────────────────────────────────────────
	# Base slab
	_add_box(Vector3(0.0, -0.15, 0.0), Vector3(W, 0.3, D), Color("#14263d"), 0.85, 0.1)

	# Floor panel insets (two rows of raised tiles)
	for row in range(3):
		for col in range(3):
			var tx: float = -W * 0.3 + float(col) * W * 0.3
			var tz: float = -D * 0.28 + float(row) * D * 0.28
			_add_box(Vector3(tx, -0.005, tz), Vector3(W * 0.24, 0.01, D * 0.24),
				Color("#1a3050"), 0.9, 0.15)

	# Front edge accent strip (glow bar at -Z)
	_add_box(Vector3(0.0, 0.01, -D * 0.5 + 0.05), Vector3(W, 0.02, 0.08),
		ac, 0.2, 0.0, true)

	# ── BACK WALL (Z+) ────────────────────────────────────────────────────────
	_wall_back_mi = _add_wall_box(Vector3(0.0, WALL_H * 0.5, D * 0.5), Vector3(W, WALL_H, WALL_T),
		Color("#1a2e48"), 0.88, 0.12)
	_wall_back_mat = _wall_back_mi.mesh.surface_get_material(0) as StandardMaterial3D

	# Neon glow strip at top of back wall
	_wall_deco_box(_wall_back_nodes, Vector3(0.0, WALL_H - 0.05, D * 0.5 - WALL_T),
		Vector3(W - 0.2, 0.09, WALL_T * 1.8), ac, 0.1, 0.0, true)

	# Horizontal panel divider lines on back wall
	for row_h in [0.6, 1.2, 1.8]:
		_wall_deco_box(_wall_back_nodes, Vector3(0.0, row_h, D * 0.5 - WALL_T * 0.5),
			Vector3(W - 0.3, 0.015, WALL_T), Color(ac.r, ac.g, ac.b, 0.6), 0.2, 0.0, true)

	# "Window" panel on back wall (center) — dark glass with inner glow
	_wall_deco_box(_wall_back_nodes, Vector3(0.0, 1.3, D * 0.5 - WALL_T * 0.6),
		Vector3(1.2, 0.55, WALL_T), Color(0.03, 0.08, 0.18), 0.2, 0.5)
	_wall_deco_box(_wall_back_nodes, Vector3(0.0, 1.3, D * 0.5 - WALL_T * 1.2),
		Vector3(1.1, 0.45, 0.01), ac_dark, 0.1, 0.0, true)

	# ── LEFT WALL (X-) ────────────────────────────────────────────────────────
	_wall_left_mi = _add_wall_box(Vector3(-W * 0.5, WALL_H * 0.5, 0.0), Vector3(WALL_T, WALL_H, D),
		Color("#162840"), 0.9, 0.1)
	_wall_left_mat = _wall_left_mi.mesh.surface_get_material(0) as StandardMaterial3D
	# Vertical glow strip on left wall
	_wall_deco_box(_wall_left_nodes, Vector3(-W * 0.5 + WALL_T, WALL_H * 0.5, D * 0.42),
		Vector3(0.015, WALL_H * 0.9, WALL_T), ac, 0.1, 0.0, true)
	# Holographic scan strip on left wall (animated via _scan_mat)
	_scan_mat = _emissive_mat(Color(ac.r * 0.6, ac.g * 0.8, 1.0, 0.7))
	_scan_mat.emission_energy_multiplier = 0.8
	var scan_mi := MeshInstance3D.new()
	var scan_mesh := BoxMesh.new()
	scan_mesh.size = Vector3(0.01, 0.04, D * 0.8)
	scan_mesh.material = _scan_mat
	scan_mi.position = Vector3(-W * 0.5 + WALL_T + 0.02, 0.5, 0.0)
	add_child(scan_mi)
	_wall_left_nodes.append(scan_mi as Node3D)

	# ── RIGHT WALL (X+) ───────────────────────────────────────────────────────
	_wall_right_mi = _add_wall_box(Vector3(W * 0.5, WALL_H * 0.5, 0.0), Vector3(WALL_T, WALL_H, D),
		Color("#162840"), 0.9, 0.1)
	_wall_right_mat = _wall_right_mi.mesh.surface_get_material(0) as StandardMaterial3D
	_wall_deco_box(_wall_right_nodes, Vector3(W * 0.5 - WALL_T, WALL_H * 0.5, D * 0.42),
		Vector3(0.015, WALL_H * 0.9, WALL_T), ac, 0.1, 0.0, true)

	# ── TERMINAL (back-left corner) ───────────────────────────────────────────
	# Base unit
	_add_box(Vector3(-W * 0.33, 0.5, D * 0.36), Vector3(0.65, 0.85, 0.3),
		Color("#080e22"), 0.7, 0.25)
	# Monitor bevel
	_add_box(Vector3(-W * 0.33, 0.72, D * 0.36 - 0.17),
		Vector3(0.52, 0.45, 0.04), Color("#0a1428"), 0.6, 0.2)
	# Screen glow
	_screen_mat = _emissive_mat(Color(0.05, 0.4, 0.9))
	_screen_mat.emission_energy_multiplier = 2.2
	var screen_mi := MeshInstance3D.new()
	var screen_mesh := BoxMesh.new()
	screen_mesh.size = Vector3(0.42, 0.35, 0.01)
	screen_mesh.material = _screen_mat
	screen_mi.position = Vector3(-W * 0.33, 0.72, D * 0.36 - 0.2)
	add_child(screen_mi)
	# Keyboard base
	_add_box(Vector3(-W * 0.33, 0.1, D * 0.36 - 0.1), Vector3(0.52, 0.04, 0.24),
		Color("#0c1628"), 0.8, 0.2)
	# Keyboard emissive dots
	for ki in range(6):
		var km: StandardMaterial3D = _emissive_mat(ac)
		km.emission_energy_multiplier = 0.6
		_led_mats.append(km)
		var k_mi := MeshInstance3D.new()
		var k_mesh := BoxMesh.new()
		k_mesh.size = Vector3(0.04, 0.01, 0.04)
		k_mesh.material = km
		k_mi.position = Vector3(
			-W * 0.33 - 0.18 + float(ki % 3) * 0.14,
			0.12,
			D * 0.36 - 0.05 + float(ki / 3) * 0.1
		)
		add_child(k_mi)
	# Second monitor (angled)
	_add_box(Vector3(-W * 0.33 + 0.35, 0.75, D * 0.36 - 0.1),
		Vector3(0.28, 0.35, 0.03), Color("#0a1428"), 0.6, 0.2)
	var screen2_mat := _emissive_mat(ac_dark)
	screen2_mat.emission_energy_multiplier = 1.2
	_led_mats.append(screen2_mat)
	var screen2_mi := MeshInstance3D.new()
	var screen2_mesh := BoxMesh.new()
	screen2_mesh.size = Vector3(0.22, 0.27, 0.01)
	screen2_mesh.material = screen2_mat
	screen2_mi.position = Vector3(-W * 0.33 + 0.35, 0.75, D * 0.36 - 0.12)
	add_child(screen2_mi)

	# ── STORAGE RACK (back-right corner) ─────────────────────────────────────
	_add_box(Vector3(W * 0.36, 0.65, D * 0.36), Vector3(0.38, 1.1, 0.34),
		Color("#070c1a"), 0.8, 0.15)
	# Shelf dividers
	for sh in range(3):
		_add_box(Vector3(W * 0.36, 0.22 + float(sh) * 0.32, D * 0.36),
			Vector3(0.38, 0.02, 0.34), Color("#0e1a2e"), 0.7, 0.1)
	# Status LEDs
	for li in range(4):
		var led_colors: Array[Color] = [
			Color("#00ff44"), Color("#ff8800"), Color("#00ff44"), Color("#ff2244")
		]
		var lm: StandardMaterial3D = _emissive_mat(led_colors[li])
		lm.emission_energy_multiplier = 1.8
		_led_mats.append(lm)
		var led_mi := MeshInstance3D.new()
		var led_mesh := SphereMesh.new()
		led_mesh.radius = 0.028
		led_mesh.height = 0.056
		led_mesh.material = lm
		led_mi.position = Vector3(W * 0.36 - 0.2, 0.12 + float(li) * 0.28, D * 0.36 - 0.18)
		add_child(led_mi)

	# ── CONDUIT (back wall base) ───────────────────────────────────────────────
	_add_box(Vector3(0.0, 0.06, D * 0.5 - WALL_T - 0.08), Vector3(W - 0.2, 0.1, 0.1),
		Color("#161e32"), 0.6, 0.4)
	# Conduit glow node lights every 1 unit
	for ci in range(int(W)):
		var cx: float = -W * 0.4 + float(ci) * (W * 0.8 / float(max(int(W) - 1, 1)))
		var cm: StandardMaterial3D = _emissive_mat(ac)
		cm.emission_energy_multiplier = 0.5
		_led_mats.append(cm)
		var c_mi := MeshInstance3D.new()
		var c_mesh := SphereMesh.new()
		c_mesh.radius = 0.04
		c_mesh.height = 0.08
		c_mesh.material = cm
		c_mi.mesh = c_mesh
		c_mi.position = Vector3(cx, 0.09, D * 0.5 - WALL_T - 0.08)
		add_child(c_mi)

	# ── ROOM LIGHTS ────────────────────────────────────────────────────────────
	_room_light = OmniLight3D.new()
	_room_light.position = Vector3(0.0, 1.8, 0.0)
	_room_light.light_color = ac
	_room_light.light_energy = 1.4
	_room_light.omni_range = 6.0
	add_child(_room_light)

	# Ceiling-edge accent light (back-wall glow fill)
	var wall_light := OmniLight3D.new()
	wall_light.position = Vector3(0.0, WALL_H - 0.15, D * 0.44)
	wall_light.light_color = ac
	wall_light.light_energy = 0.7
	wall_light.omni_range = 3.5
	add_child(wall_light)

	# Terminal point light
	var term_light := OmniLight3D.new()
	term_light.position = Vector3(-W * 0.33, 1.0, D * 0.36 - 0.25)
	term_light.light_color = Color(0.2, 0.6, 1.0)
	term_light.light_energy = 0.5
	term_light.omni_range = 1.8
	add_child(term_light)

	# ── LABELS ─────────────────────────────────────────────────────────────────
	var proj_name: String = project_data.get("name", "PROJECT") as String
	var name_lbl := Label3D.new()
	name_lbl.text = proj_name.to_upper()
	name_lbl.pixel_size = 0.006
	name_lbl.font_size = 32
	name_lbl.modulate = UITheme.legible(ac)
	name_lbl.outline_size = 12
	name_lbl.outline_modulate = Color(0.02, 0.02, 0.06, 0.92)
	name_lbl.position = Vector3(0.0, 0.14, -D * 0.5 + 0.06)
	name_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_lbl.no_depth_test = true
	add_child(name_lbl)

	var worker_name: String = worker_data.get("name", "") as String
	if not worker_name.is_empty():
		var w_lbl := Label3D.new()
		w_lbl.text = "[ " + worker_name + " ]"
		w_lbl.pixel_size = 0.005
		w_lbl.font_size = 20
		w_lbl.modulate = UITheme.legible(ac)
		w_lbl.modulate.a = 0.9
		w_lbl.outline_size = 9
		w_lbl.outline_modulate = Color(0.02, 0.02, 0.06, 0.92)
		w_lbl.position = Vector3(0.0, -0.06, -D * 0.5 + 0.06)
		w_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		w_lbl.no_depth_test = true
		add_child(w_lbl)

		# Bot
		var bot := Node3D.new()
		bot.set_script(load("res://scripts/Bot.gd"))
		add_child(bot)
		bot.position = Vector3(0.0, 0.0, 0.0)
		bot.setup(worker_name, room_size, ac, int(worker_data.get("style", 0) as int))

	# ── CLICK AREA ────────────────────────────────────────────────────────────
	var area := Area3D.new()
	area.collision_layer = 1
	area.collision_mask = 0
	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = Vector3(W, 0.6, D)
	shape.shape = box_shape
	area.add_child(shape)
	area.input_event.connect(_on_area_input)
	add_child(area)

# ── Helpers ───────────────────────────────────────────────────────────────────

func _add_box(
	pos: Vector3, size: Vector3, color: Color,
	roughness: float = 0.5, metallic: float = 0.2,
	emissive: bool = false
) -> void:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	if emissive:
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = 2.2
	mesh.material = mat
	mi.mesh = mesh
	mi.position = pos
	add_child(mi)

func _add_wall_box(pos: Vector3, size: Vector3, color: Color, roughness: float, metallic: float) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh.material = mat
	mi.mesh = mesh
	mi.position = pos
	add_child(mi)
	return mi

func _wall_deco_box(
	deco_nodes: Array,
	pos: Vector3, size: Vector3, color: Color,
	roughness: float = 0.5, metallic: float = 0.0,
	emissive: bool = false
) -> void:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic = metallic
	if emissive:
		mat.emission_enabled = true
		mat.emission = color
		mat.emission_energy_multiplier = 2.2
	mesh.material = mat
	mi.mesh = mesh
	mi.position = pos
	add_child(mi)
	deco_nodes.append(mi as Node3D)

func _emissive_mat(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.emission_enabled = true
	mat.emission = color
	mat.emission_energy_multiplier = 2.0
	mat.roughness = 0.2
	return mat

func update_wall_opacity(cam_pos: Vector3) -> void:
	var rp: Vector3 = global_position
	# Wall becomes invisible when the camera is on its outer side
	_wall_back_target  = 0.0 if cam_pos.z > rp.z else 1.0
	_wall_left_target  = 0.0 if cam_pos.x < rp.x else 1.0
	_wall_right_target = 0.0 if cam_pos.x > rp.x else 1.0

# ── Input ─────────────────────────────────────────────────────────────────────

func _on_area_input(
	_camera: Camera3D, event: InputEvent,
	_pos: Vector3, _norm: Vector3, _idx: int
) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			var worker_name: String = worker_data.get("name", "") as String
			if not worker_name.is_empty():
				# Occupied room — select the bot
				GameManager.select_bot(worker_name)
			else:
				# Empty room — open room details / delete dialog
				GameManager.select_room(project_data)
			get_viewport().set_input_as_handled()

# ── Per-frame animation ───────────────────────────────────────────────────────

func _process(delta: float) -> void:
	_anim_timer += delta

	# Room pulsing light
	if _room_light:
		var pulse := sin(_anim_timer * 1.6) * 0.12 + 1.0
		_room_light.light_energy = pulse * 1.4

	# Terminal screen flicker
	if _screen_mat:
		var flicker := sin(_anim_timer * 7.2) * 0.08 + 1.0
		_screen_mat.emission_energy_multiplier = flicker * 2.2

	# Holographic scan strip — moves up and down the wall
	if _scan_mat:
		var scan_y := sin(_anim_timer * 0.7) * 0.6 + 0.7
		var scan_bright := sin(_anim_timer * 2.5) * 0.25 + 0.75
		_scan_mat.emission_energy_multiplier = scan_bright * 0.9

	# Keyboard LED cycling
	for li in range(mini(_led_mats.size(), 6)):
		var km: StandardMaterial3D = _led_mats[li]
		var on := int(_anim_timer * 2.0 + float(li) * 0.6) % 4 != 0
		km.emission_energy_multiplier = 0.7 if on else 0.05

	# Smooth wall fade — main slab alpha-blends; decorations snap off at 50%
	var wall_speed := 5.0

	_wall_back_alpha = lerpf(_wall_back_alpha, _wall_back_target, delta * wall_speed)
	if _wall_back_mat:
		var bc := _wall_back_mat.albedo_color
		bc.a = _wall_back_alpha
		_wall_back_mat.albedo_color = bc
	if _wall_back_mi:
		_wall_back_mi.visible = _wall_back_alpha > 0.01
	var back_deco := _wall_back_alpha > 0.5
	for n: Node3D in _wall_back_nodes:
		n.visible = back_deco

	_wall_left_alpha = lerpf(_wall_left_alpha, _wall_left_target, delta * wall_speed)
	if _wall_left_mat:
		var lc := _wall_left_mat.albedo_color
		lc.a = _wall_left_alpha
		_wall_left_mat.albedo_color = lc
	if _wall_left_mi:
		_wall_left_mi.visible = _wall_left_alpha > 0.01
	var left_deco := _wall_left_alpha > 0.5
	for n: Node3D in _wall_left_nodes:
		n.visible = left_deco

	_wall_right_alpha = lerpf(_wall_right_alpha, _wall_right_target, delta * wall_speed)
	if _wall_right_mat:
		var rc := _wall_right_mat.albedo_color
		rc.a = _wall_right_alpha
		_wall_right_mat.albedo_color = rc
	if _wall_right_mi:
		_wall_right_mi.visible = _wall_right_alpha > 0.01
	var right_deco := _wall_right_alpha > 0.5
	for n: Node3D in _wall_right_nodes:
		n.visible = right_deco
