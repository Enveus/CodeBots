extends Node3D

# ── Model GLBs (Kenney Space Kit) ─────────────────────────────────────────────
const GLB_PATHS: Array[String] = [
	"res://assets/models/kenney_space/Models/GLTF format/astronautA.glb",
	"res://assets/models/kenney_space/Models/GLTF format/astronautB.glb",
	"res://assets/models/kenney_space/Models/GLTF format/astronautA.glb",
	"res://assets/models/kenney_space/Models/GLTF format/alien.glb",
]

# ── State colors ──────────────────────────────────────────────────────────────
const STATE_COLORS: Dictionary = {
	0:  Color("#00ccff"),  # IDLE
	1:  Color("#00ff44"),  # WORKING
	2:  Color("#ffaa00"),  # THINKING
	3:  Color("#ff2244"),  # ERROR
	4:  Color("#334455"),  # OFFLINE
	5:  Color("#44aaff"),  # INSPECTING
	6:  Color("#aa88ff"),  # PLANNING
	7:  Color("#ffdd00"),  # WAITING_APPROVAL
	8:  Color("#ff8800"),  # PATCHING
	9:  Color("#88ff88"),  # VERIFYING
	10: Color("#aaddff"),  # SUMMARIZING
	11: Color("#ff4444"),  # BLOCKED
	12: Color("#88aacc"),  # REFLECTING
}

# ── Bot data ──────────────────────────────────────────────────────────────────
var bot_id: String = ""
var room_bounds: Vector2 = Vector2(4.0, 4.0)
var worker_color: Color = Color("#00ccff")
var bot_style: int = 0

# ── Internal state ────────────────────────────────────────────────────────────
var _anim_timer: float = 0.0
var _target_pos: Vector3 = Vector3.ZERO
var _wander_timer: float = 0.0
var _is_moving: bool = false

# ── Material handles for animation ────────────────────────────────────────────
var _state_light: OmniLight3D = null
var _halo_light: OmniLight3D = null
var _glow_disc_mat: StandardMaterial3D = null
var _beacon_mat: StandardMaterial3D = null
var _name_lbl: Label3D = null
var _status_lbl: Label3D = null
var _selection_ring_mat: StandardMaterial3D = null  # Large ring — visible only when selected
var _selection_ring_mi: MeshInstance3D = null

# ── Setup ─────────────────────────────────────────────────────────────────────

func setup(
	p_id: String, p_bounds: Vector2,
	p_color: Color = Color("#00ccff"), p_style: int = 0
) -> void:
	bot_id       = p_id
	room_bounds  = p_bounds
	worker_color = p_color
	bot_style    = p_style
	_target_pos  = position
	_wander_timer = randf_range(0.5, 2.5)

	_build_model()
	_build_floor_effects()
	_build_click_area()

	GameManager.register_bot(bot_id, self)
	var demo_states: Array[int] = [0, 0, 0, 1, 1, 2, 3, 5, 6]
	GameManager.set_bot_state(bot_id, demo_states[randi() % demo_states.size()])

# ── Model ─────────────────────────────────────────────────────────────────────

