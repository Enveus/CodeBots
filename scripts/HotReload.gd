extends Node

# Polls .gd files every INTERVAL seconds. On any change, reloads the main scene.
# Autoloads (GameManager, GameData) are NOT reloaded — only the scene tree restarts.

const INTERVAL := 0.75
const DEBOUNCE_MS := 2000  # wait for a burst of writes to settle before reloading

var _times: Dictionary = {}
var _pending: bool = false
var _last_change_ms: int = 0
var _waiting_logged: bool = false  # avoid spamming the "holding reload" log line

func _ready() -> void:
	_snapshot()
	var timer := Timer.new()
	timer.wait_time = INTERVAL
	timer.autostart = true
	timer.timeout.connect(_check)
	add_child(timer)
	print("[HotReload] Watching scripts/ for changes (scene-reload on save)")

func _snapshot() -> void:
	_times.clear()
	_scan(ProjectSettings.globalize_path("res://scripts"))
	_scan(ProjectSettings.globalize_path("res://scripts/dialogs"))

func _scan(dir_path: String) -> void:
	var dir := DirAccess.open(dir_path)
	if not dir:
		return
	dir.list_dir_begin()
	var fname := dir.get_next()
	while fname != "":
		if fname.ends_with(".gd"):
			var full := dir_path.path_join(fname)
			_times[full] = FileAccess.get_modified_time(full)
		fname = dir.get_next()
	dir.list_dir_end()

func _check() -> void:
	# Detect any change and refresh the snapshot so we don't re-fire on it.
	for path: String in _times:
		var t := FileAccess.get_modified_time(path)
		if t != _times[path]:
			_times[path] = t
			_pending = true
			_last_change_ms = Time.get_ticks_msec()
			print("[HotReload] Changed: " + path.get_file())
	# Debounced live reload: reload once writes have settled.
	if _pending and Time.get_ticks_msec() - _last_change_ms >= DEBOUNCE_MS:
		# Never reload while a bot session is live. Those file writes ARE the
		# bot's own work — reloading now would destroy the running session mid-
		# task and force an expensive resume that re-sends the whole context
		# (the cause of the runaway token cost). Hold the reload; the session
		# ends by clearing agent_working, and the next _check fires it once,
		# cleanly, with every change applied.
		if GameManager.agent_working:
			if not _waiting_logged:
				_waiting_logged = true
				print("[HotReload] Change detected — holding reload until the bot session finishes")
			return
		_waiting_logged = false
		_pending = false
		print("[HotReload] Reloading scene...")
		get_tree().call_deferred("reload_current_scene")
