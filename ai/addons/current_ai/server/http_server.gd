@tool
extends RefCounted
## Minimal HTTP/1.1 server for MCP "Streamable HTTP", running inside the editor's
## main loop (no Node.js sidecar, no extra processes).
##
## Security model (the #1 failure in existing Godot MCP servers):
##  * binds to 127.0.0.1 only — never "*", so nothing on the LAN can reach it
##  * every request needs `Authorization: Bearer <token>` (random per install)
##  * Host header must be loopback  -> blocks DNS-rebinding from web pages
##  * any browser Origin is rejected -> a website can't drive your editor
##  * request size / idle time limits

signal request_received(req: Dictionary, respond: Callable)

const MAX_BODY := 8 * 1024 * 1024
const MAX_HEADERS := 64 * 1024
const IDLE_TIMEOUT_MS := 30_000
## Time a client gets to send its headers (and so its token).
const HEADER_TIMEOUT_MS := 10_000
## Connections allowed to wait for headers at once; the oldest beyond this are dropped.
const MAX_UNAUTHENTICATED := 64

var port := 0
var token := ""
var _server := TCPServer.new()
var _conns: Array[Dictionary] = []


func start(preferred_port: int, tries: int = 10) -> Error:
	for p in range(preferred_port, preferred_port + tries):
		if _server.listen(p, "127.0.0.1") == OK:
			port = p
			return OK
	return ERR_CANT_OPEN


func stop() -> void:
	for c in _conns:
		c.peer.disconnect_from_host()
	_conns.clear()
	_server.stop()


func is_listening() -> bool:
	return _server.is_listening()


func poll() -> void:
	var now := Time.get_ticks_msec()
	while _server.is_connection_available():
		var peer := _server.take_connection()
		_conns.append({"peer": peer, "buf": PackedByteArray(), "last": now, "born": now, "state": "reading", "scan": 0, "head": {}})
	_limit_unauthenticated()
	var keep: Array[Dictionary] = []
	for c in _conns:
		if _poll_one(c, now):
			keep.append(c)
	_conns = keep


## True while the connection should stay open.
func _poll_one(c: Dictionary, now: int) -> bool:
	var peer: StreamPeerTCP = c.peer
	peer.poll()
	if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return false
	if c.state == "done":
		if now - c.last > 1000:
			peer.disconnect_from_host()
			return false
		return true
	if c.state == "working":
		return true
	var avail := peer.get_available_bytes()
	if avail > 0:
		var r := peer.get_partial_data(avail)
		if r[0] == OK:
			c.buf.append_array(r[1])
			c.last = now
	# a client that has not sent its headers (so has not shown the token) gets less time
	var limit := IDLE_TIMEOUT_MS if not c.head.is_empty() else HEADER_TIMEOUT_MS
	if now - c.last > limit or (c.head.is_empty() and now - c.born > HEADER_TIMEOUT_MS):
		peer.disconnect_from_host()
		return false
	_try_parse(c)
	return true


## Connections that have not yet sent complete, authorised headers cost memory and a
## poll each frame; past MAX_UNAUTHENTICATED the oldest are dropped (new clients still
## get in, so idle sockets cannot lock the editor out).
func _limit_unauthenticated() -> void:
	var waiting := _conns.filter(func(c): return c.head.is_empty() and c.state == "reading")
	if waiting.size() <= MAX_UNAUTHENTICATED:
		return
	waiting.sort_custom(func(a, b): return a.born < b.born)
	for k in waiting.size() - MAX_UNAUTHENTICATED:
		waiting[k].peer.disconnect_from_host()
		_conns.erase(waiting[k])


