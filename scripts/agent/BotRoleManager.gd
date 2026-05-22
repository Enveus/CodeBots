class_name BotRoleManager
extends RefCounted

## Assigns and tracks bot roles for structured multi-agent collaboration.

const VALID_ROLES: Array = [
	"architect", "implementer", "tester", "reviewer", "documenter", "generalist"
]

const ROLE_DESCRIPTIONS: Dictionary = {
	"architect": "Plans architecture and high-level design decisions.",
	"implementer": "Writes approved patches and implements plans.",
	"tester": "Runs validation and replay tests.",
	"reviewer": "Reviews diffs, proposals, and risks.",
	"documenter": "Updates memory, summaries, and documentation.",
	"generalist": "Handles any task — default role.",
}

# Roles are stored per-project in .codebots/bot_roles.json
const ROLES_FILE := ".codebots/bot_roles.json"

func _roles_path(folder_path: String) -> String:
	return folder_path.path_join(ROLES_FILE)

func _load_roles(folder_path: String) -> Dictionary:
	var path := _roles_path(folder_path)
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if not f:
		return {}
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		return parsed as Dictionary
	return {}

func _save_roles(roles: Dictionary, folder_path: String) -> void:
	var dir := folder_path.path_join(".codebots")
	if not DirAccess.dir_exists_absolute(dir):
		DirAccess.make_dir_recursive_absolute(dir)
	var f := FileAccess.open(_roles_path(folder_path), FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(roles, "\t"))
		f.close()

func get_role(bot_id: String, folder_path: String) -> String:
	var roles := _load_roles(folder_path)
	return roles.get(bot_id, "generalist") as String

func set_role(bot_id: String, role: String, folder_path: String) -> bool:
	if not role in VALID_ROLES:
		return false
	var roles := _load_roles(folder_path)
	roles[bot_id] = role
	_save_roles(roles, folder_path)
	return true

func get_bots_with_role(role: String, folder_path: String) -> Array:
	var roles := _load_roles(folder_path)
	var results: Array = []
	for bot: String in roles:
		if roles[bot] as String == role:
			results.append(bot)
	return results

func get_best_bot_for_role(role: String, folder_path: String) -> String:
	var bots := get_bots_with_role(role, folder_path)
	if bots.is_empty():
		return ""
	# Return first online bot with this role
	for bot_id: String in bots:
		if GameManager.bots.has(bot_id):
			var state: int = (GameManager.bots[bot_id] as Dictionary).get("state", 0) as int
			if state == GameManager.BotState.IDLE or state == GameManager.BotState.WORKING:
				return bot_id
	return bots[0] as String

# ── Tool handlers ─────────────────────────────────────────────────────────────

func handle_assign_bot_role(args: Dictionary, folder_path: String, caller: String) -> Dictionary:
	var bot_id: String = args.get("bot_id", "") as String
	var role: String = args.get("role", "") as String
	if bot_id.is_empty() or role.is_empty():
		return {"result": "Error: bot_id and role are required.", "chat_icon": "🎭", "chat_msg": "assign_bot_role: (invalid)"}
	if not set_role(bot_id, role, folder_path):
		return {"result": "Invalid role '" + role + "'. Valid roles: " + ", ".join(VALID_ROLES),
			"chat_icon": "🎭", "chat_msg": "assign_bot_role: invalid role"}
	var desc: String = ROLE_DESCRIPTIONS.get(role, "") as String
	GameManager.push_log(caller + ": assigned " + bot_id + " role=" + role)
	return {
		"result": bot_id + " assigned role: " + role + "\n" + desc,
		"chat_icon": "🎭", "chat_msg": "assign_bot_role: " + bot_id + "=" + role,
	}

func handle_get_bot_role(args: Dictionary, folder_path: String) -> Dictionary:
	var bot_id: String = args.get("bot_id", "") as String
	if bot_id.is_empty():
		# List all roles
		var roles := _load_roles(folder_path)
		if roles.is_empty():
			return {"result": "(no roles assigned — all bots are generalists)", "chat_icon": "🎭", "chat_msg": "get_bot_role: (none)"}
		var lines: PackedStringArray = []
		for bid: String in roles:
			lines.append(bid + " → " + (roles[bid] as String))
		return {"result": "\n".join(lines), "chat_icon": "🎭", "chat_msg": "get_bot_role: list"}
	var role := get_role(bot_id, folder_path)
	var desc: String = ROLE_DESCRIPTIONS.get(role, "") as String
	return {
		"result": bot_id + ": " + role + "\n" + desc,
		"chat_icon": "🎭", "chat_msg": "get_bot_role: " + role,
	}
