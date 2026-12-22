extends SceneTree

func _init() -> void:
	run.call_deferred()

func run() -> void:
	var sim := preload("res://addons/godot_fauna/world.gd").new()
	sim.load_brain("res://kernel/assets/rabbit.noetic.ron")
	var id := sim.spawn("rabbit", Vector2.ZERO)
	var remote := preload("res://addons/godot_fauna/remote.gd").new()
	root.add_child(remote)
	if remote.start(sim, 0) != OK:
		quit(1)
		return
	for method in remote.METHODS + ["damage"]:
		var request := HTTPRequest.new()
		root.add_child(request)
		request.timeout = 3
		var body := JSON.stringify({"id":1,"method":method,"params":{"id":id},"jsonrpc":"2.0"})
		request.request("http://127.0.0.1:%d/" % remote.server.get_local_port(),PackedStringArray(["Content-Type: application/json"]),HTTPClient.METHOD_POST,body)
		var response: Array = await request.request_completed
		var result: Variant = JSON.parse_string(response[3].get_string_from_utf8())
		if response[1]!=200 or not result is Dictionary or not result.has("error" if method=="damage" else "result"):
			printerr("FAIL ", method, response)
			quit(1)
			return
		print("ok ", method)
	quit()
