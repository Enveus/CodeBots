extends Node3D

const ACCENT := Color("#ffaa33")
const ACCENT_GLOW := Color("#ff7700")

var room_size: Vector2 = Vector2(4.0, 4.0)
var _anim_timer: float = 0.0

# Animated material handles
var _room_light: OmniLight3D = null
var _brew_mat: StandardMaterial3D = null
var _brew_drip_mat: StandardMaterial3D = null
var _steam_mats: Array[StandardMaterial3D] = []
var _pod_mats: Array[StandardMaterial3D] = []
var _plant_bob_node: Node3D = null
var _idle_lbl: Label3D = null

# Translucent wall materials
var _wall_back_mi:     MeshInstance3D = null
var _wall_left_mi:     MeshInstance3D = null
var _wall_right_mi:    MeshInstance3D = null
var _wall_back_mat:    StandardMaterial3D = null
var _wall_left_mat:    StandardMaterial3D = null
var _wall_right_mat:   StandardMaterial3D = null
var _wall_back_nodes:  Array[Node3D] = []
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

func setup(p_size: Vector2) -> void:
	room_size = p_size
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
	var ac := ACCENT
	var ac_dark := ac.darkened(0.6)

	# ── FLOOR ─────────────────────────────────────────────────────────────────
	_add_box(Vector3(0.0, -0.15, 0.0), Vector3(W, 0.3, D), Color("#2a1a0a"), 0.85, 0.08)

	# Floor panel tiles (warm grid)
	for row in range(3):
		for col in range(3):
			var tx: float = -W * 0.3 + float(col) * W * 0.3
			var tz: float = -D * 0.28 + float(row) * D * 0.28
			_add_box(Vector3(tx, -0.005, tz), Vector3(W * 0.24, 0.01, D * 0.24),
				Color("#341e0a"), 0.9, 0.05)

	# Front accent strip
	_add_box(Vector3(0.0, 0.01, -D * 0.5 + 0.05), Vector3(W, 0.02, 0.08),
		ac, 0.2, 0.0, true)

	# ── BACK WALL (Z+) ────────────────────────────────────────────────────────
	_wall_back_mi = _add_wall_box(Vector3(0.0, WALL_H * 0.5, D * 0.5), Vector3(W, WALL_H, WALL_T),
		Color("#36200c"), 0.88, 0.1)
	_wall_back_mat = _wall_back_mi.mesh.surface_get_material(0) as StandardMaterial3D
	# Top glow strip
	_wall_deco_box(_wall_back_nodes, Vector3(0.0, WALL_H - 0.05, D * 0.5 - WALL_T),
		Vector3(W - 0.2, 0.09, WALL_T * 1.8), ac, 0.1, 0.0, true)
	# Panel dividers
	for row_h in [0.6, 1.2, 1.8]:
		_wall_deco_box(_wall_back_nodes, Vector3(0.0, row_h, D * 0.5 - WALL_T * 0.5),
			Vector3(W - 0.3, 0.012, WALL_T), Color(ac.r, ac.g, ac.b, 0.5), 0.2, 0.0, true)
	# Wall "window"
	_wall_deco_box(_wall_back_nodes, Vector3(0.2, 1.3, D * 0.5 - WALL_T * 0.6),
		Vector3(0.9, 0.5, WALL_T), Color(0.06, 0.04, 0.02), 0.2, 0.3)
	_wall_deco_box(_wall_back_nodes, Vector3(0.2, 1.3, D * 0.5 - WALL_T * 1.2),
		Vector3(0.8, 0.4, 0.01), ac_dark, 0.1, 0.0, true)

	# ── LEFT WALL (X-) ────────────────────────────────────────────────────────
	_wall_left_mi = _add_wall_box(Vector3(-W * 0.5, WALL_H * 0.5, 0.0), Vector3(WALL_T, WALL_H, D),
		Color("#2e180a"), 0.9, 0.08)
	_wall_left_mat = _wall_left_mi.mesh.surface_get_material(0) as StandardMaterial3D
	_wall_deco_box(_wall_left_nodes, Vector3(-W * 0.5 + WALL_T, WALL_H * 0.5, D * 0.42),
		Vector3(0.015, WALL_H * 0.9, WALL_T), ac, 0.1, 0.0, true)

	# ── RIGHT WALL (X+) ───────────────────────────────────────────────────────
	_wall_right_mi = _add_wall_box(Vector3(W * 0.5, WALL_H * 0.5, 0.0), Vector3(WALL_T, WALL_H, D),
		Color("#2e180a"), 0.9, 0.08)
	_wall_right_mat = _wall_right_mi.mesh.surface_get_material(0) as StandardMaterial3D
	_wall_deco_box(_wall_right_nodes, Vector3(W * 0.5 - WALL_T, WALL_H * 0.5, D * 0.42),
		Vector3(0.015, WALL_H * 0.9, WALL_T), ac, 0.1, 0.0, true)

	# ── COUCH (back-center area) ───────────────────────────────────────────────
	# Seat
	_add_box(Vector3(-0.25, 0.22, D * 0.32), Vector3(1.5, 0.22, 0.65),
		ACCENT.darkened(0.48), 0.95, 0.0)
	# Backrest
	_add_box(Vector3(-0.25, 0.6, D * 0.32 + 0.28), Vector3(1.5, 0.58, 0.15),
		ACCENT.darkened(0.52), 0.95, 0.0)
	# Cushion seams
	for s_i in range(1, 3):
		_add_box(Vector3(-0.25 + float(s_i) * 0.5 - 0.5, 0.22, D * 0.32),
			Vector3(0.04, 0.23, 0.65), ACCENT.darkened(0.65), 0.95, 0.0)
	# Armrests
	_add_box(Vector3(-0.25 - 0.76, 0.38, D * 0.32), Vector3(0.18, 0.32, 0.65),
		ACCENT.darkened(0.62), 0.9, 0.0)
	_add_box(Vector3(-0.25 + 0.76, 0.38, D * 0.32), Vector3(0.18, 0.32, 0.65),
		ACCENT.darkened(0.62), 0.9, 0.0)

	# Coffee table
	_add_box(Vector3(-0.25, 0.14, D * 0.1), Vector3(0.95, 0.09, 0.55),
		ACCENT.darkened(0.72), 0.7, 0.2)
	# Table legs
	for lx in [-0.35, 0.35]:
		for lz in [-0.22, 0.22]:
			_add_box(Vector3(-0.25 + lx, 0.06, D * 0.1 + lz), Vector3(0.07, 0.14, 0.07),
				ACCENT.darkened(0.78), 0.65, 0.25)
	# Mug on table
	_add_box(Vector3(-0.25 + 0.28, 0.19, D * 0.1 + 0.1), Vector3(0.09, 0.1, 0.09),
		ACCENT.darkened(0.5), 0.7, 0.0)
	# Mug inner emissive
	var mug_glow_mat := StandardMaterial3D.new()
	mug_glow_mat.albedo_color = ACCENT.lightened(0.3)
	mug_glow_mat.emission_enabled = true
	mug_glow_mat.emission = ACCENT.lightened(0.2)
	mug_glow_mat.emission_energy_multiplier = 0.8
	var mug_liquid := MeshInstance3D.new()
	var mug_mesh := CylinderMesh.new()
	mug_mesh.top_radius = 0.038
	mug_mesh.bottom_radius = 0.038
	mug_mesh.height = 0.01
	mug_mesh.material = mug_glow_mat
	mug_liquid.mesh = mug_mesh
	mug_liquid.position = Vector3(-0.25 + 0.28, 0.245, D * 0.1 + 0.1)
	add_child(mug_liquid)

	# Steam particles (animated spheres above mug)
	for si in range(3):
		var steam_mat := StandardMaterial3D.new()
		steam_mat.albedo_color = Color(0.9, 0.85, 0.75, 0.4)
		steam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		steam_mat.emission_enabled = true
		steam_mat.emission = Color(0.8, 0.75, 0.7)
		steam_mat.emission_energy_multiplier = 0.3
		_steam_mats.append(steam_mat)
		var steam_mi := MeshInstance3D.new()
		var steam_mesh := SphereMesh.new()
		steam_mesh.radius = 0.025 + float(si) * 0.01
		steam_mesh.height = steam_mesh.radius * 2.0
		steam_mesh.material = steam_mat
		steam_mi.position = Vector3(-0.25 + 0.28, 0.27 + float(si) * 0.06, D * 0.1 + 0.1)
		add_child(steam_mi)

	# ── COFFEE MACHINE (right area) ───────────────────────────────────────────
	# Body
	_add_box(Vector3(W * 0.33, 0.52, D * 0.38), Vector3(0.48, 0.82, 0.36),
		ACCENT.darkened(0.6), 0.72, 0.22)
	# Top cover
	_add_box(Vector3(W * 0.33, 0.96, D * 0.38), Vector3(0.44, 0.06, 0.32),
		ACCENT.darkened(0.5), 0.6, 0.3)
	# Screen display
	_brew_mat = StandardMaterial3D.new()
	_brew_mat.albedo_color = Color("#220e00")
	_brew_mat.emission_enabled = true
	_brew_mat.emission = ACCENT
	_brew_mat.emission_energy_multiplier = 1.5
	var brew_screen := MeshInstance3D.new()
	var brew_mesh := BoxMesh.new()
	brew_mesh.size = Vector3(0.28, 0.18, 0.01)
	brew_mesh.material = _brew_mat
	brew_screen.mesh = brew_mesh
	brew_screen.position = Vector3(W * 0.33, 0.7, D * 0.38 - 0.19)
	add_child(brew_screen)
	# Button panel
	for bi in range(3):
		var btn_mat := StandardMaterial3D.new()
		btn_mat.albedo_color = ACCENT if bi == 1 else ACCENT.darkened(0.55)
		btn_mat.emission_enabled = true
		btn_mat.emission = ACCENT if bi == 1 else ACCENT.darkened(0.55)
		btn_mat.emission_energy_multiplier = 1.2 if bi == 1 else 0.3
		_pod_mats.append(btn_mat)
		var btn_mi := MeshInstance3D.new()
		var btn_mesh := CylinderMesh.new()
		btn_mesh.top_radius = 0.025
		btn_mesh.bottom_radius = 0.025
		btn_mesh.height = 0.02
		btn_mesh.material = btn_mat
		btn_mi.mesh = btn_mesh
		btn_mi.position = Vector3(W * 0.33 - 0.08 + float(bi) * 0.08, 0.52, D * 0.38 - 0.19)
		add_child(btn_mi)
	# Spout and drip
	_add_box(Vector3(W * 0.33, 0.3, D * 0.38 - 0.15), Vector3(0.06, 0.12, 0.06),
		ACCENT.darkened(0.78), 0.7, 0.3)
	_brew_drip_mat = StandardMaterial3D.new()
	_brew_drip_mat.albedo_color = ACCENT.darkened(0.3)
	_brew_drip_mat.emission_enabled = true
	_brew_drip_mat.emission = ACCENT.darkened(0.2)
	_brew_drip_mat.emission_energy_multiplier = 0.8
	var drip_mi := MeshInstance3D.new()
	var drip_mesh := SphereMesh.new()
	drip_mesh.radius = 0.025
	drip_mesh.height = 0.05
	drip_mesh.material = _brew_drip_mat
	drip_mi.position = Vector3(W * 0.33, 0.2, D * 0.38 - 0.15)
	add_child(drip_mi)

	# ── CHARGING PODS (left wall) ─────────────────────────────────────────────
	for pi in range(3):
		var pod_z: float = -D * 0.25 + float(pi) * D * 0.28
		_add_box(Vector3(-W * 0.41, 0.42, pod_z), Vector3(0.3, 0.72, 0.34),
			ACCENT.darkened(0.67), 0.75, 0.15)
		# Pod window
		_add_box(Vector3(-W * 0.41, 0.5, pod_z - 0.18), Vector3(0.22, 0.4, 0.01),
			Color(0.08, 0.05, 0.02), 0.2, 0.2)
		# Charge indicator bar track
		_add_box(Vector3(-W * 0.41 + 0.17, 0.42, pod_z), Vector3(0.04, 0.6, 0.06),
			ACCENT.darkened(0.8), 0.7, 0.1)
		# Fill bar (emissive)
		var fill_mat := StandardMaterial3D.new()
		var fill_lvl := 0.3 + float(pi) * 0.3
		fill_mat.albedo_color = ACCENT.lerp(Color("#44ff44"), fill_lvl)
		fill_mat.emission_enabled = true
		fill_mat.emission = ACCENT.lerp(Color("#44ff44"), fill_lvl)
		fill_mat.emission_energy_multiplier = 1.5
		_pod_mats.append(fill_mat)
		var fill_mi := MeshInstance3D.new()
		var fill_mesh := BoxMesh.new()
		fill_mesh.size = Vector3(0.04, 0.6 * fill_lvl, 0.06)
		fill_mesh.material = fill_mat
		fill_mi.position = Vector3(-W * 0.41 + 0.17, 0.42 - 0.3 + 0.3 * fill_lvl, pod_z)
		add_child(fill_mi)
		# Pod LED
		var led_mat := StandardMaterial3D.new()
		led_mat.albedo_color = Color("#44ff44") if fill_lvl > 0.7 else Color("#ff8822")
		led_mat.emission_enabled = true
		led_mat.emission = led_mat.albedo_color
		led_mat.emission_energy_multiplier = 2.2
		_pod_mats.append(led_mat)
		var led_mi := MeshInstance3D.new()
		var led_mesh := SphereMesh.new()
		led_mesh.radius = 0.03
		led_mesh.height = 0.06
		led_mesh.material = led_mat
		led_mi.position = Vector3(-W * 0.41 + 0.17, 0.78, pod_z - 0.18)
		add_child(led_mi)

	# ── PLANT (front-left corner) ─────────────────────────────────────────────
	_plant_bob_node = Node3D.new()
	_plant_bob_node.position = Vector3(-W * 0.35, 0.0, -D * 0.32)
	add_child(_plant_bob_node)
	# Pot
	_add_box_to(_plant_bob_node, Vector3(0.0, 0.1, 0.0), Vector3(0.2, 0.2, 0.2),
		Color("#3a2211"), 0.9, 0.0)
	_add_box_to(_plant_bob_node, Vector3(0.0, 0.21, 0.0), Vector3(0.22, 0.04, 0.22),
		Color("#442211"), 0.85, 0.0)
	# Stem
	_add_box_to(_plant_bob_node, Vector3(0.0, 0.35, 0.0), Vector3(0.04, 0.28, 0.04),
		Color("#1a5a18"), 0.9, 0.0)
	# Leaf clusters
	for leaf in range(4):
		var lx: float = [-0.12, 0.12, -0.06, 0.08][leaf]
		var ly: float = [0.38, 0.44, 0.55, 0.5][leaf]
		var lr: float = [0.14, 0.12, 0.16, 0.11][leaf]
		var leaf_mi := MeshInstance3D.new()
		var leaf_mesh := SphereMesh.new()
		leaf_mesh.radius = lr
		leaf_mesh.height = lr * 1.4
		var leaf_mat := StandardMaterial3D.new()
		leaf_mat.albedo_color = Color(0.1, 0.45 - leaf * 0.04, 0.15)
		leaf_mat.roughness = 0.9
		leaf_mesh.material = leaf_mat
		leaf_mi.mesh = leaf_mesh
		leaf_mi.position = Vector3(lx, ly, 0.0)
		_plant_bob_node.add_child(leaf_mi)

	# ── CONDUIT (back wall) ───────────────────────────────────────────────────
	_add_box(Vector3(0.0, 0.06, D * 0.5 - WALL_T - 0.08), Vector3(W - 0.2, 0.1, 0.1),
		Color("#1a1006"), 0.65, 0.3)
	for ci in range(int(W)):
		var cx: float = -W * 0.38 + float(ci) * (W * 0.76 / float(max(int(W) - 1, 1)))
		var cm := StandardMaterial3D.new()
		cm.albedo_color = ac
		cm.emission_enabled = true
		cm.emission = ac
		cm.emission_energy_multiplier = 0.5
		_pod_mats.append(cm)
		var c_mi := MeshInstance3D.new()
		var c_mesh := SphereMesh.new()
		c_mesh.radius = 0.038
		c_mesh.height = 0.076
		c_mesh.material = cm
		c_mi.mesh = c_mesh
		c_mi.position = Vector3(cx, 0.09, D * 0.5 - WALL_T - 0.08)
		add_child(c_mi)

	# ── LIGHTS ────────────────────────────────────────────────────────────────
	_room_light = OmniLight3D.new()
	_room_light.position = Vector3(0.0, 1.8, 0.0)
	_room_light.light_color = ACCENT
	_room_light.light_energy = 1.1
	_room_light.omni_range = 6.0
	add_child(_room_light)

	# Warm couch light
	var couch_light := OmniLight3D.new()
	couch_light.position = Vector3(-0.25, 1.0, D * 0.32)
	couch_light.light_color = ACCENT
	couch_light.light_energy = 0.65
	couch_light.omni_range = 3.0
	add_child(couch_light)

	# Coffee machine light
	var brew_light := OmniLight3D.new()
	brew_light.position = Vector3(W * 0.33, 0.6, D * 0.38 - 0.3)
	brew_light.light_color = ACCENT
	brew_light.light_energy = 0.5
	brew_light.omni_range = 1.8
	add_child(brew_light)

	# ── LABELS ─────────────────────────────────────────────────────────────────
	var lbl := Label3D.new()
	lbl.text = "BREAK ROOM"
	lbl.pixel_size = 0.006
	lbl.font_size = 32
	lbl.modulate = ACCENT
	lbl.position = Vector3(0.0, 0.14, -D * 0.5 + 0.06)
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	add_child(lbl)

	_idle_lbl = Label3D.new()
	_idle_lbl.text = "Everybody's working..."
	_idle_lbl.pixel_size = 0.005
	_idle_lbl.font_size = 18
	_idle_lbl.modulate = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.45)
	_idle_lbl.position = Vector3(0.0, -0.05, -D * 0.5 + 0.06)
	_idle_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_idle_lbl.no_depth_test = true
	add_child(_idle_lbl)

