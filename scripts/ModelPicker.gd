class_name ModelPicker
extends OptionButton

# Curated featured models shown immediately (no API key required).
# When an API key is present the full OpenRouter catalogue is loaded
# and appended below a separator; featured models stay at the top.
const FEATURED: Array[Dictionary] = [
	{"id": "anthropic/claude-opus-4",           "name": "Claude Opus 4"},
	{"id": "anthropic/claude-sonnet-4-5",        "name": "Claude Sonnet 4.5"},
	{"id": "anthropic/claude-haiku-4-5",         "name": "Claude Haiku 4.5"},
	{"id": "anthropic/claude-3.5-sonnet",        "name": "Claude 3.5 Sonnet"},
	{"id": "anthropic/claude-3.5-haiku",         "name": "Claude 3.5 Haiku"},
	{"id": "openai/gpt-4o",                      "name": "GPT-4o"},
	{"id": "openai/gpt-4o-mini",                 "name": "GPT-4o Mini"},
	{"id": "openai/o1",                          "name": "o1"},
	{"id": "openai/o1-mini",                     "name": "o1-mini"},
	{"id": "google/gemini-pro-1.5",              "name": "Gemini Pro 1.5"},
	{"id": "google/gemini-flash-1.5",            "name": "Gemini Flash 1.5"},
	{"id": "meta-llama/llama-3.1-70b-instruct",  "name": "Llama 3.1 70B"},
	{"id": "meta-llama/llama-3.1-8b-instruct",   "name": "Llama 3.1 8B"},
	{"id": "deepseek/deepseek-chat",             "name": "DeepSeek Chat"},
	{"id": "deepseek/deepseek-r1",               "name": "DeepSeek R1"},
	{"id": "mistralai/mistral-large",            "name": "Mistral Large"},
	{"id": "x-ai/grok-2-1212",                  "name": "Grok 2"},
	{"id": "cohere/command-r-plus",              "name": "Command R+"},
]

var _fetched: Array = []          # raw dicts from API
var _last_valid_idx: int = 0

func _ready() -> void:
	item_selected.connect(_on_item_selected)
	_populate_featured()
	_fetch_from_api()

# ── Population ────────────────────────────────────────────────────────────────

func _populate_featured() -> void:
	clear()
	for m: Dictionary in FEATURED:
		add_item("★  " + m["name"])
		set_item_metadata(item_count - 1, m["id"])
	if item_count > 0:
		selected = 0
		_last_valid_idx = 0

func _fetch_from_api() -> void:
	var key: String = GameData.settings.get("openrouter_api_key", "")
	if key.is_empty():
		return
	var http := HTTPRequest.new()
	add_child(http)
	http.request_completed.connect(_on_fetched.bind(http))
	var err := http.request(
		"https://openrouter.ai/api/v1/models",
		PackedStringArray(["Authorization: Bearer " + key,
							"HTTP-Referer: https://codebots.local",
							"X-Title: CodeBots Station"])
	)
	if err != OK:
		http.queue_free()

func _on_fetched(result: int, code: int, _hdrs: PackedStringArray,
		body: PackedByteArray, http: HTTPRequest) -> void:
	http.queue_free()
	if result != HTTPRequest.RESULT_SUCCESS or code != 200:
		return
	var json: Variant = JSON.parse_string(body.get_string_from_utf8())
	if not (json is Dictionary):
		return
	_fetched.clear()
	for item in json.get("data", []):
		if not (item is Dictionary):
			continue
		var mid: String = item.get("id", "") as String
		if mid.is_empty():
			continue
		_fetched.append({"id": mid, "name": item.get("name", mid) as String})
		# Populate runtime model capability cache
		var ctx_raw: Variant = item.get("context_length", null)
		var ctx_len: int = int(ctx_raw) if ctx_raw is float or ctx_raw is int else 0
		var top: Variant = item.get("top_provider", {})
		var max_comp: int = 0
		if top is Dictionary:
			var comp_raw: Variant = (top as Dictionary).get("max_completion_tokens", null)
			max_comp = int(comp_raw) if comp_raw is float or comp_raw is int else 0
		if ctx_len > 0 or max_comp > 0:
			GameData.set_model_limits(mid, ctx_len, max_comp)
	_rebuild_full()

func _rebuild_full() -> void:
	var cur_id := get_selected_model_id()

	# Build a set of featured IDs for quick lookup
	var feat_set: Dictionary = {}
	for m: Dictionary in FEATURED:
		feat_set[m["id"]] = true

	# Resolve display names: prefer the name OpenRouter gives us
	var feat_names: Dictionary = {}
	for fm in _fetched:
		if fm["id"] in feat_set:
			feat_names[fm["id"]] = fm["name"]

	clear()

	# Featured first (preserve defined order)
	for m: Dictionary in FEATURED:
		var disp: String = feat_names.get(m["id"], m["name"])
		add_item("★  " + disp)
		set_item_metadata(item_count - 1, m["id"])

	# Separator
	add_item("──────────────────────────")
	set_item_disabled(item_count - 1, true)
	set_item_metadata(item_count - 1, "__sep__")

	# All other models alphabetically
	var others: Array = []
	for fm in _fetched:
		if not (fm["id"] in feat_set):
			others.append(fm)
	others.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return (a["id"] as String) < (b["id"] as String))
	for m in others:
		add_item(m["name"])
		set_item_metadata(item_count - 1, m["id"])

	# Restore selection
	if not cur_id.is_empty():
		select_model_by_id(cur_id)
	else:
		selected = 0
		_last_valid_idx = 0

# ── Public API ────────────────────────────────────────────────────────────────

func get_selected_model_id() -> String:
	var idx := selected
	if idx < 0 or idx >= item_count:
		return ""
	var meta = get_item_metadata(idx)
	if meta == null:
		return ""
	var s := str(meta)
	return "" if s == "__sep__" else s

func select_model_by_id(model_id: String) -> void:
	for i in range(item_count):
		var meta = get_item_metadata(i)
		if meta != null and str(meta) == model_id:
			selected = i
			_last_valid_idx = i
			return

# ── Internal ──────────────────────────────────────────────────────────────────

func _on_item_selected(idx: int) -> void:
	var meta = get_item_metadata(idx)
	if meta == null or str(meta) == "__sep__":
		# Separator clicked — revert
		selected = _last_valid_idx
	else:
		_last_valid_idx = idx