func _build_model() -> void:
	# Load Kenney astronaut GLB
	var glb_path: String = GLB_PATHS[clamp(bot_style, 0, GLB_PATHS.size() - 1)]
	var packed := load(glb_path) as PackedScene
	if packed:
		var model := packed.instantiate() as Node3D
		if model:
			model.scale    = Vector3(0.9, 0.9, 0.9)
			# Kenney GLBs have a tmpParent root whose child is at local (2, 0, 1.5).
			# At scale 0.9 that becomes (1.8, 0, 1.35) in Bot space, so we shift
			# the parent by the negative to land the character at the bot origin.
			model.position = Vector3(-1.8, 0.0, -1.35)
			add_child(model)
		else:
			# GLB root wasn't a Node3D — fall back to capsule
			_build_fallback_bot()
	else:
		# Fallback: stylized capsule bot when GLB not yet imported
		_build_fallback_bot()

	# Overhead state light
	_state_light = OmniLight3D.new()
	_state_light.position = Vector3(0.0, 1.8, 0.0)
	_state_light.light_energy = 1.5
	_state_light.omni_range = 2.2
	add_child(_state_light)

	# Worker-color halo at foot level (selection indicator)
	_halo_light = OmniLight3D.new()
	_halo_light.position = Vector3(0.0, 0.05, 0.0)
	_halo_light.light_color = worker_color
	_halo_light.light_energy = 0.6
	_halo_light.omni_range = 1.4
	add_child(_halo_light)

	# Floating name label — dark outline keeps it readable over any background
	_name_lbl = Label3D.new()
	_name_lbl.text = bot_id
	_name_lbl.pixel_size = 0.004
	_name_lbl.font_size = 20
	_name_lbl.modulate = UITheme.legible(worker_color)
	_name_lbl.outline_size = 10
	_name_lbl.outline_modulate = Color(0.02, 0.02, 0.06, 0.92)
	_name_lbl.position = Vector3(0.0, 2.1, 0.0)
	_name_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_name_lbl.no_depth_test = true
	add_child(_name_lbl)

	# Status label below name
	_status_lbl = Label3D.new()
	_status_lbl.text = "IDLE"
	_status_lbl.pixel_size = 0.0035
	_status_lbl.font_size = 16
	_status_lbl.modulate = Color("#00ccff")
	_status_lbl.outline_size = 8
	_status_lbl.outline_modulate = Color(0.02, 0.02, 0.06, 0.92)
	_status_lbl.position = Vector3(0.0, 1.85, 0.0)
	_status_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_status_lbl.no_depth_test = true
	add_child(_status_lbl)

	# Rotating beacon dot at top of head
	_beacon_mat = StandardMaterial3D.new()
	_beacon_mat.albedo_color = worker_color
	_beacon_mat.emission_enabled = true
	_beacon_mat.emission = worker_color
	_beacon_mat.emission_energy_multiplier = 3.0
	var beacon_mi := MeshInstance3D.new()
	var beacon_mesh := SphereMesh.new()
	beacon_mesh.radius = 0.045
	beacon_mesh.height = 0.09
	beacon_mesh.material = _beacon_mat
	beacon_mi.mesh = beacon_mesh
	beacon_mi.position = Vector3(0.0, 1.55, 0.0)
	add_child(beacon_mi)

func _build_fallback_bot() -> void:
	# Body
	var body_mi := MeshInstance3D.new()
	var body_mesh := CapsuleMesh.new()
	body_mesh.radius = 0.22
	body_mesh.height = 0.95
	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color("#1a2a3a")
	body_mat.roughness = 0.5
	body_mat.metallic = 0.4
	body_mesh.material = body_mat
	body_mi.mesh = body_mesh
	body_mi.position = Vector3(0.0, 0.48, 0.0)
	add_child(body_mi)

	# Helmet visor
	var helm_mi := MeshInstance3D.new()
	var helm_mesh := SphereMesh.new()
	helm_mesh.radius = 0.21
	helm_mesh.height = 0.42
	var helm_mat := StandardMaterial3D.new()
	helm_mat.albedo_color = worker_color.darkened(0.4)
	helm_mat.emission_enabled = true
	helm_mat.emission = worker_color
	helm_mat.emission_energy_multiplier = 0.6
	helm_mat.roughness = 0.1
	helm_mat.metallic = 0.8
	helm_mesh.material = helm_mat
	helm_mi.mesh = helm_mesh
	helm_mi.position = Vector3(0.0, 1.0, 0.0)
	add_child(helm_mi)

# ── Floor effects ─────────────────────────────────────────────────────────────

