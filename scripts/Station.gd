extends Node3D

const ROOM_W    := 4.0
const ROOM_D    := 4.0
const SPACING_X := 5.5
const SPACING_Z := 5.0
const MAX_COLS  := 3

var _room_positions: Array[Vector3] = []

func _ready() -> void:
	GameData.data_changed.connect(_rebuild)
	_rebuild()

func _rebuild() -> void:
	for child in get_children():
		child.free()   # Immediate — prevents one-frame overlap with new rooms
	_room_positions.clear()

	var total_count: int = GameData.projects.size() + 1
	var cols: int = mini(total_count, MAX_COLS)
	var rows: int = int(ceil(float(total_count) / float(cols)))

	var offset_x: float = -float(cols - 1) * SPACING_X * 0.5
	var offset_z: float = -float(rows - 1) * SPACING_Z * 0.5

	# Break room at slot 0
	var br_pos := Vector3(offset_x, 0.0, offset_z)
	_room_positions.append(br_pos)
	var br := Node3D.new()
	br.set_script(load("res://scripts/BreakRoom.gd"))
	add_child(br)
	br.position = br_pos
	br.setup(Vector2(ROOM_W, ROOM_D))

	# Project rooms
	for i in range(GameData.projects.size()):
		var idx: int = i + 1
		var col: int = idx % cols
		var row: int = idx / cols
		var pos := Vector3(
			offset_x + float(col) * SPACING_X,
			0.0,
			offset_z + float(row) * SPACING_Z
		)
		_room_positions.append(pos)

		var project: Dictionary = GameData.projects[i]
		var worker: Dictionary = GameData.get_worker(project.get("worker_id", ""))

		var room := Node3D.new()
		room.set_script(load("res://scripts/Room.gd"))
		add_child(room)
		room.position = pos
		room.setup(project, worker, Vector2(ROOM_W, ROOM_D))

	# Corridor connectors between adjacent rooms
	_build_connectors(cols, rows, offset_x, offset_z)

func _build_connectors(cols: int, rows: int, offset_x: float, offset_z: float) -> void:
	var corridor_mat := StandardMaterial3D.new()
	corridor_mat.albedo_color = Color("#070d1a")
	corridor_mat.roughness = 0.85
	corridor_mat.metallic = 0.1

	var glow_mat := StandardMaterial3D.new()
	glow_mat.albedo_color = Color(0.0, 0.6, 0.9)
	glow_mat.emission_enabled = true
	glow_mat.emission = Color(0.0, 0.55, 0.85)
	glow_mat.emission_energy_multiplier = 0.5

	var total_count := GameData.projects.size() + 1

	# Horizontal connections (same row, adjacent columns)
	for row in range(rows):
		for col in range(cols - 1):
			var idx_a := row * cols + col
			var idx_b := row * cols + col + 1
			if idx_a >= total_count or idx_b >= total_count:
				continue
			var pos_a := Vector3(offset_x + float(col) * SPACING_X, 0.0, offset_z + float(row) * SPACING_Z)
			var pos_b := Vector3(offset_x + float(col + 1) * SPACING_X, 0.0, offset_z + float(row) * SPACING_Z)
			_add_corridor(pos_a, pos_b, corridor_mat, glow_mat, false)

	# Vertical connections (same column, adjacent rows)
	for row in range(rows - 1):
		for col in range(cols):
			var idx_a := row * cols + col
			var idx_b := (row + 1) * cols + col
			if idx_a >= total_count or idx_b >= total_count:
				continue
			var pos_a := Vector3(offset_x + float(col) * SPACING_X, 0.0, offset_z + float(row) * SPACING_Z)
			var pos_b := Vector3(offset_x + float(col) * SPACING_X, 0.0, offset_z + float(row + 1) * SPACING_Z)
			_add_corridor(pos_a, pos_b, corridor_mat, glow_mat, true)

func _add_corridor(
	from: Vector3, to: Vector3,
	mat: StandardMaterial3D, glow_mat: StandardMaterial3D,
	vertical: bool
) -> void:
	var gap_x: float = SPACING_X - ROOM_W
	var gap_z: float = SPACING_Z - ROOM_D
	var corridor_w := 0.6
	var corridor_h := 0.3

	var mid := (from + to) * 0.5

	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	if vertical:
		mesh.size = Vector3(corridor_w, corridor_h, gap_z)
	else:
		mesh.size = Vector3(gap_x, corridor_h, corridor_w)
	mesh.material = mat
	mi.mesh = mesh
	mi.position = Vector3(mid.x, -0.1, mid.z)
	add_child(mi)

	# Side glow strips along the corridor
	for side in [-1, 1]:
		var glow_mi := MeshInstance3D.new()
		var glow_mesh := BoxMesh.new()
		if vertical:
			glow_mesh.size = Vector3(0.04, 0.015, gap_z)
		else:
			glow_mesh.size = Vector3(gap_x, 0.015, 0.04)
		glow_mesh.material = glow_mat
		var offset := Vector3(float(side) * corridor_w * 0.5, corridor_h * 0.5 + 0.01, 0.0) \
			if not vertical \
			else Vector3(0.0, corridor_h * 0.5 + 0.01, float(side) * corridor_w * 0.5)
		glow_mi.mesh = glow_mesh
		glow_mi.position = Vector3(mid.x, -0.1, mid.z) + offset
		add_child(glow_mi)
