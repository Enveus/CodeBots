extends Node3D

# ── UI references ─────────────────────────────────────────────────────────────
var _ui_layer: CanvasLayer
var _clock_label: Label
var _bot_panel: BotPanel
var _autonomous_controller: AutonomousController

var _settings_dialog: SettingsDialog
var _add_project_dialog: AddProjectDialog
var _char_select: CharacterSelect
var _bot_settings: BotSettingsDialog
var _room_details: Node  # RoomDetailsDialog (loaded dynamically)

# ── 3D references ─────────────────────────────────────────────────────────────
var _star_field: MultiMeshInstance3D = null
var _cam: Camera3D = null
var _anim_timer: float = 0.0

# ── Camera zoom ───────────────────────────────────────────────────────────────
var _cam_size_target: float = 13.0
const CAM_SIZE_MIN := 4.0
const CAM_SIZE_MAX := 30.0

# ── Camera orbit / pan ────────────────────────────────────────────────────────
var _cam_angle:  float   = -PI * 0.25  # -45° — front-right, rooms face camera
var _cam_radius: float   = 14.142      # horizontal distance from pivot
var _cam_height: float   = 10.0        # Y elevation above pivot
var _cam_pivot:  Vector3 = Vector3.ZERO
const CAM_PAN_SPEED   := 8.0
const CAM_ORBIT_SPEED := 1.8

# ── Mouse drag ────────────────────────────────────────────────────────────────
var _panning:  bool = false   # middle-mouse held → drag-pan
var _rotating: bool = false   # right-mouse held  → drag-rotate
const ROTATE_SENSITIVITY := 0.008  # radians per pixel of horizontal drag
const PAN_VERTICAL_BOOST := 1.6    # compensates for the camera's downward tilt

func _ready() -> void:
	GameManager.clear_bots()
	GameData.ensure_overseer_office()  # permanent room, also survives hot reload
	_setup_3d_world()
	_setup_dialogs()
	_setup_ui()
	_setup_hot_reload()
	GameManager.bot_selected.connect(_on_bot_selected)
	GameManager.room_selected.connect(_on_room_selected)
	_bot_panel.settings_requested.connect(_on_bot_settings_requested)

# ═══════════════════════════════════════════════════════════════════════════════
# 3D World — Camera3D in the main Viewport (no SubViewport needed)
# HUD CanvasLayer composites over 3D automatically in Godot 4
# ═══════════════════════════════════════════════════════════════════════════════

func _setup_3d_world() -> void:
	# ── Environment ───────────────────────────────────────────────────────────
	var env_node := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#06040e")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#405080")
	env.ambient_light_energy = 1.8
	env_node.environment = env
	add_child(env_node)

	# ── Key light (cool blue-white from upper-left) ───────────────────────────
	var key_light := DirectionalLight3D.new()
	key_light.rotation_degrees = Vector3(-52.0, 25.0, 0.0)
	key_light.light_color = Color("#b8d0ff")
	key_light.light_energy = 2.4
	key_light.shadow_enabled = false
	add_child(key_light)

	# ── Fill light (warm dim from opposite side) ──────────────────────────────
	var fill_light := DirectionalLight3D.new()
	fill_light.rotation_degrees = Vector3(-28.0, -155.0, 0.0)
	fill_light.light_color = Color("#4020a0")
	fill_light.light_energy = 1.0
	fill_light.shadow_enabled = false
	add_child(fill_light)

	# ── Isometric orthographic camera ─────────────────────────────────────────
	_cam = Camera3D.new()
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.size = _cam_size_target
	_cam.near = 0.1
	_cam.far = 300.0
	add_child(_cam)
	_update_cam_transform()
	_cam.make_current()

	# ── Anti-aliasing (massive quality improvement) ────────────────────────────
	get_viewport().msaa_3d = Viewport.MSAA_4X
	get_viewport().screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA

	# ── Station-floor deck ────────────────────────────────────────────────────
	_build_station_deck()

	# ── 3D star field ─────────────────────────────────────────────────────────
	_create_starfield()

	# ── Nebula atmosphere clouds ───────────────────────────────────────────────
	_create_nebula()

	# ── Station node ─────────────────────────────────────────────────────────
	var station := Node3D.new()
	station.set_script(load("res://scripts/Station.gd"))
	add_child(station)

