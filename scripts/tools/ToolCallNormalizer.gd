class_name ToolCallNormalizer
extends RefCounted

## Universal, model-agnostic tool-call parser.
##
## Different LLMs emit tool calls in incompatible ways. Reliable models
## (Claude, GPT) return one clean `tool_calls` entry per call. Unreliable
## ones (Kimi / moonshot and others) collapse several calls into a single
## entry whose `arguments` string is multiple JSON objects concatenated:
##     {"a":1}{"b":2}{}
## and only the first call's name survives transport. Some models cannot
## do native tool calls at all and embed them in message content as a
## <tool_call> block instead.
##
## normalize() takes a raw assistant message and returns a clean list of
## {id, name, args} calls plus a `degraded` flag. When `degraded` is true
## the caller should nudge the model toward one-call-at-a-time behaviour.

## Returns: { "calls": Array[Dictionary], "degraded": bool, "notes": String }
## Each call: { "id": String, "name": String, "args": Dictionary }
static func normalize(msg: Dictionary, allow_batch: bool = true) -> Dictionary:
	var out_calls: Array = []
	var degraded := false
	var notes: PackedStringArray = []

	var raw_tc: Variant = msg.get("tool_calls", [])
	if raw_tc is Array and not (raw_tc as Array).is_empty():
		# Collect the raw calls — name, id, and raw argument string.
		var raw: Array = []
		for tc_v: Variant in (raw_tc as Array):
			if not (tc_v is Dictionary):
				continue
			var tc: Dictionary = tc_v
			var fn_v: Variant = tc.get("function", {})
			var fn: Dictionary = fn_v if fn_v is Dictionary else {}
			var call_name: String = fn.get("name", "") as String
			if call_name.is_empty():
				continue
			raw.append({
				"id": tc.get("id", "") as String,
				"name": call_name,
				"args_str": fn.get("arguments", "") as String,
			})

		# Recovery for the common streamed-batch defect (Kimi via OpenRouter):
		# every call's NAME arrives in its own slot, but every call's ARGUMENTS
		# concatenate into the first slot, leaving the rest empty. We have all
		# the names and all the argument objects in order — just realign them.
		var distributed := false
		if raw.size() >= 2:
			var objs0 := _split_json_objects((raw[0] as Dictionary).get("args_str", "") as String)
			var rest_empty := true
			for i in range(1, raw.size()):
				var a: String = ((raw[i] as Dictionary).get("args_str", "") as String).strip_edges()
				if not (a.is_empty() or a == "{}"):
					rest_empty = false
					break
			if rest_empty and objs0.size() >= raw.size():
				for i in range(raw.size()):
					var rc: Dictionary = raw[i]
					out_calls.append({
						"id": _fallback_id(rc.get("id", "") as String, i),
						"name": rc.get("name", "") as String,
						"args": objs0[i],
					})
				distributed = true
				if objs0.size() > raw.size():
					degraded = true
					notes.append("recovered " + str(raw.size()) + " of " +
						str(objs0.size()) + " batched calls (some names lost)")
				else:
					notes.append("realigned " + str(objs0.size()) +
						" concatenated arguments across " + str(raw.size()) + " calls")

		# Per-call handling when the batch wasn't the distributable pattern.
		if not distributed:
			for j in range(raw.size()):
				var rcd: Dictionary = raw[j]
				var cname: String = rcd.get("name", "") as String
				var cid: String = _fallback_id(rcd.get("id", "") as String, out_calls.size())
				var objs := _split_json_objects(rcd.get("args_str", "") as String)
				if objs.size() <= 1:
					out_calls.append({"id": cid, "name": cname,
						"args": objs[0] if objs.size() == 1 else {}})
				else:
					# One name, many argument objects — names unrecoverable.
					degraded = true
					notes.append("collapsed " + str(objs.size()) + " calls into '" +
						cname + "' — recovered first only")
					out_calls.append({"id": cid, "name": cname, "args": objs[0]})

	# Fallback: no usable native calls — look for tool calls embedded in text.
	if out_calls.is_empty():
		var content: String = msg.get("content", "") as String
		var text_calls := _parse_text_tool_calls(content)
		if not text_calls.is_empty():
			out_calls = text_calls
			notes.append("parsed " + str(text_calls.size()) + " tool call(s) from message text")

	if not allow_batch and out_calls.size() > 1:
		degraded = true
		notes.append("batch disabled for this model — kept first of " + str(out_calls.size()))
		out_calls = [out_calls[0]]

	return {
		"calls": out_calls,
		"degraded": degraded,
		"notes": ", ".join(notes),
	}

## Guarantee a non-empty, unique id so tool-result messages can reference it.
static func _fallback_id(id: String, ordinal: int) -> String:
	return id if not id.is_empty() else "call_" + str(ordinal)

## Split a string that may contain several concatenated top-level JSON
## objects into a list of parsed Dictionaries. A clean single object
## returns a 1-element array; empty or unparseable input returns [{}].
static func _split_json_objects(s: String) -> Array:
	var trimmed := s.strip_edges()
	if trimmed.is_empty():
		return [{}]
	# Fast path: the whole string is one valid object.
	var whole: Variant = JSON.parse_string(trimmed)
	if whole is Dictionary:
		return [whole]
	# Scan for balanced top-level {...} spans, ignoring braces inside strings.
	var result: Array = []
	var depth := 0
	var start := -1
	var in_str := false
	var escaped := false
	for i in range(trimmed.length()):
		var ch := trimmed[i]
		if in_str:
			if escaped:
				escaped = false
			elif ch == "\\":
				escaped = true
			elif ch == "\"":
				in_str = false
			continue
		if ch == "\"":
			in_str = true
		elif ch == "{":
			if depth == 0:
				start = i
			depth += 1
		elif ch == "}":
			depth -= 1
			if depth == 0 and start >= 0:
				var span := trimmed.substr(start, i - start + 1)
				var obj: Variant = JSON.parse_string(span)
				if obj is Dictionary:
					result.append(obj)
				start = -1
	if result.is_empty():
		return [{}]
	return result

## Parse tool calls embedded in plain message text. Supports the common
## <tool_call>{"name": "...", "arguments": {...}}</tool_call> form that
## models without native tool support fall back to.
static func _parse_text_tool_calls(content: String) -> Array:
	var calls: Array = []
	if content.is_empty():
		return calls
	var search_from := 0
	while true:
		var open_idx := content.find("<tool_call>", search_from)
		if open_idx < 0:
			break
		var close_idx := content.find("</tool_call>", open_idx)
		if close_idx < 0:
			break
		var inner := content.substr(open_idx + 11, close_idx - open_idx - 11).strip_edges()
		for obj_v: Variant in _split_json_objects(inner):
			if obj_v is Dictionary:
				var call := _normalize_text_call(obj_v as Dictionary, calls.size())
				if not call.is_empty():
					calls.append(call)
		search_from = close_idx + 12
	return calls

static func _normalize_text_call(d: Dictionary, ordinal: int) -> Dictionary:
	var name_v: Variant = d.get("name", "")
	if not (name_v is String) or (name_v as String).is_empty():
		name_v = d.get("tool", "")
	var call_name: String = name_v as String if name_v is String else ""
	if call_name.is_empty():
		return {}
	var args_v: Variant = d.get("arguments", d.get("args", {}))
	var args: Dictionary = args_v if args_v is Dictionary else {}
	return {"id": "text_" + str(ordinal) + "_" + call_name, "name": call_name, "args": args}
