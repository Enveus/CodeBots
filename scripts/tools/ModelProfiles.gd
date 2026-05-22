class_name ModelProfiles
extends RefCounted
# Per-model behavior tuning. Keyed by model ID prefix (lowercase).
# Used by BotSessionController to set iteration limits and fix quirks.

const PROFILES: Dictionary = {
	"anthropic/claude": {
		"max_tool_iterations": 12,
		"blank_content_fix": false,
		"requires_strong_policy": false,
		"max_completion_tokens": 32768,
	},
	"openai/gpt-4": {
		"max_tool_iterations": 10,
		"blank_content_fix": false,
		"requires_strong_policy": false,
		"max_completion_tokens": 16384,
	},
	"openai/o": {
		# o-series places reasoning in a separate field; content may be blank during tool rounds
		"max_tool_iterations": 6,
		"blank_content_fix": true,
		"requires_strong_policy": true,
		"max_completion_tokens": 32768,
	},
	"deepseek": {
		"max_tool_iterations": 8,
		"blank_content_fix": true,
		"requires_strong_policy": true,
		"max_completion_tokens": 16384,
	},
	"google/gemini": {
		"max_tool_iterations": 10,
		"blank_content_fix": false,
		"requires_strong_policy": false,
		"max_completion_tokens": 8192,
	},
	"mistralai": {
		"max_tool_iterations": 8,
		"blank_content_fix": false,
		"requires_strong_policy": false,
		"max_completion_tokens": 8192,
	},
	"meta-llama": {
		"max_tool_iterations": 8,
		"blank_content_fix": true,
		"requires_strong_policy": true,
		"max_completion_tokens": 8192,
	},
	"qwen": {
		"max_tool_iterations": 8,
		"blank_content_fix": true,
		"requires_strong_policy": true,
		"max_completion_tokens": 8192,
	},
	"moonshotai": {
		# Kimi K2/moonshot — uses separate reasoning field; ignores tool_choice:none
		"max_tool_iterations": 6,
		"blank_content_fix": true,
		"requires_strong_policy": true,
		"max_completion_tokens": 16384,
	},
	"moonshot": {
		"max_tool_iterations": 6,
		"blank_content_fix": true,
		"requires_strong_policy": true,
		"max_completion_tokens": 16384,
	},
	"x-ai/grok": {
		"max_tool_iterations": 8,
		"blank_content_fix": true,
		"requires_strong_policy": true,
		"max_completion_tokens": 16384,
	},
}

const DEFAULT_PROFILE: Dictionary = {
	"max_tool_iterations": 10,
	"blank_content_fix": false,
	"requires_strong_policy": false,
	"max_completion_tokens": 8192,
}

static func get_profile(model_id: String) -> Dictionary:
	var lower := model_id.to_lower()
	for prefix: String in PROFILES:
		if lower.begins_with(prefix) or lower.contains(prefix):
			return (PROFILES as Dictionary)[prefix]
	return DEFAULT_PROFILE

static func get_max_completion_tokens(model_id: String) -> int:
	var p := get_profile(model_id)
	return p.get("max_completion_tokens", 8192) as int

# Model families that mangle multiple tool calls emitted in one turn — the
# streamed `arguments` strings concatenate and only the first call survives.
# For these we request exactly one tool call per turn via parallel_tool_calls.
const NO_PARALLEL_TOOLS: Array = ["moonshot", "deepseek", "qwen", "meta-llama", "x-ai/grok", "kimi"]

static func supports_parallel_tools(model_id: String) -> bool:
	var lower := model_id.to_lower()
	for prefix: String in NO_PARALLEL_TOOLS:
		if lower.contains(prefix):
			return false
	return true

# Text-mode transport (tools described in the prompt, called via <tool_call>
# tags) is disabled: Kimi emits its native tool tokens regardless of whether a
# tool schema is sent, so text-mode never engaged. The collapsed-batch defect
# is instead repaired in ToolCallNormalizer, which realigns the names and
# arguments. Add a model prefix here only if it genuinely cannot do native
# tool calls at all.
const TEXT_MODE_TOOLS: Array = []

static func uses_text_tools(model_id: String) -> bool:
	var lower := model_id.to_lower()
	for prefix: String in TEXT_MODE_TOOLS:
		if lower.contains(prefix):
			return true
	return false