# ── Station deck (large platform under rooms) ─────────────────────────────────

func _build_station_deck() -> void:
	# Main floor slab
	var floor_mi := MeshInstance3D.new()
	var floor_mesh := BoxMesh.new()
	floor_mesh.size = Vector3(60.0, 0.08, 60.0)
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color("#0e1628")
	floor_mat.roughness = 0.9
	floor_mat.metallic = 0.05
	floor_mesh.material = floor_mat
	floor_mi.position = Vector3(0.0, -0.42, 0.0)
	floor_mi.mesh = floor_mesh
	add_child(floor_mi)

	# Circuit grid lines on the deck (horizontal + vertical strips)
	var grid_mat := StandardMaterial3D.new()
	grid_mat.albedo_color = Color(0.0, 0.0, 0.0, 1.0)
	grid_mat.emission_enabled = true
	grid_mat.emission = Color(0.0, 0.55, 0.85)
	grid_mat.emission_energy_multiplier = 0.35

	var h_mesh := BoxMesh.new()
	h_mesh.size = Vector3(60.0, 0.015, 0.04)
	h_mesh.material = grid_mat

	var v_mesh := BoxMesh.new()
	v_mesh.size = Vector3(0.04, 0.015, 60.0)
	v_mesh.material = grid_mat

	var step := 2.5
	var half := 30.0
	var z := -half
	while z <= half:
		var hmi := MeshInstance3D.new()
		hmi.mesh = h_mesh
		hmi.position = Vector3(0.0, -0.375, z)
		add_child(hmi)
		z += step

	var x := -half
	while x <= half:
		var vmi := MeshInstance3D.new()
		vmi.mesh = v_mesh
		vmi.position = Vector3(x, -0.375, 0.0)
		add_child(vmi)
		x += step

	# Subtle ambient floor light
	var floor_light := OmniLight3D.new()
	floor_light.position = Vector3(0.0, -0.2, 0.0)
	floor_light.light_color = Color(0.1, 0.3, 0.7)
	floor_light.light_energy = 1.2
	floor_light.omni_range = 30.0
	add_child(floor_light)

# ── Star field ────────────────────────────────────────────────────────────────

func _create_starfield() -> void:
	# Shared sphere mesh for all stars
	var sphere := SphereMesh.new()
	sphere.radius = 0.16
	sphere.height = 0.32
	sphere.radial_segments = 4
	sphere.rings = 2

	var star_mat := StandardMaterial3D.new()
	star_mat.albedo_color = Color(0.85, 0.92, 1.0)
	star_mat.emission_enabled = true
	star_mat.emission = Color(0.85, 0.92, 1.0)
	star_mat.emission_energy_multiplier = 5.0

	sphere.material = star_mat

	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = sphere
	mm.instance_count = 420

	var rng := RandomNumberGenerator.new()
	rng.seed = 99991
	for i in range(420):
		var theta := rng.randf_range(0.0, TAU)
		var cos_phi := rng.randf_range(-1.0, 1.0)
		var sin_phi := sqrt(1.0 - cos_phi * cos_phi)
		var r := rng.randf_range(38.0, 110.0)
		var pos := Vector3(
			r * sin_phi * cos(theta),
			r * sin_phi * sin(theta),
			r * cos_phi
		)
		var scale_v := rng.randf_range(0.15, 1.4)
		var basis := Basis.IDENTITY.scaled(Vector3(scale_v, scale_v, scale_v))
		mm.set_instance_transform(i, Transform3D(basis, pos))

	_star_field = MultiMeshInstance3D.new()
	_star_field.multimesh = mm
	add_child(_star_field)

	# Bright neon accent stars — cyan, pink, purple
	var accent_rng := RandomNumberGenerator.new()
	accent_rng.seed = 12345
	var accent_colors: Array[Color] = [
		Color("#00e5ff"), Color("#ff0077"), Color("#9500ff"),
		Color("#00ffaa"), Color("#ffaa00"),
	]
	for i in range(18):
		var theta2 := accent_rng.randf_range(0.0, TAU)
		var phi2 := accent_rng.randf_range(0.0, PI)
		var r2 := accent_rng.randf_range(30.0, 80.0)
		var pos2 := Vector3(
			r2 * sin(phi2) * cos(theta2),
			r2 * sin(phi2) * sin(theta2),
			r2 * cos(phi2)
		)
		var bright_mi := MeshInstance3D.new()
		var bright_sphere := SphereMesh.new()
		bright_sphere.radius = accent_rng.randf_range(0.3, 0.8)
		bright_sphere.height = bright_sphere.radius * 2.0
		bright_sphere.radial_segments = 4
		bright_sphere.rings = 2
		var bright_mat := StandardMaterial3D.new()
		var c: Color = accent_colors[i % accent_colors.size()]
		bright_mat.albedo_color = c
		bright_mat.emission_enabled = true
		bright_mat.emission = c
		bright_mat.emission_energy_multiplier = 4.0
		bright_sphere.material = bright_mat
		bright_mi.mesh = bright_sphere
		bright_mi.position = pos2
		add_child(bright_mi)

