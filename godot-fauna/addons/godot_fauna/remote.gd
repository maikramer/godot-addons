extends Node
## Noetic editor's read-only JSON-RPC subset. Explicit opt-in for debug builds.
const METHODS := ["rpc.discover", "noetic.agents", "noetic.agent_state", "noetic.extensions"]
const LIMIT := 16384
var snapshot: Callable
var world: RefCounted
var server := TCPServer.new()
var pending := []


func start(simulation: RefCounted, port := 15702) -> Error:
	if not OS.is_debug_build():
		return ERR_UNAVAILABLE
	world = simulation
	process_mode = Node.PROCESS_MODE_ALWAYS
	return server.listen(port, "127.0.0.1")


func answer(request: Dictionary) -> Dictionary:
	var reply := {"jsonrpc":"2.0", "id":request.get("id")}
	var data := {}
	match request.get("method"):
		"rpc.discover":
			var methods := []
			for name_ in METHODS:
				methods.append({"name":name_})
			if snapshot.is_valid():
				methods.append({"name":"fauna.snapshot"})
			data.methods = methods
		"fauna.snapshot":
			if snapshot.is_valid():
				reply.result = snapshot.call()
				return reply
			reply.error = {"code":-32601,"message":"No population provider"}
			return reply
		"noetic.agents":
			reply.result = world.kernel.dispatch({"op":"agents"}).agents
			return reply
		"noetic.agent_state":
			var params: Variant = request.get("params")
			if params is Dictionary and (params.get("id") is int or params.get("id") is float):
				data = world.kernel.dispatch({"op":"agent_state","id":int(params.id)})
				data.erase("detail")
			else:
				data.error = "Missing id"
		"noetic.extensions":
			data = world.kernel.dispatch({"op":"extensions"})
		_:
			reply.error = {"code":-32601,"message":"Unknown method"}
			return reply
	if data.has("error"):
		reply.error = {"code":-32602,"message":data.error}
	else:
		reply.result = data
	return reply


func poll_request(client: Dictionary) -> bool:
	var peer: StreamPeerTCP = client.peer
	peer.poll()
	if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED or Time.get_ticks_msec() > client.timeout:
		return true
	var count := peer.get_available_bytes()
	if not count:
		return false
	if count + client.buf.size() > LIMIT:
		return true
	var bytes := peer.get_data(count)
	if bytes[0] != OK:
		return true
	client.buf.append_array(bytes[1])
	var raw: String = client.buf.get_string_from_utf8()
	var boundary := raw.find("\r\n\r\n")
	if boundary < 0:
		return false
	var header := raw.left(boundary).to_lower()
	if not header.begins_with("post / http/"):
		return true
	var size := -1
	for line in header.split("\r\n"):
		if line.begins_with("content-length:"):
			size = line.get_slice(":", 1).to_int()
	if size < 1 or size > LIMIT:
		return true
	var body := raw.substr(boundary + 4)
	if body.to_utf8_buffer().size() < size:
		return false
	var input: Variant = JSON.parse_string(body)
	if not input is Dictionary:
		return true
	var text := JSON.stringify(answer(input))
	var response := "HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Type: application/json\r\nContent-Length: %d\r\n\r\n" % text.to_utf8_buffer().size()
	peer.put_data((response + text).to_utf8_buffer())
	return true


func _process(_delta: float) -> void:
	if not server.is_listening():
		return
	while pending.size() < 8 and server.is_connection_available():
		pending.append({"peer":server.take_connection(), "buf":PackedByteArray(), "timeout":Time.get_ticks_msec()+1500})
	for i in range(pending.size()-1, -1, -1):
		if poll_request(pending[i]):
			pending[i].peer.disconnect_from_host()
			pending.remove_at(i)
