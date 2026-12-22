extends SceneTree


func _init() -> void:
	run.call_deferred()


func run() -> void:
	var scene := load("res://demo/channel.tscn").instantiate() as Node3D
	root.add_child(scene)
	var deadline := Time.get_ticks_msec() + 45000
	while scene.water.metrics.get("seconds", 0.) < 5. and Time.get_ticks_msec() < deadline:
		await process_frame
	print(scene.water.metrics)
	if not scene.water.mesh:
		quit(1)
		return
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://.build/channel.png")
	quit()
