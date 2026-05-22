class_name MemoryStream
extends RefCounted

## The bot's experiential memory — a Generative-Agents style memory stream.
##
## Every meaningful experience is appended as a natural-language record with
## an importance score. Retrieval ranks records by a blend of relevance (to
## the current situation), recency, and importance, so the bot recalls what
## matters now rather than just what happened last.
##
## Backed by .codebots/bots/<name>/memory_stream.jsonl (one record per line).

const MAX_RECORDS := 600              # hard cap; least valuable pruned past this
const RECENCY_HALF_LIFE_HRS := 48.0   # recency score halves every 2 days

## Each record: { ts: float, kind: String, text: String, importance: int, tags: Array }
## kind ∈ observation | action | reflection | feedback | milestone
var records: Array = []
var _path: String = ""

static func load(folder_path: String, bot_name: String) -> MemoryStream:
	var m := MemoryStream.new()
	m._path = folder_path.path_join(".codebots").path_join("bots") \
		.path_join(bot_name).path_join("memory_stream.jsonl")
	if FileAccess.file_exists(m._path):
		var f := FileAccess.open(m._path, FileAccess.READ)
		if f != null:
			while not f.eof_reached():
				var line := f.get_line().strip_edges()
				if line.is_empty():
					continue
				var rec: Variant = JSON.parse_string(line)
				if rec is Dictionary:
					m.records.append(rec)
			f.close()
	return m

# ── Recording ─────────────────────────────────────────────────────────────────

## Record a new experience. importance 1..10 weighs how much this should
## count in future recall.
func record(kind: String, text: String, importance: int = 4, tags: Array = []) -> void:
	if text.strip_edges().is_empty():
		return
	var rec: Dictionary = {
		"ts": Time.get_unix_time_from_system(),
		"kind": kind,
		"text": text.strip_edges(),
		"importance": clampi(importance, 1, 10),
		"tags": tags,
	}
	records.append(rec)
	_append_line(rec)
	if records.size() > MAX_RECORDS:
		_prune()

func _append_line(rec: Dictionary) -> void:
	_ensure_dir()
	var f: FileAccess
	if FileAccess.file_exists(_path):
		f = FileAccess.open(_path, FileAccess.READ_WRITE)
		if f != null:
			f.seek_end(0)
	else:
		f = FileAccess.open(_path, FileAccess.WRITE)
	if f != null:
		f.store_line(JSON.stringify(rec))
		f.close()

func _ensure_dir() -> void:
	var dir := _path.get_base_dir()
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)

# ── Pruning ───────────────────────────────────────────────────────────────────

## Drop the least valuable records when over capacity. Value = importance
## with a mild recency tiebreak; reflections and milestones are kept longer.
func _prune() -> void:
	var now := Time.get_unix_time_from_system()
	records.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return _keep_value(a, now) > _keep_value(b, now))
	records = records.slice(0, MAX_RECORDS)
	# Restore chronological order for a stable on-disk layout.
	records.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("ts", 0.0)) < float(b.get("ts", 0.0)))
	_rewrite()

func _keep_value(rec: Dictionary, now: float) -> float:
	var imp: float = float(rec.get("importance", 4))
	var kind: String = rec.get("kind", "observation") as String
	if kind == "reflection" or kind == "milestone":
		imp += 4.0
	var age_hrs: float = (now - float(rec.get("ts", now))) / 3600.0
	return imp - age_hrs * 0.01

func _rewrite() -> void:
	_ensure_dir()
	var f := FileAccess.open(_path, FileAccess.WRITE)
	if f != null:
		for rec_v: Variant in records:
			if rec_v is Dictionary:
				f.store_line(JSON.stringify(rec_v))
		f.close()

# ── Retrieval ─────────────────────────────────────────────────────────────────

## Retrieve the records most worth recalling for the given situation.
## Score = 0.45·relevance + 0.30·recency + 0.25·importance, each 0..1.
## An empty query ranks purely by recency + importance.
func retrieve(query: String, limit: int = 6) -> Array:
	if records.is_empty():
		return []
	var now := Time.get_unix_time_from_system()
	var q_tokens := _tokenize(query)
	var scored: Array = []
	for rec_v: Variant in records:
		if not (rec_v is Dictionary):
			continue
		var rec: Dictionary = rec_v
		var relevance := _relevance(rec, q_tokens)
		var recency := _recency(rec, now)
		var importance: float = clampf(float(rec.get("importance", 4)) / 10.0, 0.0, 1.0)
		var score: float = 0.45 * relevance + 0.30 * recency + 0.25 * importance
		scored.append({"rec": rec, "score": score})
	scored.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("score", 0.0)) > float(b.get("score", 0.0)))
	var out: Array = []
	for i in range(mini(limit, scored.size())):
		out.append((scored[i] as Dictionary)["rec"])
	return out

func _recency(rec: Dictionary, now: float) -> float:
	var age_hrs: float = maxf(0.0, (now - float(rec.get("ts", now))) / 3600.0)
	return pow(0.5, age_hrs / RECENCY_HALF_LIFE_HRS)

func _relevance(rec: Dictionary, q_tokens: Array) -> float:
	if q_tokens.is_empty():
		return 0.0
	var hay: String = (rec.get("text", "") as String).to_lower()
	var tags_v: Variant = rec.get("tags", [])
	if tags_v is Array:
		for t_v: Variant in (tags_v as Array):
			if t_v is String:
				hay += " " + (t_v as String).to_lower()
	var hits := 0
	for tok_v: Variant in q_tokens:
		if hay.contains(tok_v as String):
			hits += 1
	return clampf(float(hits) / float(q_tokens.size()), 0.0, 1.0)

func _tokenize(s: String) -> Array:
	var out: Array = []
	var cleaned := s.to_lower()
	for ch: String in [",", ".", "!", "?", ":", ";", "(", ")", "[", "]",
			"{", "}", "\"", "'", "/", "\\", "\n", "\t", "-"]:
		cleaned = cleaned.replace(ch, " ")
	for w: String in cleaned.split(" ", false):
		var word := w.strip_edges()
		if word.length() >= 3 and not (word in out):
			out.append(word)
	return out

# ── Prompt-facing helpers ─────────────────────────────────────────────────────

## Format retrieved records as a compact recall block for a system prompt.
func format_recall(query: String, limit: int = 6) -> String:
	var hits := retrieve(query, limit)
	if hits.is_empty():
		return ""
	var lines: PackedStringArray = []
	for rec_v: Variant in hits:
		if not (rec_v is Dictionary):
			continue
		var rec: Dictionary = rec_v
		lines.append("- [" + (rec.get("kind", "") as String) + "] " + (rec.get("text", "") as String))
	return "\n".join(lines)

## Most recent reflections, newest first — the bot's current self-understanding.
func recent_reflections(limit: int = 3) -> Array:
	var refs: Array = []
	for i in range(records.size() - 1, -1, -1):
		var rec_v: Variant = records[i]
		if not (rec_v is Dictionary):
			continue
		if ((rec_v as Dictionary).get("kind", "") as String) == "reflection":
			refs.append(rec_v)
			if refs.size() >= limit:
				break
	return refs
