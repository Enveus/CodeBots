class_name GitOps
extends RefCounted

func handle_git_status(folder_path: String) -> Dictionary:
	var output: Array = []
	var exit_code := OS.execute("git", ["-C", folder_path, "status", "--short"], output)
	if exit_code < 0:
		return {"result": "Error: git not found or not in PATH.", "chat_icon": "🔀", "chat_msg": "git_status: (git not found)"}
	var result: String = output[0] if not output.is_empty() else ""
	return {"result": result.strip_edges() if not result.strip_edges().is_empty() else "(working tree clean)",
		"chat_icon": "🔀", "chat_msg": "git_status: done"}

func handle_git_diff(args: Dictionary, folder_path: String) -> Dictionary:
	var rel: String = args.get("path", "")
	var git_args: Array = ["-C", folder_path, "diff"]
	if not rel.is_empty():
		var full := PathSafety.safe_path(folder_path, rel)
		if not full.is_empty():
			git_args.append_array(["--", full])
	var output: Array = []
	var exit_code := OS.execute("git", git_args, output)
	if exit_code < 0:
		return {"result": "Error: git not found.", "chat_icon": "🔀", "chat_msg": "git_diff: (git not found)"}
	var result: String = output[0] if not output.is_empty() else ""
	if result.length() > 8_000:
		result = result.left(8_000) + "\n... [truncated]"
	return {"result": result if not result.strip_edges().is_empty() else "(no uncommitted changes)",
		"chat_icon": "🔀", "chat_msg": "git_diff: " + (rel if not rel.is_empty() else "all files")}

func handle_git_log(args: Dictionary, folder_path: String) -> Dictionary:
	var count: int = clampi(args.get("count", 10), 1, 30)
	var rel: String = args.get("path", "")
	var git_args: Array = ["-C", folder_path, "log",
		"--oneline", "--format=%h %as %an: %s", "-n", str(count)]
	if not rel.is_empty():
		var full := PathSafety.safe_path(folder_path, rel)
		if not full.is_empty():
			git_args.append_array(["--", full])
	var output: Array = []
	var exit_code := OS.execute("git", git_args, output)
	if exit_code < 0:
		return {"result": "Error: git not found.", "chat_icon": "🔀", "chat_msg": "git_log: (git not found)"}
	var result: String = output[0] if not output.is_empty() else ""
	return {"result": result.strip_edges() if not result.strip_edges().is_empty() else "(no commits yet)",
		"chat_icon": "🔀", "chat_msg": "git_log: last " + str(count) + " commits"}

func handle_git_show(args: Dictionary, folder_path: String) -> Dictionary:
	var commit: String = args.get("commit", "")
	if commit.is_empty():
		return {"result": "Error: commit is required.", "chat_icon": "🔀", "chat_msg": "git_show: (no commit)"}
	var output: Array = []
	var exit_code := OS.execute("git", ["-C", folder_path, "show", "--stat", commit], output)
	if exit_code < 0:
		return {"result": "Error: git not found.", "chat_icon": "🔀", "chat_msg": "git_show: (git not found)"}
	var result: String = output[0] if not output.is_empty() else ""
	if result.length() > 8_000:
		result = result.left(8_000) + "\n... [truncated]"
	return {"result": result if not result.strip_edges().is_empty() else "(no output)",
		"chat_icon": "🔀", "chat_msg": "git_show: " + commit}
