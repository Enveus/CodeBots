class_name StreamingChatClient
extends Node

## OpenRouter streaming chat client. Replaces HTTPRequest (which buffers the
## entire response before returning) with a non-blocking HTTPClient that polls
## for chunks each frame, parses Server-Sent Events, and emits incremental
## updates while a response is still in flight.
##
## Emits:
##   content_delta(text: String)             — incremental assistant text
##   tool_call_started(name: String)         — first time a tool_call name appears
##   completed(final_msg: Dictionary, usage: Dictionary, finish_reason: String)
##   failed(http_code: int, error_body: String)
##
## The aggregated final_msg has the same shape as OpenRouter's non-streaming
## `choices[0].message` object, so BotSessionController can plug it straight
## into its existing _on_response handler.

signal content_delta(text: String)
signal tool_call_started(name: String)
signal completed(final_msg: Dictionary, usage: Dictionary, finish_reason: String)
signal failed(http_code: int, error_body: String)

const HOST := "openrouter.ai"
const PORT := 443
const PATH := "/api/v1/chat/completions"
# A request that produces no bytes for this long is considered stalled and is
# failed — without this, a stalled SSE stream (a documented Kimi/OpenRouter
# defect) hangs the whole session forever.
const STALL_TIMEOUT_MS := 120_000

enum State { IDLE, CONNECTING, REQUESTING, STREAMING, DONE, ERROR }

var _http: HTTPClient = null
var _state: State = State.IDLE
var _last_data_ms: int = 0            # ticks at last received byte / state advance
var _buffer: String = ""              # incomplete SSE chunk carried between frames
var _content_buf: String = ""         # accumulated assistant text
var _tool_calls: Array = []            # accumulated tool_calls (by index)
var _finish_reason: String = "stop"
var _usage: Dictionary = {}
var _error_body: String = ""
var _http_code: int = 0
var _cancelled: bool = false
var _announced_tools: Dictionary = {}  # tool_call index -> true once announced

func _ready() -> void:
	set_process(false)

func send(api_key: String, body: Dictionary) -> void:
	if _state != State.IDLE:
		push_error("StreamingChatClient: send() called while not idle (state=" + str(_state) + ")")
		return
	_reset()
	_last_data_ms = Time.get_ticks_msec()
	# Force streaming + include usage
	body = body.duplicate(true)
	body["stream"] = true
	body["stream_options"] = {"include_usage": true}

	_http = HTTPClient.new()
	var err := _http.connect_to_host(HOST, PORT, TLSOptions.client())
	if err != OK:
		_fail(0, "connect_to_host failed: " + str(err))
		return
	_state = State.CONNECTING
	# Stash request params for when CONNECTED fires
	_pending_request = {
		"api_key": api_key,
		"body": JSON.stringify(body),
	}
	set_process(true)

func cancel() -> void:
	_cancelled = true
	_finalize()

# ── Internal state ────────────────────────────────────────────────────────────

var _pending_request: Dictionary = {}

func _reset() -> void:
	_state = State.IDLE
	_buffer = ""
	_content_buf = ""
	_tool_calls = []
	_finish_reason = "stop"
	_usage = {}
	_error_body = ""
	_http_code = 0
	_cancelled = false
	_announced_tools.clear()
	_pending_request.clear()

func _process(_delta: float) -> void:
	if _http == null:
		return
	_http.poll()
	var status := _http.get_status()

	# Stall guard — fail a request that has gone silent so the session can't hang.
	if _state in [State.CONNECTING, State.REQUESTING, State.STREAMING]:
		if Time.get_ticks_msec() - _last_data_ms > STALL_TIMEOUT_MS:
			_fail(0, "Request stalled — no response for " +
				str(STALL_TIMEOUT_MS / 1000) + "s")
			return

	match _state:
		State.CONNECTING:
			if status == HTTPClient.STATUS_CONNECTED:
				_send_request_now()
			elif status in [HTTPClient.STATUS_CANT_CONNECT, HTTPClient.STATUS_CANT_RESOLVE,
					HTTPClient.STATUS_TLS_HANDSHAKE_ERROR, HTTPClient.STATUS_DISCONNECTED]:
				_fail(0, "connection failed (status " + str(status) + ")")
		State.REQUESTING:
			if status == HTTPClient.STATUS_BODY:
				_http_code = _http.get_response_code()
				if _http_code != 200:
					_state = State.ERROR
				else:
					_state = State.STREAMING
			elif status in [HTTPClient.STATUS_CANT_CONNECT, HTTPClient.STATUS_DISCONNECTED]:
				_fail(0, "request failed (status " + str(status) + ")")
		State.STREAMING:
			_drain_chunks()
			if status != HTTPClient.STATUS_BODY:
				_finalize()
		State.ERROR:
			_drain_chunks()
			if status != HTTPClient.STATUS_BODY:
				_fail(_http_code, _error_body)