func _build_floor_effects() -> void:
	# Outer glow ring
	_glow_disc_mat = StandardMaterial3D.new()
	_glow_disc_mat.albedo_color = worker_color
	_glow_disc_mat.emission_enabled = true
	_glow_disc_mat.emission = worker_color
	_glow_disc_mat.emission_energy_multiplier = 1.2

	var disc_outer := MeshInstance3D.new()
	var disc_mesh := CylinderMesh.new()
	disc_mesh.top_radius = 0.38
	disc_mesh.bottom_radius = 0.38
	disc_mesh.height = 0.01
	disc_mesh.radial_segments = 20
	disc_mesh.material = _glow_disc_mat
	disc_outer.mesh = disc_mesh
	disc_outer.position = Vector3(0.0, 0.002, 0.0)
	add_child(disc_outer)

	# Inner dark disc (makes it a ring)
	var disc_inner := MeshInstance3D.new()
	var inner_mesh := CylinderMesh.new()
	inner_mesh.top_radius = 0.24
	inner_mesh.bottom_radius = 0.24
	inner_mesh.height = 0.015
	inner_mesh.radial_segments = 20
	var inner_mat := StandardMaterial3D.new()
	inner_mat.albedo_color = Color("#070d1a")
	inner_mat.roughness = 1.0
	inner_mesh.material = inner_mat
	disc_inner.mesh = inner_mesh
	disc_inner.position = Vector3(0.0, 0.009, 0.0)
	add_child(disc_inner)

	# Large selection ring — only shown when selected
	_selection_ring_mat = StandardMaterial3D.new()
	_selection_ring_mat.albedo_color = Color.WHITE
	_selection_ring_mat.emission_enabled = true
	_selection_ring_mat.emission = Color.WHITE
	_selection_ring_mat.emission_energy_multiplier = 4.0
	_selection_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	var sel_outer_mesh := CylinderMesh.new()
	sel_outer_mesh.top_radius    = 0.60
	sel_outer_mesh.bottom_radius = 0.60
	sel_outer_mesh.height        = 0.018
	sel_outer_mesh.radial_segments = 32
	sel_outer_mesh.material = _selection_ring_mat
	var sel_inner_mesh := CylinderMesh.new()
	sel_inner_mesh.top_radius    = 0.50
	sel_inner_mesh.bottom_radius = 0.50
	sel_inner_mesh.height        = 0.022
	sel_inner_mesh.radial_segments = 32
	var sel_inner_mat := StandardMaterial3D.new()
	sel_inner_mat.albedo_color = Color("#000000")
	sel_inner_mat.roughness = 1.0
	sel_inner_mesh.material = sel_inner_mat
	_selection_ring_mi = MeshInstance3D.new()
	_selection_ring_mi.mesh = sel_outer_mesh
	_selection_ring_mi.position = Vector3(0.0, 0.001, 0.0)
	_selection_ring_mi.visible = false
	add_child(_selection_ring_mi)
	var sel_inner_mi := MeshInstance3D.new()
	sel_inner_mi.mesh = sel_inner_mesh
	sel_inner_mi.position = Vector3(0.0, 0.001, 0.0)
	sel_inner_mi.visible = false
	# Store ref so we can toggle it too — just parent under selection_ring_mi
	_selection_ring_mi.add_child(sel_inner_mi)

# ── Click area ────────────────────────────────────────────────────────────────

func _build_click_area() -> void:
	var area := Area3D.new()
	area.collision_layer = 1
	area.collision_mask = 0
	var shape := CollisionShape3D.new()
	var cyl := CapsuleShape3D.new()
	cyl.radius = 0.38
	cyl.height = 1.5
	shape.shape = cyl
	shape.position = Vector3(0.0, 0.75, 0.0)
	area.add_child(shape)
	area.input_event.connect(_on_area_input)
	add_child(area)

func _on_area_input(
	_camera: Camera3D, event: InputEvent,
	_pos: Vector3, _norm: Vector3, _idx: int
) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			GameManager.select_bot(bot_id)
			get_viewport().set_input_as_handled()

# ── State queries ─────────────────────────────────────────────────────────────

func _get_state() -> int:
	var bot_dict: Dictionary = GameManager.bots.get(bot_id, {}) as Dictionary
	return bot_dict.get("state", 0) as int

func _get_state_name(s: int) -> String:
	var names: Dictionary = {
		0: "IDLE", 1: "WORKING", 2: "THINKING", 3: "ERROR", 4: "OFFLINE",
		5: "INSPECTING", 6: "PLANNING", 7: "APPROVAL", 8: "PATCHING",
		9: "VERIFYING", 10: "SUMMARY", 11: "BLOCKED", 12: "REFLECTING"
	}
	return names.get(s, "???") as String

# ── Movement ──────────────────────────────────────────────────────────────────

func _pick_target() -> void:
	_wander_timer = randf_range(2.2, 6.0)
	var state := _get_state()
	# 0.20 keeps the bot ≥ 1.2 units from each wall (room half-width = 2.0)
	var W: float = room_bounds.x * 0.20
	var D: float = room_bounds.y * 0.20
	if state == GameManager.BotState.WORKING or state == GameManager.BotState.INSPECTING:
		# Working bots pace near terminal (back-left), but stay clear of back wall
		_target_pos = Vector3(
			randf_range(-room_bounds.x * 0.25, -room_bounds.x * 0.02),
			0.0,
			randf_range(room_bounds.y * 0.05, room_bounds.y * 0.28)
		)
	elif state == GameManager.BotState.IDLE:
		# Idle bots wander freely
		_target_pos = Vector3(randf_range(-W, W), 0.0, randf_range(-D, D))
	else:
		_target_pos = Vector3(randf_range(-W, W), 0.0, randf_range(-D, D))

