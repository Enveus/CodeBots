class_name GoalOps
extends RefCounted

## Tool handlers for a bot's owned goal: the objective the user hands it, the
## steps the bot plans for itself, and the progress it makes across sessions.
## Backed by GoalLog (.codebots/bots/<name>/goal.json).
##
## complete_goal_step results carry a `goal_event` field ("step_done" or
## "goal_complete") so the session kernel can turn real progress into drive
## rewards through the bot's SelfModel.

func handle_read_goal(folder_path: String, bot_id: String) -> Dictionary:
	var g := GoalLog.load(folder_path, bot_id)
	var label: String = g.objective if not g.objective.is_empty() else "(none)"
	return {
		"result": g.format_block(),
		"chat_icon": "🎯",
		"chat_msg": "read_goal: " + label,
	}

func handle_set_goal_plan(args: Dictionary, folder_path: String, bot_id: String) -> Dictionary:
	var objective: String = args.get("goal", "") as String
	if objective.strip_edges().is_empty():
		return {"result": "Error: 'goal' is required.", "chat_icon": "🎯",
			"chat_msg": "set_goal_plan: (no goal given)"}
	var steps_v: Variant = args.get("steps", [])
	var step_texts: Array = steps_v if steps_v is Array else []
	var g := GoalLog.load(folder_path, bot_id)
	g.set_plan(objective, step_texts)
	return {
		"result": "OK — goal recorded with " + str(g.steps.size()) + " step(s):\n" + g.format_block(),
		"chat_icon": "🎯",
		"chat_msg": "set_goal_plan: " + objective.strip_edges() + " (" + str(g.steps.size()) + " steps)",
	}

func handle_complete_goal_step(args: Dictionary, folder_path: String, bot_id: String) -> Dictionary:
	var g := GoalLog.load(folder_path, bot_id)
	if g.objective.is_empty():
		return {"result": "Error: no goal is set. Use set_goal_plan first.",
			"chat_icon": "🎯", "chat_msg": "complete_goal_step: (no goal)"}
	if g.steps.is_empty():
		return {"result": "Error: this goal has no steps. Use set_goal_plan to break it down.",
			"chat_icon": "🎯", "chat_msg": "complete_goal_step: (no steps)"}
	var idx_v: Variant = args.get("step", -1)
	var idx: int = int(idx_v) if (idx_v is int or idx_v is float) else -1
	if idx < 0 or idx >= g.steps.size():
		return {
			"result": "Error: step index out of range (valid: 0.." + str(g.steps.size() - 1) + ").",
			"chat_icon": "🎯", "chat_msg": "complete_goal_step: bad index",
		}
	var note: String = args.get("note", "") as String
	var goal_done := g.complete_step(idx, note)
	if goal_done:
		return {
			"result": "GOAL COMPLETE — every step is finished.\n" + g.format_block(),
			"chat_icon": "🏆",
			"chat_msg": "complete_goal_step: GOAL COMPLETE",
			"goal_event": "goal_complete",
		}
	return {
		"result": "OK — step " + str(idx) + " marked done.\n" + g.format_block(),
		"chat_icon": "🎯",
		"chat_msg": "complete_goal_step: step " + str(idx) + " done",
		"goal_event": "step_done",
	}
