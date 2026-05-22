class_name KeywordIndex
extends RefCounted

## Lightweight inverted keyword index for fast full-text search over entry arrays.
## Each entry must have "id" (String) and "content" (String).
## Optionally uses "type" and "tags" (Array of String) for broader matching.

static func build(entries: Array) -> Dictionary:
	var idx: Dictionary = {}
	for e: Variant in entries:
		if not e is Dictionary:
			continue
		var entry: Dictionary = e as Dictionary
		var eid: String = entry.get("id", "") as String
		if eid.is_empty():
			continue
		var words: Array = _tokenize(entry.get("content", "") as String)
		words.append_array(_tokenize(entry.get("type", "") as String))
		for tag: Variant in entry.get("tags", []):
			if tag is String:
				words.append_array(_tokenize(tag as String))
		for w: Variant in words:
			var wstr: String = w as String
			if not idx.has(wstr):
				idx[wstr] = []
			var bucket: Array = idx[wstr] as Array
			if not eid in bucket:
				bucket.append(eid)
	return idx

static func query(idx: Dictionary, q: String) -> Array:
	var qwords: Array = _tokenize(q)
	if qwords.is_empty():
		return []
	var scores: Dictionary = {}
	for qw: Variant in qwords:
		var qwstr: String = qw as String
		for word: Variant in idx.keys():
			var wstr: String = word as String
			if wstr.contains(qwstr):
				for eid: Variant in (idx[word] as Array):
					var s: int = scores.get(eid, 0) as int
					scores[eid] = s + 1
	var ranked: Array = scores.keys()
	ranked.sort_custom(func(a: Variant, b: Variant) -> bool:
		return (scores.get(a, 0) as int) > (scores.get(b, 0) as int))
	return ranked

static func _tokenize(text: String) -> Array:
	var result: Array = []
	for word: String in text.to_lower().split(" "):
		var w := word.strip_edges()
		if w.length() >= 3:
			result.append(w)
	return result
