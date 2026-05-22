class_name DispatchRouter
extends RefCounted

## Maps tool function names to handler Callables.
## Lifts the giant `match fn_name` block out of BotToolExecutor so the executor
## keeps only mode / phase / system-prompt concerns.
##
## Each handler Callable must have the signature:
##     func(args: Dictionary, folder_path: String, bot_id: String, ctx: ToolContext) -> Dictionary
##
## Some legacy handlers in this project only take a subset of those arguments
## (e.g. handle_get_file_info(args, folder_path)). To keep the router uniform,
## BotToolExecutor wraps every legacy handler in a small lambda that drops the
## arguments the underlying op does not consume.

var _handlers: Dictionary = {}            # String -> Callable

func register(name: String, handler: Callable) -> void:
	_handlers[name] = handler

func register_many(map: Dictionary) -> void:
	for k: String in map:
		_handlers[k] = map[k]

func has(name: String) -> bool:
	return _handlers.has(name)

func handler_count() -> int:
	return _handlers.size()

func handler_names() -> Array:
	return _handlers.keys()

func dispatch(name: String, args: Dictionary, folder_path: String, bot_id: String, ctx: ToolContext) -> Dictionary:
	if not _handlers.has(name):
		return {
			"result": "Error: unknown tool: " + name,
			"chat_icon": "⚠",
			"chat_msg": "Unknown tool: " + name,
		}
	var cb: Callable = _handlers[name]
	var out: Variant = cb.call(args, folder_path, bot_id, ctx)
	if out is Dictionary:
		return out
	return {
		"result": "Error: handler for " + name + " returned non-dict (got " + str(typeof(out)) + ")",
		"chat_icon": "⚠",
		"chat_msg": name + ": bad return type",
	}