func _send_request_now() -> void:
	var api_key: String = _pending_request.get("api_key", "")
	var body: String = _pending_request.get("body", "")
	var headers := PackedStringArray([
		"Authorization: Bearer " + api_key,
		"Content-Type: application/json",
		"Accept: text/event-stream",
		"HTTP-Referer: https://codebots.local",
		"X-Title: CodeBots Station",
	])
	var err := _http.request(HTTPClient.METHOD_POST, PATH, headers, body)
	if err != OK:
		_fail(0, "request() failed: " + str(err))
		return
	_state = State.REQUESTING

func _drain_chunks() -> void:
	while _http != null and _http.has_response() and _http.get_status() == HTTPClient.STATUS_BODY:
		var chunk := _http.read_response_body_chunk()
		if chunk.is_empty():
			break
		_last_data_ms = Time.get_ticks_msec()
		var text := chunk.get_string_from_utf8()
		if _state == State.ERROR:
			_error_body += text
			continue
		_buffer += text
		_parse_sse_buffer()
		# _parse_sse_buffer → _handle_event → _finalize may null out _http mid-loop.
		# Bail before the next iteration condition dereferences a null _http.
		if _http == null or _state == State.DONE:
			return

func _parse_sse_buffer() -> void:
	# SSE events end at double-newline. Lines within an event start with "data: ".
	while true:
		var split_idx := _buffer.find("\n\n")
		if split_idx < 0:
			# Some servers use \r\n\r\n
			split_idx = _buffer.find("\r\n\r\n")
			if split_idx < 0:
				return
			var event := _buffer.substr(0, split_idx)
			_buffer = _buffer.substr(split_idx + 4)
			_handle_event(event)
		else:
			var event := _buffer.substr(0, split_idx)
			_buffer = _buffer.substr(split_idx + 2)
			_handle_event(event)

func _handle_event(event_text: String) -> void:
	for line: String in event_text.split("\n"):
		var s := line.strip_edges()
		if s.is_empty() or s.begins_with(":"):
			continue
		if not s.begins_with("data:"):
			continue
		var payload := s.substr(5).strip_edges()
		if payload == "[DONE]":
			_finalize()
			return
		var parsed: Variant = JSON.parse_string(payload)
		if not (parsed is Dictionary):
			continue
		_apply_delta(parsed as Dictionary)

func _apply_delta(d: Dictionary) -> void:
	var usage_v: Variant = d.get("usage", null)
	if usage_v is Dictionary:
		_usage = usage_v as Dictionary
	var choices_v: Variant = d.get("choices", [])
	if not (choices_v is Array):
		return
	var choices: Array = choices_v
	if choices.is_empty():
		return
	var ch: Dictionary = choices[0] as Dictionary
	var fr_v: Variant = ch.get("finish_reason", null)
	if fr_v is String and not (fr_v as String).is_empty():
		_finish_reason = fr_v as String
	var delta_v: Variant = ch.get("delta", {})
	if not (delta_v is Dictionary):
		return
	var delta: Dictionary = delta_v

	var content_v: Variant = delta.get("content", null)
	if content_v is String and not (content_v as String).is_empty():
		var c: String = content_v
		_content_buf += c
		content_delta.emit(c)

	var tc_v: Variant = delta.get("tool_calls", null)
	if tc_v is Array:
		for tc_part_v: Variant in (tc_v as Array):
			if tc_part_v is Dictionary:
				_merge_tool_call(tc_part_v as Dictionary)