func _move(delta: float) -> void:
	var dir: Vector3 = _target_pos - position
	dir.y = 0.0
	_is_moving = dir.length() > 0.06
	if _is_moving:
		var state := _get_state()
		var spd := 1.4 * (0.4 if state == GameManager.BotState.WORKING else 1.0)
		position += dir.normalized() * spd * delta
		# Subtle walking bob
		position.y = sin(_anim_timer * 8.0) * 0.03
		# Face direction of travel
		if dir.length() > 0.1:
			var target_angle := atan2(-dir.x, -dir.z)
			rotation.y = lerp_angle(rotation.y, target_angle, delta * 5.0)
	else:
		position.y = lerp(position.y, 0.0, delta * 4.0)

# ── Per-frame ─────────────────────────────────────────────────────────────────

func _process(delta: float) -> void:
	_anim_timer += delta
	_wander_timer -= delta
	if _wander_timer <= 0.0:
		_pick_target()
	_move(delta)
	_update_visuals()

func _update_visuals() -> void:
	var state := _get_state()
	var col: Color = STATE_COLORS.get(state, Color.WHITE) as Color
	var pulse := sin(_anim_timer * 3.8) * 0.3 + 0.85
	var is_selected := (GameManager.selected_bot_id == bot_id)

	# State light above head
	if _state_light:
		_state_light.light_color = col
		if state == GameManager.BotState.ERROR:
			# Fast strobe on error
			_state_light.light_energy = (pulse if int(_anim_timer * 8.0) % 2 == 0 else 0.1) * 1.8
		elif state == GameManager.BotState.WAITING_APPROVAL:
			_state_light.light_energy = sin(_anim_timer * 6.0) * 0.8 + 1.2
		else:
			_state_light.light_energy = pulse * 1.5

	# Foot halo — brightens on selection
	if _halo_light:
		_halo_light.light_color = Color.WHITE if is_selected else worker_color
		_halo_light.light_energy = (sin(_anim_timer * 4.0) * 0.5 + 2.0) if is_selected else 0.35
		_halo_light.omni_range = 3.0 if is_selected else 1.4

	# Floor glow ring — pulses with state color
	if _glow_disc_mat:
		var ring_pulse := sin(_anim_timer * 2.5) * 0.4 + 0.9
		_glow_disc_mat.emission = col
		_glow_disc_mat.emission_energy_multiplier = ring_pulse * (3.5 if is_selected else 0.8)
		_glow_disc_mat.albedo_color = col

	# Large selection ring — appears only when selected
	if _selection_ring_mi:
		_selection_ring_mi.visible = is_selected
		if is_selected and _selection_ring_mat:
			var sel_pulse := sin(_anim_timer * 6.0) * 0.5 + 0.8
			_selection_ring_mat.emission = Color.WHITE
			_selection_ring_mat.emission_energy_multiplier = sel_pulse * 5.0
			var sc := _selection_ring_mat.albedo_color
			sc.a = sel_pulse * 0.9
			_selection_ring_mat.albedo_color = sc

	# Beacon atop head
	if _beacon_mat:
		var b_pulse := sin(_anim_timer * (8.0 if is_selected else 5.0)) * 0.4 + 0.8
		_beacon_mat.emission_energy_multiplier = b_pulse * (5.0 if is_selected else 3.0)

	# Status text label
	if _status_lbl:
		_status_lbl.text = _get_state_name(state)
		_status_lbl.modulate = UITheme.legible(col)

	# Name label — prominent when selected
	if _name_lbl:
		_name_lbl.modulate = Color.WHITE if is_selected else UITheme.legible(worker_color)
		_name_lbl.font_size = 30 if is_selected else 20
		_name_lbl.position.y = 2.3 if is_selected else 2.1

# ── External API ──────────────────────────────────────────────────────────────

func move_to(pos: Vector2) -> void:
	_target_pos = Vector3(pos.x, 0.0, pos.y)
	_wander_timer = randf_range(4.0, 7.0)