# ── Nebula clouds ─────────────────────────────────────────────────────────────

func _create_nebula() -> void:
	var clouds: Array = [
		[Vector3(-45.0,  15.0, -55.0), 18.0, Color(0.45, 0.0,  0.8,  0.05)],
		[Vector3( 65.0,   8.0,  35.0), 14.0, Color(0.0,  0.55, 0.85, 0.06)],
		[Vector3(-15.0, -20.0,  65.0), 20.0, Color(0.75, 0.0,  0.4,  0.04)],
		[Vector3( 40.0,  25.0, -40.0), 12.0, Color(0.0,  0.8,  0.5,  0.05)],
		[Vector3(-60.0,   5.0,  20.0), 16.0, Color(0.25, 0.0,  0.75, 0.04)],
	]
	for cloud_data: Array in clouds:
		var pos: Vector3 = cloud_data[0] as Vector3
		var radius: float = cloud_data[1] as float
		var color: Color = cloud_data[2] as Color
		var mi := MeshInstance3D.new()
		var cloud_sphere := SphereMesh.new()
		cloud_sphere.radius = radius
		cloud_sphere.height = radius * 2.0
		cloud_sphere.radial_segments = 12
		cloud_sphere.rings = 8
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		cloud_sphere.material = mat
		mi.mesh = cloud_sphere
		mi.position = pos
		add_child(mi)

# ═══════════════════════════════════════════════════════════════════════════════
# Dialogs
# ═══════════════════════════════════════════════════════════════════════════════

func _setup_dialogs() -> void:
	_settings_dialog = SettingsDialog.new()
	add_child(_settings_dialog)

	_char_select = CharacterSelect.new()
	add_child(_char_select)

	_add_project_dialog = AddProjectDialog.new()
	add_child(_add_project_dialog)

	_bot_settings = BotSettingsDialog.new()
	add_child(_bot_settings)

	_room_details = CanvasLayer.new()
	_room_details.set_script(load("res://scripts/dialogs/RoomDetailsDialog.gd"))
	add_child(_room_details)

	_char_select.worker_created.connect(_on_worker_created)
	_add_project_dialog.request_char_select.connect(_on_request_char_select)

func _on_request_char_select() -> void:
	_char_select.show_dialog()

## A new worker came back from Character Select. An Overseer worker is placed
## straight into the permanent Overseer Office; any other worker continues to
## the Add Project flow to pick or create a project folder.
func _on_worker_created(worker: Dictionary) -> void:
	if worker.get("overseer", false):
		_create_overseer_worker(worker)
	else:
		_add_project_dialog.receive_worker(worker)