func _merge_tool_call(part: Dictionary) -> void:
	var idx_v: Variant = part.get("index", 0)
	var idx: int = idx_v if idx_v is int else 0
	while _tool_calls.size() <= idx:
		_tool_calls.append({"id": "", "type": "function", "function": {"name": "", "arguments": ""}})

	var fn_part_v: Variant = part.get("function", {})
	var fn_part: Dictionary = fn_part_v if fn_part_v is Dictionary else {}
	var name_v: Variant = fn_part.get("name", "")
	var incoming_name: String = name_v as String if name_v is String else ""
	var id_v: Variant = part.get("id", "")
	var incoming_id: String = id_v as String if id_v is String else ""

	# Some providers reuse the same index for every call in a batch. Start a
	# fresh slot when a new tool call clearly begins — signalled by a different
	# name, or a different call id, arriving for an already-populated slot.
	var cur: Dictionary = _tool_calls[idx] as Dictionary
	var cur_fn: Dictionary = cur.get("function", {})
	var existing_name: String = cur_fn.get("name", "") as String
	var existing_id: String = cur.get("id", "") as String
	var starts_new_call := false
	if not incoming_name.is_empty() and not existing_name.is_empty() and existing_name != incoming_name:
		starts_new_call = true
	if not incoming_id.is_empty() and not existing_id.is_empty() and existing_id != incoming_id:
		starts_new_call = true
	if starts_new_call:
		_tool_calls.append({"id": "", "type": "function", "function": {"name": "", "arguments": ""}})
		idx = _tool_calls.size() - 1
		cur = _tool_calls[idx] as Dictionary
		cur_fn = cur.get("function", {})

	if not incoming_id.is_empty():
		cur["id"] = incoming_id

	if not incoming_name.is_empty():
		cur_fn["name"] = incoming_name
		if not _announced_tools.has(idx):
			_announced_tools[idx] = true
			tool_call_started.emit(incoming_name)
	var args_v: Variant = fn_part.get("arguments", "")
	if args_v is String and not (args_v as String).is_empty():
		cur_fn["arguments"] = (cur_fn.get("arguments", "") as String) + (args_v as String)
	cur["function"] = cur_fn
	_tool_calls[idx] = cur

func _finalize() -> void:
	if _state == State.DONE:
		return
	if _cancelled:
		_state = State.DONE
		set_process(false)
		_close_http()
		return
	if _state == State.ERROR or _http_code != 200:
		_fail(_http_code, _error_body)
		return
	_state = State.DONE
	set_process(false)
	# Drop empty tool_call stubs — sometimes OpenRouter sends a placeholder
	# `tool_calls: [{}]` chunk that never gets populated. An empty `arguments`
	# string is invalid JSON downstream and crashes the executor.
	var clean_tool_calls: Array = []
	for tc_v: Variant in _tool_calls:
		if not (tc_v is Dictionary):
			continue
		var tc: Dictionary = tc_v
		var fn: Dictionary = tc.get("function", {})
		var fn_name: String = fn.get("name", "") as String
		var fn_args: String = fn.get("arguments", "") as String
		if fn_name.is_empty():
			continue  # never received a name → drop
		# Ensure arguments is at minimum a valid empty JSON object
		if fn_args.is_empty():
			fn["arguments"] = "{}"
			tc["function"] = fn
		clean_tool_calls.append(tc)
	var final_msg: Dictionary = {
		"role": "assistant",
		"content": _content_buf,
	}
	if not clean_tool_calls.is_empty():
		final_msg["tool_calls"] = clean_tool_calls
		# If we have tool_calls but finish_reason still says "stop", correct it
		if _finish_reason == "stop":
			_finish_reason = "tool_calls"
	completed.emit(final_msg, _usage, _finish_reason)
	_close_http()

func _fail(code: int, body: String) -> void:
	_state = State.ERROR
	set_process(false)
	failed.emit(code, body)
	_close_http()

func _close_http() -> void:
	if _http != null:
		_http.close()
		_http = null

func is_busy() -> bool:
	return _state in [State.CONNECTING, State.REQUESTING, State.STREAMING]
