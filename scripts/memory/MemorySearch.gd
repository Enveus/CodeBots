class_name MemorySearch
extends RefCounted

## Provides compact memory summaries for inclusion in bot system prompts.
## Pulls from ProjectMemoryStore and formats compactly to minimize token usage.

var _store := ProjectMemoryStore.new()

func get_context_for_prompt(folder_path: String, mode: String) -> String:
	var entries: Array = _store._load_entries(folder_path)
	if entries.is_empty():
		return ""

	var lines: PackedStringArray = []

	# Decisions are always relevant
	var decisions := _collect_type(entries, "decision", 5)
	if not decisions.is_empty():
		lines.append("Project decisions:")
		lines.append_array(decisions)

	# Risks in apply/autonomous modes
	if mode in ["apply", "autonomous", "propose"]:
		var risks := _collect_type(entries, "risk", 5)
		if not risks.is_empty():
			lines.append("Known risks:")
			lines.append_array(risks)

	# Architecture facts always relevant in plan/inspect
	if mode in ["plan", "inspect"]:
		var arch := _collect_type(entries, "architecture", 4)
		if not arch.is_empty():
			lines.append("Architecture notes:")
			lines.append_array(arch)

	# Open questions
	var questions := _collect_type(entries, "open_question", 3)
	if not questions.is_empty():
		lines.append("Open questions:")
		lines.append_array(questions)

	return "\n".join(lines)

func _collect_type(entries: Array, entry_type: String, limit: int) -> PackedStringArray:
	var results: PackedStringArray = []
	var seen := 0
	# Iterate in reverse (most recent first)
	for i: int in range(entries.size() - 1, -1, -1):
		if seen >= limit:
			break
		var e: Variant = entries[i]
		if not e is Dictionary:
			continue
		var entry: Dictionary = e as Dictionary
		if entry.get("type", "") as String == entry_type:
			var topic: String = entry.get("topic", "") as String
			var content: String = entry.get("content", "") as String
			results.append("  • " + topic + ": " + content.left(80))
			seen += 1
	return results

func compact_summary(folder_path: String) -> String:
	var entries: Array = _store._load_entries(folder_path)
	var by_type: Dictionary = {}
	for e: Variant in entries:
		if not e is Dictionary:
			continue
		var entry: Dictionary = e as Dictionary
		var etype: String = entry.get("type", "fact") as String
		if not by_type.has(etype):
			by_type[etype] = 0
		by_type[etype] = (by_type[etype] as int) + 1
	if by_type.is_empty():
		return "(no project memory)"
	var parts: Array = []
	for etype: String in by_type:
		parts.append(str(by_type[etype] as int) + " " + etype + "(s)")
	return "Project memory: " + ", ".join(parts)