# ── Helpers ───────────────────────────────────────────────────────────────────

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
	roughness: float = 0.6, metallic: float = 0.0,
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
		mat.emission_energy_multiplier = 2.0
	mesh.material = mat
	mi.mesh = mesh
	mi.position = pos
	add_child(mi)
	deco_nodes.append(mi as Node3D)

func _add_box(
	pos: Vector3, size: Vector3, color: Color,
	roughness: float = 0.6, metallic: float = 0.0,
	emissive: bool = false
) -> void:
	_add_box_to(self, pos, size, color, roughness, metallic, emissive)

func _add_box_to(
	parent: Node3D, pos: Vector3, size: Vector3, color: Color,
	roughness: float = 0.6, metallic: float = 0.0,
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
		mat.emission_energy_multiplier = 2.0
	mesh.material = mat
	mi.mesh = mesh
	mi.position = pos
	parent.add_child(mi)

func update_wall_opacity(cam_pos: Vector3) -> void:
	var rp: Vector3 = global_position
	_wall_back_target  = 0.0 if cam_pos.z > rp.z else 1.0
	_wall_left_target  = 0.0 if cam_pos.x < rp.x else 1.0
	_wall_right_target = 0.0 if cam_pos.x > rp.x else 1.0

# ── Per-frame ─────────────────────────────────────────────────────────────────

func _process(delta: float) -> void:
	_anim_timer += delta

	# Room pulsing light
	if _room_light:
		var pulse := sin(_anim_timer * 1.3) * 0.11 + 1.0
		_room_light.light_energy = pulse * 1.1

	# Coffee machine screen
	if _brew_mat:
		var brew_bright := sin(_anim_timer * 2.0) * 0.25 + 1.2
		_brew_mat.emission_energy_multiplier = brew_bright

	# Coffee drip animation
	if _brew_drip_mat:
		var drip := sin(_anim_timer * 4.5) * 0.4 + 0.7
		_brew_drip_mat.emission_energy_multiplier = drip * 0.8
		_brew_drip_mat.albedo_color.a = drip

	# Steam above mug
	for si in range(_steam_mats.size()):
		var sm: StandardMaterial3D = _steam_mats[si]
		var steam_alpha := sin(_anim_timer * 1.8 + float(si) * 1.2) * 0.15 + 0.28
		sm.albedo_color.a = steam_alpha
		sm.emission_energy_multiplier = steam_alpha * 1.2

	# Plant gentle sway
	if _plant_bob_node:
		_plant_bob_node.rotation.z = sin(_anim_timer * 0.85) * 0.04
		_plant_bob_node.rotation.x = sin(_anim_timer * 0.65) * 0.02

	# Idle worker label
	if _idle_lbl:
		var idle_count := 0
		for bid: String in GameManager.bots.keys():
			if GameManager.bots[bid].get("state", 0) == GameManager.BotState.IDLE:
				idle_count += 1
		if idle_count > 0:
			_idle_lbl.text = str(idle_count) + " bot" + ("s" if idle_count > 1 else "") + " resting"
			var ib := sin(_anim_timer * 2.0) * 0.15 + 0.8
			_idle_lbl.modulate = Color(0.5, 1.0, 0.6, ib)
		else:
			_idle_lbl.text = "Everybody's working..."
			_idle_lbl.modulate = Color(ACCENT.r, ACCENT.g, ACCENT.b, 0.4)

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
