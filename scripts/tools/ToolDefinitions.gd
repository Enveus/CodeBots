class_name ToolDefinitions
extends RefCounted

static func get_all() -> Array:
	var all: Array = []
	all.append_array(FileToolDefs.get_all())
	all.append_array(MemoryToolDefs.get_all())
	all.append_array(GitToolDefs.get_all())
	all.append_array(ProjectToolDefs.get_all())
	all.append_array(CoordinationToolDefs.get_all())
	# Feature upgrades
	all.append_array(CodeIndexToolDefs.get_all())
	all.append_array(VerificationToolDefs.get_all())
	all.append_array(StructuredMemoryToolDefs.get_all())
	all.append_array(DelegationToolDefs.get_all())
	all.append_array(GoalToolDefs.get_all())
	return all
