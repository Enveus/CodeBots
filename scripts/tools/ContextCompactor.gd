class_name ContextCompactor
extends RefCounted
## Context-budget management for the agent kernel.
##
## The kernel's conversation is APPEND-ONLY — past messages are never rewritten,
## so a provider's prefix cache stays warm for the whole session. This class
## therefore does two append-safe things only:
##   • truncate_result() — bound a tool result the moment it is produced, so it
##                         never needs shrinking later.
##   • trim_to_budget()  — when the conversation genuinely overflows, DROP the
##                         oldest whole rounds. That resets the cache once,
##                         which is far cheaper than rewriting history every
##                         turn (the old compact() reset the cache every turn).

const MAX_RESULT_CHARS := 8000

static func estimate_tokens(messages: Array) -> int:
	var total_chars := 0
	for m: Dictionary in messages:
		var c_raw: Variant = m.get("content", "")
		if c_raw is String:
			total_chars += (c_raw as String).length()
		elif c_raw is Array:
			for part_v: Variant in (c_raw as Array):
				if part_v is Dictionary:
					total_chars += ((part_v as Dictionary).get("text", "") as String).length()
		var tc_raw: Variant = m.get("tool_calls", [])
		if tc_raw is Array:
			for tc_v: Variant in (tc_raw as Array):
				if tc_v is Dictionary:
					var fn: Dictionary = (tc_v as Dictionary).get("function", {})
					total_chars += (fn.get("arguments", "") as String).length() + 40
	return total_chars / 4

## Bound a tool result at the moment it is produced. A result kept under the cap
## never changes again, so it stays inside the cached prefix for the whole run.
static func truncate_result(text: String, max_chars: int = MAX_RESULT_CHARS) -> String:
	if text.length() <= max_chars:
		return text
	var omitted := text.length() - max_chars
	return text.substr(0, max_chars) + "\n\n[... result truncated — " + str(omitted) \
		+ " more chars omitted. Re-read a specific line range if you need the rest ...]"

## Drop the oldest rounds when the conversation overflows its budget. messages[0]
## (the task) is always kept. Tool messages stranded at the front by a dropped
## assistant turn are removed so no tool result is ever orphaned. Returns a new,
## valid message array.
static func trim_to_budget(messages: Array, budget_tokens: int) -> Array:
	if messages.size() <= 3 or estimate_tokens(messages) <= budget_tokens:
		return messages
	var head: Dictionary = messages[0]
	var rest: Array = messages.slice(1)
	# Drop from the front until under budget, but always keep the last 4 messages.
	while rest.size() > 4 and estimate_tokens([head] + rest) > budget_tokens:
		rest.remove_at(0)
	# A round can only begin at a user/assistant message — strip any tool
	# messages now stranded at the front (their assistant turn was dropped).
	while not rest.is_empty() and (rest[0] as Dictionary).get("role", "") == "tool":
		rest.remove_at(0)
	return [head] + rest