func _try_parse(c: Dictionary) -> void:
	var buf: PackedByteArray = c.buf
	if c.head.is_empty():
		var header_end := _find_header_end(buf, c.scan)
		if header_end < 0:
			c.scan = maxi(buf.size() - 3, 0)
			if buf.size() > MAX_HEADERS:
				_send(c, 431, {"error": "headers too large"})
			return
		# Request line and headers are ASCII; decoding them as UTF-8 would log a warning
		# for every stray byte a broken or hostile client sends.
		var head := buf.slice(0, header_end).get_string_from_ascii()
		var lines := head.split("\r\n")
		var first := lines[0].split(" ")
		if first.size() < 2:
			_send(c, 400, {"error": "bad request line"})
			return
		var headers := {}
		for i in range(1, lines.size()):
			var idx := lines[i].find(":")
			if idx > 0:
				headers[lines[i].substr(0, idx).strip_edges().to_lower()] = lines[i].substr(idx + 1).strip_edges()
		# Authorise before reading the body: without the token a client never makes the
		# editor hold more than its headers.
		var denial := _security_check(headers)
		if denial != "":
			_send(c, 403 if denial != "unauthorized" else 401, {"error": denial})
			return
		var length := int(headers.get("content-length", "0"))
		if length < 0:
			_send(c, 400, {"error": "bad content-length"})
			return
		if length > MAX_BODY:
			_send(c, 413, {"error": "body too large"})
			return
		c.head = {"method": first[0], "path": first[1], "headers": headers, "start": header_end + 4, "length": length}
	var h: Dictionary = c.head
	if buf.size() < h.start + h.length:
		return  # wait for the rest of the body
	var body := buf.slice(h.start, h.start + h.length).get_string_from_utf8()
	c.state = "working"
	var req := {"method": h.method, "path": h.path, "headers": h.headers, "body": body}
	request_received.emit(req, func(status: int, payload: Variant, extra_headers: Dictionary) -> void:
		_send(c, status, payload, extra_headers))


func _security_check(headers: Dictionary) -> String:
	var host: String = headers.get("host", "")
	var host_name := host.rsplit(":", true, 1)[0] if host.contains(":") else host
	if host_name not in ["127.0.0.1", "localhost", "[::1]"]:
		return "forbidden host '%s' (only loopback is accepted)" % host
	var origin: String = headers.get("origin", "")
	if origin != "":
		# MCP clients don't send Origin; browsers always do. Refuse all browser pages.
		return "browser origins are not allowed"
	var auth: String = headers.get("authorization", "")
	if not _token_matches(auth.trim_prefix("Bearer ").strip_edges()):
		return "unauthorized"
	return ""


func _token_matches(given: String) -> bool:
	# Constant-time compare.
	if given.length() != token.length() or token.is_empty():
		return false
	var diff := 0
	for i in token.length():
		diff |= token.unicode_at(i) ^ given.unicode_at(i)
	return diff == 0


func _send(c: Dictionary, status: int, payload: Variant, extra_headers: Dictionary = {}) -> void:
	if not _conns.has(c):
		return
	var peer: StreamPeerTCP = c.peer
	var body := PackedByteArray()
	if payload != null:
		body = json_safe(payload if payload is String else JSON.stringify(payload)).to_utf8_buffer()
	var reason := {200: "OK", 202: "Accepted", 400: "Bad Request", 401: "Unauthorized", 403: "Forbidden",
		404: "Not Found", 405: "Method Not Allowed", 413: "Payload Too Large", 431: "Request Header Fields Too Large",
		500: "Internal Server Error"}.get(status, "OK")
	var head := "HTTP/1.1 %d %s\r\nContent-Length: %d\r\nConnection: close\r\nCache-Control: no-store\r\n" % [status, reason, body.size()]
	if body.size() > 0:
		head += "Content-Type: application/json\r\n"
	for k in extra_headers:
		head += "%s: %s\r\n" % [k, extra_headers[k]]
	if status == 401:
		head += "WWW-Authenticate: Bearer\r\n"
	head += "\r\n"
	peer.put_data(head.to_utf8_buffer())
	if body.size() > 0:
		peer.put_data(body)
	c.state = "done"
	c.last = Time.get_ticks_msec()


## Index of the blank line ending the headers, or -1. Starts at [param from] so each
## poll only looks at bytes it has not seen (find() runs natively; a per-byte GDScript
## loop over a large buffer every frame stalled the editor).
static func _find_header_end(buf: PackedByteArray, from: int = 0) -> int:
	var i := buf.find(13, from)
	while i >= 0 and i + 3 < buf.size():
		if buf[i + 1] == 10 and buf[i + 2] == 13 and buf[i + 3] == 10:
			return i
		i = buf.find(13, i + 1)
	return -1


## JSON.stringify leaves some control characters (ESC from coloured log lines, for
## one) raw inside strings, which strict JSON parsers reject. Escapes them as \u00XX.
## Tab, newline and carriage return are left alone: JSON.stringify already escapes them
## inside strings, and outside strings they are only the layout of indented JSON.
static func json_safe(json: String) -> String:
	if _CONTROL.search(json) == null:
		return json
	var out := ""
	var last := 0
	for m in _CONTROL.search_all(json):
		out += json.substr(last, m.get_start() - last) + "\\u%04x" % json.unicode_at(m.get_start())
		last = m.get_end()
	return out + json.substr(last)


static var _CONTROL := RegEx.create_from_string("[\\x00-\\x08\\x0b\\x0c\\x0e-\\x1f]")
