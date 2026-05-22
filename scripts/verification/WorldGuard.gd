class_name WorldGuard
extends RefCounted

## Self-preservation for a bot that edits the code it runs on.
##
## A bot lives inside this project — a .gd write that fails to compile would
## break the scene on the next hot-reload and the bot could no longer run.
## WorldGuard parse-checks every code write so a bad one can be reverted before
## it lands, and validates the whole project at session end so the integrity
## drive can feel whether the bot's world still holds together.

var _verifier := VerificationRunner.new()

## Parse-check a .gd file on disk. Returns { ok: bool, error: String }.
## A missing/unreadable file is treated as ok (nothing to break).
func verify_gd_file(full_path: String) -> Dictionary:
	if not FileAccess.file_exists(full_path):
		return {"ok": true, "error": ""}
	var f := FileAccess.open(full_path, FileAccess.READ)
	if f == null:
		return {"ok": true, "error": ""}
	var content := f.get_as_text()
	f.close()
	return verify_gd_source(content)

## Compile-check GDScript source in isolation. Returns { ok, error }.
func verify_gd_source(content: String) -> Dictionary:
	# Drop the class_name line — re-compiling source that declares an
	# already-registered global class would collide with the live one.
	var lines: PackedStringArray = []
	for line: String in content.split("\n"):
		if line.strip_edges().begins_with("class_name "):
			lines.append("")
		else:
			lines.append(line)
	var gd := GDScript.new()
	gd.source_code = "\n".join(lines)
	var err := gd.reload()
	if err == OK:
		return {"ok": true, "error": ""}
	return {"ok": false, "error": "GDScript did not compile (error code " + str(err) + ")"}

## Run the project's code-validation checks. Returns { passed: bool, summary: String }.
func validate(folder_path: String) -> Dictionary:
	var r := _verifier.handle_run_validation(folder_path, "agent")
	return {
		"passed": r.get("validation_passed", true) as bool,
		"summary": r.get("result", "") as String,
	}