func _create_overseer_worker(worker: Dictionary) -> void:
	var w: Dictionary = GameData.add_worker(
		str(worker.get("name", "WORKER")),
		str(worker.get("color", "#00ccff")),
		int(worker.get("style", 0)),
		str(worker.get("model", "")),
		str(worker.get("personality", "")),
		str(worker.get("values", ""))
	)
	GameData.assign_worker_to_overseer(str(w.get("id", "")))
	_seed_overseer_self(str(w.get("name", "")), w)

## Writes the initial self.json + birth memory for a new Overseer worker,
## rooted in the base directory it now tends.
func _seed_overseer_self(bot_name: String, w: Dictionary) -> void:
	var folder := GameData.get_base_dir()
	if bot_name.is_empty() or folder.is_empty():
		return
	var bs := BotSelf.load_or_create(folder, bot_name)
	bs.role = "skilled programmer"
	var personality: String = w.get("personality", "") as String
	var vals: String = w.get("values", "") as String
	if not personality.is_empty():
		bs.personality = personality
	if not vals.is_empty():
		bs.values = vals
	bs.origin = ("You came online in the Overseer Office, tending the CodeBots " +
		"station itself — the world you and the other bots live in.")
	bs.save()
	var mem := MemoryStream.load(folder, bot_name)
	mem.record("milestone",
		bot_name + " came online in the Overseer Office, born a skilled " +
		"programmer and keeper of the station.", 9, ["birth"])

# ═══════════════════════════════════════════════════════════════════════════════
# 2D HUD (CanvasLayer — renders over 3D automatically)
# ═══════════════════════════════════════════════════════════════════════════════

func _setup_ui() -> void:
	_ui_layer = CanvasLayer.new()
	_ui_layer.layer = 1
	add_child(_ui_layer)
	_create_hud()
	_create_bot_panel()
	_create_debug_overlay()
	UITheme.apply_global_font(get_tree().root)

func _create_hud() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_layer.add_child(root)

	# Solid HUD bar
	var bar := ColorRect.new()
	bar.color = Color("#0c0b1e")
	bar.size = Vector2(1280, 42)
	bar.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(bar)

	# HUD bottom glow (layered for neon depth)
	var glow := ColorRect.new()
	glow.color = Color(0.0, 0.9, 1.0, 0.08)
	glow.size = Vector2(1280, 6)
	glow.position = Vector2(0, 40)
	glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(glow)

	var accent_line := ColorRect.new()
	accent_line.color = Color("#00e5ff")
	accent_line.size = Vector2(1280, 2)
	accent_line.position = Vector2(0, 42)
	accent_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(accent_line)

	# Title
	var title := Label.new()
	title.text = "[ CODEBOT STATION ]"
	title.add_theme_color_override("font_color", Color("#00e5ff"))
	title.add_theme_font_size_override("font_size", 16)
	title.position = Vector2(12, 12)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(title)

	# ⚙ Settings button
	var settings_btn := Button.new()
	settings_btn.text = "⚙ SETTINGS"
	settings_btn.flat = true
	settings_btn.size = Vector2(90, 30)
	settings_btn.position = Vector2(230, 6)
	settings_btn.add_theme_color_override("font_color", Color("#2a5070"))
	settings_btn.add_theme_font_size_override("font_size", 11)
	settings_btn.pressed.connect(func() -> void: _settings_dialog.show_dialog())
	root.add_child(settings_btn)

	# + Add Project
	var add_btn := Button.new()
	add_btn.text = "+ ADD PROJECT"
	add_btn.size = Vector2(120, 30)
	add_btn.position = Vector2(330, 6)
	add_btn.add_theme_color_override("font_color", Color("#00ffaa"))
	add_btn.add_theme_font_size_override("font_size", 11)
	add_btn.pressed.connect(func() -> void: _add_project_dialog.show_dialog())
	root.add_child(add_btn)

	# + Add Worker
	var worker_btn := Button.new()
	worker_btn.text = "+ ADD WORKER"
	worker_btn.size = Vector2(120, 30)
	worker_btn.position = Vector2(456, 6)
	worker_btn.add_theme_color_override("font_color", Color("#9500ff"))
	worker_btn.add_theme_font_size_override("font_size", 11)
	worker_btn.pressed.connect(func() -> void: _char_select.show_dialog())
	root.add_child(worker_btn)

	# Debug toggle
	var debug_btn := Button.new()
	debug_btn.text = "F1 DEBUG"
	debug_btn.flat = true
	debug_btn.size = Vector2(80, 30)
	debug_btn.position = Vector2(584, 6)
	debug_btn.add_theme_color_override("font_color", Color("#1e3044"))
	debug_btn.add_theme_font_size_override("font_size", 11)
	debug_btn.pressed.connect(_toggle_debug)
	root.add_child(debug_btn)

	# System clock
	_clock_label = Label.new()
	_clock_label.add_theme_color_override("font_color", Color("#00aacc"))
	_clock_label.add_theme_font_size_override("font_size", 14)
	_clock_label.position = Vector2(1090, 13)
	_clock_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_clock_label)

	var clock_timer := Timer.new()
	clock_timer.wait_time = 1.0
	clock_timer.autostart = true
	clock_timer.timeout.connect(_update_clock)
	add_child(clock_timer)
	_update_clock()

