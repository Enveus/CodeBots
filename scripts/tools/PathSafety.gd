class_name PathSafety
extends RefCounted

const PROTECTED_FILES: Array = ["project.godot"]

static func safe_path(folder: String, rel: String) -> String:
	if folder.is_empty() or rel.is_empty():
		return ""
	# Reject absolute paths and Windows drive letters
	if rel.begins_with("/") or rel.begins_with("\\"):
		return ""
	if rel.length() >= 2 and rel[1] == ":":
		return ""
	var full := folder.path_join(rel).simplify_path()
	var base := folder.simplify_path()
	if not full.begins_with(base):
		return ""
	return full

static func is_protected(rel: String) -> bool:
	return rel.get_file() in PROTECTED_FILES or rel.begins_with(".git/") or rel == ".git"

static func is_git_dir(rel: String) -> bool:
	return rel.begins_with(".git")
