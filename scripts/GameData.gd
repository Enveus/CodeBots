extends Node

signal data_changed()

const SAVE_PATH := "user://codebots.json"

# Fixed id of the permanent Overseer Office — a project that always exists,
# maps to the base directory itself, and can never be deleted.
const OVERSEER_ID := "overseer"

var settings: Dictionary = {
	"projects_base_dir": "",
	"openrouter_api_key": "",
	# Phase-tiered model selection — leave blank to use the bot's configured model.
	# When set, the BotSessionController picks the tier model that matches the
	# current workflow phase's `model_tier` field. Cheap models = "fast",
	# strong models = "smart"; phases with no tier or unset tier fall back to
	# the bot's own `model`.
	"model_fast": "",
	"model_smart": "",
}
var projects: Array = []
var workers: Array = []

# Runtime-only model capability cache — populated by ModelPicker from OpenRouter /models.
# Not persisted. Keys = model_id, values = {context_length, max_completion_tokens}.
var model_registry: Dictionary = {}

# Per-bot session state — survives hot reload (not saved to disk)
var session_chat: Dictionary = {}  # bot_id -> Array[String] (BBCode display lines)
var session_api: Dictionary = {}   # bot_id -> Array[Dictionary] (OpenRouter message history)
# Note: inter-bot messaging is now handled by MessageBus autoload

func _ready() -> void:
	load_data()
	ensure_overseer_office()

# ── Persistence ──────────────────────────────────────────────────────────────

func save_data() -> void:
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file:
		file.store_string(JSON.stringify({
			"settings": settings,
			"projects": projects,
			"workers": workers,
		}, "\t"))
		file.close()

func load_data() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
	if not file:
		return
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not (parsed is Dictionary):
		return
	var data: Dictionary = parsed
	settings.merge(data.get("settings", {}), true)
	projects = data.get("projects", [])
	workers = data.get("workers", [])

# ── Workers ───────────────────────────────────────────────────────────────────

func add_worker(p_name: String, p_color: String, p_style: int, p_model: String = "",
		p_personality: String = "", p_values: String = "") -> Dictionary:
	var w: Dictionary = {
		"id": _uid(p_name),
		"name": p_name,
		"color": p_color,
		"style": p_style,
		"model": p_model,
		"personality": p_personality,
		"values": p_values,
		"tools_enabled": true,
		"autonomous_enabled": false,
		"idle_timeout_minutes": 0,
		"reflection_enabled": false,
		"mode": "apply",
		"max_auto_cost": 0.05,
		"current_project_id": "",
		"queue": [],
	}
	workers.append(w)
	save_data()
	return w

func get_worker(worker_id: String) -> Dictionary:
	for w: Dictionary in workers:
		if w.get("id", "") == worker_id:
			return w
	return {}

# ── Projects ──────────────────────────────────────────────────────────────────

func add_project(p_name: String, p_path: String, p_worker_id: String) -> void:
	# Each project owns a real folder on disk — create it if it doesn't exist
	# yet. An already-existing folder is reused as-is.
	if not p_path.is_empty() and not DirAccess.dir_exists_absolute(p_path):
		var mk_err: Error = DirAccess.make_dir_recursive_absolute(p_path)
		if mk_err != OK:
			push_warning("Could not create project folder: " + p_path)
	var p: Dictionary = {
		"id": _uid(p_name),
		"name": p_name,
		"folder_path": p_path,
		"worker_id": p_worker_id,
	}
	projects.append(p)
	_assign_to_worker(p["id"], p_worker_id)
	save_data()
	data_changed.emit()

## Guarantees the permanent Overseer Office project exists, mapped to the base
## directory. Its room is always present; it can never be deleted.
func ensure_overseer_office() -> void:
	for p: Dictionary in projects:
		if p.get("id", "") == OVERSEER_ID:
			p["folder_path"] = get_base_dir()  # keep synced with settings
			return
	projects.insert(0, {
		"id": OVERSEER_ID,
		"name": "Overseer Office",
		"folder_path": get_base_dir(),
		"worker_id": "",
		"is_overseer": true,
	})
	save_data()