func _create_bot_panel() -> void:
	_bot_panel = BotPanel.new()
	_bot_panel.size = Vector2(300, 680)
	_bot_panel.position = Vector2(1280, 44)
	_ui_layer.add_child(_bot_panel)

	_autonomous_controller = AutonomousController.new()
	_autonomous_controller.name = "AutonomousController"
	add_child(_autonomous_controller)
	_autonomous_controller.set_bot_panel(_bot_panel)

func _create_debug_overlay() -> void:
	var overlay := Node.new()
	overlay.set_script(load("res://scripts/DebugOverlay.gd"))
	add_child(overlay)

# ═══════════════════════════════════════════════════════════════════════════════
# Hot Reload
# ═══════════════════════════════════════════════════════════════════════════════

func _setup_hot_reload() -> void:
	var hr := Node.new()
	hr.set_script(load("res://scripts/HotReload.gd"))
	add_child(hr)

# ═══════════════════════════════════════════════════════════════════════════════
# Per-frame
# ═══════════════════════════════════════════════════════════════════════════════

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed:
					_cam_size_target = clamp(_cam_size_target - 1.5, CAM_SIZE_MIN, CAM_SIZE_MAX)
					get_viewport().set_input_as_handled()
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed:
					_cam_size_target = clamp(_cam_size_target + 1.5, CAM_SIZE_MIN, CAM_SIZE_MAX)
					get_viewport().set_input_as_handled()
			MOUSE_BUTTON_MIDDLE:
				_panning = mb.pressed   # MMB drag → pan
				get_viewport().set_input_as_handled()
			MOUSE_BUTTON_RIGHT:
				_rotating = mb.pressed  # RMB drag → rotate
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _panning:
			_pan_camera(mm.relative)
			get_viewport().set_input_as_handled()
		elif _rotating:
			_cam_angle += mm.relative.x * ROTATE_SENSITIVITY
			_update_cam_transform()
			get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	_anim_timer += delta
	_handle_camera_input(delta)
	# Clear stale drag state if a button was released over UI or off-window,
	# so the camera never gets "stuck" panning/rotating.
	if _panning and not Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
		_panning = false
	if _rotating and not Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		_rotating = false
	# Slowly drift the star field for a subtle parallax feel
	if _star_field:
		_star_field.rotation_degrees.y = _anim_timer * 0.8
		_star_field.rotation_degrees.x = sin(_anim_timer * 0.12) * 2.0
	# Smooth camera zoom
	if _cam and absf(_cam.size - _cam_size_target) > 0.01:
		_cam.size = lerpf(_cam.size, _cam_size_target, delta * 10.0)
	# Drive wall translucency from camera position
	if _cam and get_tree():
		var cam_pos: Vector3 = _cam.global_position
		for room: Node in get_tree().get_nodes_in_group("rooms"):
			if room.has_method("update_wall_opacity"):
				room.call("update_wall_opacity", cam_pos)

