extends SceneTree


func _init() -> void:
	run.call_deferred()


func run() -> void:
	var scene := load("res://demo/bacia.tscn").instantiate() as Node
	root.add_child(scene)
	var b: Node = scene.get_node("Bacia")
	if not b.running:
		quit(1)
		return
	var start := Time.get_ticks_msec()
	for i in 30:
		await process_frame
	print(
		"scene ",
		b.rock_count,
		" rocks ",
		b.field.gpu.calls.size(),
		" passes ",
		Time.get_ticks_msec() - start,
		" ms"
	)
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://.build/bacia.png")
	var ok: bool = not b.field.gpu.failed and b.rock_count > 0
	var sample: Dictionary = scene.sky.environment_at(scene.target)
	ok = ok and sample.wind.is_finite() and sample.illuminance >= 0. and sample.has("water_depth")
	ok = ok and b._density != null and scene.sky.env.volumetric_fog_enabled
	var weather: String = scene.sky.weather
	var snapshot := var_to_bytes({"field": b.field.snapshot(), "sky": scene.sky.snapshot()})
	var saved: Dictionary = bytes_to_var(snapshot)
	scene.sky.force_weather("Rain")
	b._step(.09)
	b._publish()
	print("Rain particles ", b.motion.active_particles)
	ok = ok and b.motion.active_particles > 0 and not b.field.gpu.failed
	await RenderingServer.frame_post_draw
	ok = ok and b.field.restore(saved.field) and scene.sky.restore(saved.sky)
	ok = ok and weather == scene.sky.weather
	scene.cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	scene.cam.size = 40.
	scene.cam.global_position = Vector3(0., 1500., 0.)
	scene.cam.look_at(Vector3.ZERO, Vector3.FORWARD)
	b._step(.1)
	b._publish()
	ok = ok and is_equal_approx(b.motion.precipitation_center.y, b.height_at(Vector3.ZERO))
	print("Basin simulation and restore ", ok)
	scene.queue_free()
	await process_frame
	quit(int(not ok))