## Places a worker in the permanent Overseer Office (works on the base dir).
## Frees the previous occupant, if any.
func assign_worker_to_overseer(worker_id: String) -> void:
	ensure_overseer_office()
	for p: Dictionary in projects:
		if p.get("id", "") == OVERSEER_ID:
			var prev: String = p.get("worker_id", "") as String
			if not prev.is_empty() and prev != worker_id:
				for w: Dictionary in workers:
					if w.get("id", "") == prev:
						w["current_project_id"] = ""
			p["worker_id"] = worker_id
			break
	for w: Dictionary in workers:
		if w.get("id", "") == worker_id:
			w["current_project_id"] = OVERSEER_ID
			break
	save_data()
	data_changed.emit()

func _assign_to_worker(project_id: String, worker_id: String) -> void:
	for i in range(workers.size()):
		if workers[i]["id"] == worker_id:
			if workers[i]["current_project_id"] == "":
				workers[i]["current_project_id"] = project_id
			else:
				(workers[i]["queue"] as Array).append(project_id)
			return

func update_worker_model(worker_name: String, model: String) -> void:
	for i in range(workers.size()):
		if workers[i].get("name", "") == worker_name:
			workers[i]["model"] = model
			save_data()
			return

func update_worker_tools(worker_name: String, enabled: bool) -> void:
	for i in range(workers.size()):
		if workers[i].get("name", "") == worker_name:
			workers[i]["tools_enabled"] = enabled
			save_data()
			return

func update_worker_color(worker_name: String, color: String) -> void:
	for i in range(workers.size()):
		if workers[i].get("name", "") == worker_name:
			workers[i]["color"] = color
			save_data()
			data_changed.emit()
			return

func update_worker_config(worker_name: String, key: String, value: Variant) -> void:
	for i in range(workers.size()):
		if workers[i].get("name", "") == worker_name:
			workers[i][key] = value
			save_data()
			return

func remove_worker(worker_name: String) -> void:
	for i in range(workers.size() - 1, -1, -1):
		if workers[i].get("name", "") == worker_name:
			var wid: String = workers[i].get("id", "")
			workers.remove_at(i)
			# Unassign from any project that references this worker
			for j in range(projects.size()):
				if projects[j].get("worker_id", "") == wid:
					projects[j]["worker_id"] = ""
			save_data()
			data_changed.emit()
			return

func remove_project(project_id: String, delete_folder: bool = false) -> void:
	if project_id == OVERSEER_ID:
		return  # the Overseer Office is permanent
	for i in range(projects.size() - 1, -1, -1):
		if projects[i].get("id", "") == project_id:
			var wid: String = projects[i].get("worker_id", "")
			var folder_path: String = projects[i].get("folder_path", "") as String
			projects.remove_at(i)
			# Free the worker's current slot and advance their queue
			for j in range(workers.size()):
				if workers[j].get("id", "") == wid:
					var q: Array = workers[j].get("queue", [])
					workers[j]["current_project_id"] = q.pop_front() if not q.is_empty() else ""
			save_data()
			data_changed.emit()
			# Optionally move the project folder to the system trash —
			# never the base directory itself, even if a legacy project record
			# points there.
			if delete_folder and not folder_path.is_empty() \
					and folder_path != get_base_dir():
				if DirAccess.dir_exists_absolute(folder_path):
					var err: Error = OS.move_to_trash(folder_path)
					if err != OK:
						push_warning("Could not move folder to trash: " + folder_path)
			return

# ── Settings ──────────────────────────────────────────────────────────────────

func get_model_limits(model_id: String) -> Dictionary:
	return model_registry.get(model_id, {}) as Dictionary

func set_model_limits(model_id: String, context_length: int, max_completion_tokens: int) -> void:
	model_registry[model_id] = {
		"context_length": context_length,
		"max_completion_tokens": max_completion_tokens,
	}

func update_setting(key: String, value: String) -> void:
	settings[key] = value
	save_data()

# ── Util ──────────────────────────────────────────────────────────────────────

## The root directory the station works inside — the Overseer's domain.
## New projects are created as subfolders of this. Defaults to the game's own
## CodeBots folder; an explicit projects_base_dir in settings overrides it.
func get_base_dir() -> String:
	var configured: String = (settings.get("projects_base_dir", "") as String).strip_edges()
	if not configured.is_empty():
		return configured
	return ProjectSettings.globalize_path("res://").rstrip("/")

func _uid(base: String) -> String:
	return base.to_lower().replace(" ", "_") + "_" + str(int(Time.get_unix_time_from_system()))