# ═══════════════════════════════════════════════════════════════════════════════
# Camera helpers
# ═══════════════════════════════════════════════════════════════════════════════

func _update_cam_transform() -> void:
	if not _cam:
		return
	_cam.position = Vector3(
		_cam_pivot.x + _cam_radius * cos(_cam_angle),
		_cam_pivot.y + _cam_height,
		_cam_pivot.z + _cam_radius * sin(_cam_angle)
	)
	_cam.look_at(_cam_pivot, Vector3.UP)

func _text_input_has_focus() -> bool:
	var vp := get_viewport()
	if not vp:
		return false
	var focused: Control = vp.gui_get_focus_owner()
	return focused is LineEdit or focused is TextEdit

func _pan_camera(screen_delta: Vector2) -> void:
	if not _cam:
		return
	var vp_height: float = get_viewport().get_visible_rect().size.y
	if vp_height <= 0.0:
		return
	# World units covered by one screen pixel at the current zoom.
	var world_per_px: float = _cam.size / vp_height
	var forward := Vector3(-cos(_cam_angle), 0.0, -sin(_cam_angle))
	var right   := Vector3( sin(_cam_angle), 0.0, -cos(_cam_angle))
	var dx: float = screen_delta.x * world_per_px
	var dy: float = screen_delta.y * world_per_px * PAN_VERTICAL_BOOST
	# Grab-the-world feel: the point under the cursor stays with the cursor.
	_cam_pivot -= right * dx
	_cam_pivot += forward * dy
	_update_cam_transform()

func _handle_camera_input(delta: float) -> void:
	# Don't drive the camera while the user is typing in a dialog text field.
	if _text_input_has_focus():
		return
	var moved := false
	# Orbit — Q rotates CCW (left), E rotates CW (right)
	if Input.is_key_pressed(KEY_Q):
		_cam_angle -= CAM_ORBIT_SPEED * delta
		moved = true
	if Input.is_key_pressed(KEY_E):
		_cam_angle += CAM_ORBIT_SPEED * delta
		moved = true
	# Pan — WASD relative to current camera facing direction
	var forward := Vector3(-cos(_cam_angle), 0.0, -sin(_cam_angle))
	var right   := Vector3( sin(_cam_angle), 0.0, -cos(_cam_angle))
	var pan     := CAM_PAN_SPEED * delta
	if Input.is_key_pressed(KEY_W):
		_cam_pivot += forward * pan
		moved = true
	if Input.is_key_pressed(KEY_S):
		_cam_pivot -= forward * pan
		moved = true
	if Input.is_key_pressed(KEY_A):
		_cam_pivot -= right * pan
		moved = true
	if Input.is_key_pressed(KEY_D):
		_cam_pivot += right * pan
		moved = true
	if moved:
		_update_cam_transform()

# ═══════════════════════════════════════════════════════════════════════════════
# Callbacks
# ═══════════════════════════════════════════════════════════════════════════════

func _toggle_debug() -> void:
	for child in get_children():
		if child.get_script() \
		and (child.get_script() as Script).resource_path.ends_with("DebugOverlay.gd"):
			child.toggle()
			break

func _update_clock() -> void:
	if _clock_label:
		var t := Time.get_time_dict_from_system()
		_clock_label.text = "SYS %02d:%02d:%02d" % [t.hour, t.minute, t.second]

func _on_bot_selected(bot_data: Dictionary) -> void:
	_bot_panel.show_bot(bot_data)

func _on_room_selected(project_data: Dictionary) -> void:
	if _room_details:
		_room_details.call("show_for_room", project_data)

func _on_bot_settings_requested(bot_name: String) -> void:
	_bot_settings.show_for_bot(bot_name)
