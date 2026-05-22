class_name GoalToolDefs
extends RefCounted

## Tool schemas for a bot's owned goal — set by the user, planned and worked
## down by the bot itself across sessions.

static func get_all() -> Array:
	return [
		{
			"type": "function", "function": {
				"name": "read_goal",
				"description": "Read your current goal: the objective, the steps you planned, which are done, and your notes. Check this whenever you continue work.",
				"parameters": {"type": "object", "properties": {}, "required": []}
			}
		},
		{
			"type": "function", "function": {
				"name": "set_goal_plan",
				"description": "Record a goal the user has given you and break it into ordered, concrete steps you will work down across sessions. Call this when you are handed a substantial multi-step objective, or to re-plan an existing goal.",
				"parameters": {"type": "object",
					"properties": {
						"goal": {"type": "string", "description": "The objective in one clear sentence."},
						"steps": {"type": "array", "items": {"type": "string"},
							"description": "Ordered, concrete steps that achieve the goal when done in sequence."}
					},
					"required": ["goal", "steps"]}
			}
		},
		{
			"type": "function", "function": {
				"name": "complete_goal_step",
				"description": "Mark one step of your goal as finished — only after you have genuinely done it. Finishing the last step completes the whole goal.",
				"parameters": {"type": "object",
					"properties": {
						"step": {"type": "integer", "description": "The 0-based index of the finished step (from read_goal)."},
						"note": {"type": "string", "description": "A short note on what you did or found."}
					},
					"required": ["step", "note"]}
			}
		},
	]
