extends SceneTree
## Fixed-seed procedural forest. Run with a visible Vulkan window and VSync off.
const SIDE := 40
const VARIANTS := 4
const KINDS := ["oak", "pine", "birch", "maple", "fir"]


func _init() -> void:
	run.call_deferred()


func run() -> void:
	Engine.max_fps = 0
	root.content_scale_size = Vector2i.ZERO
	root.size = Vector2i(1280, 720)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("aecbdb")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("dce9f7")
	env.ambient_light_energy = .66
	env.fog_enabled = true
	env.fog_light_color = Color("aecbdb")
	env.fog_density = .004
	root.world_3d.environment = env
	var sun := DirectionalLight3D.new()
	root.add_child(sun)
	sun.rotation_degrees = Vector3(-39, -48, 0)
	sun.light_energy = 2.1
	sun.light_color = Color("fff1d8")
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 90.
	var plane := MeshInstance3D.new()
	var ground := PlaneMesh.new()
	ground.size = Vector2(1000, 1000)
	var grass := StandardMaterial3D.new()
	grass.albedo_color = Color("788655")
	ground.material = grass
	plane.mesh = ground
	root.add_child(plane)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.position = Vector3(0, 16, 30)
	cam.look_at(Vector3(0, 6, -22))
	var forest := FloraForest3D.new()
	forest.batch_size = 36.
	forest.auto_shed = false
	root.add_child(forest)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4132
	for kind in KINDS:
		forest.species[kind] = {"preset": kind, "seed": 77312, "variants": VARIANTS}
	for i in SIDE * SIDE:
		var x := (i % SIDE - SIDE * .5 + .5) * 7.8 + rng.randf_range(-2., 2.)
		var z := (floorf(float(i) / SIDE) - SIDE * .72) * 8. + rng.randf_range(-2., 2.)
		var basis := Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * rng.randf_range(.8, 1.2))
		var kind: String = KINDS[rng.randi() % KINDS.size()]
		forest.plant(str(i), kind, Transform3D(basis, Vector3(x, 0, z)), rng.randi() % VARIANTS)
	var rid := root.get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(rid, true)
	var start := Time.get_ticks_msec()
	while forest.pools.size() < KINDS.size() * VARIANTS:
		if Time.get_ticks_msec() - start > 30000:
			quit(1)
			return
		await process_frame
	print("Ready ms ", Time.get_ticks_msec() - start)
	for mode in ["summer", "winter"]:
		forest.year = .3 if mode == "summer" else .94
		for i in 75:
			await process_frame
		var frame := []
		var gpu := []
		var cpu := []
		var last := Time.get_ticks_usec()
		for i in 180:
			await process_frame
			var now := Time.get_ticks_usec()
			frame.append((now - last) * .001)
			last = now
			gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(rid))
			cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(rid))
		frame.sort()
		gpu.sort()
		cpu.sort()
		print(JSON.stringify({"season":mode, "frame_ms":frame[90], "p95_ms":frame[170],
			"cpu_ms":cpu[90], "gpu_ms":gpu[90], "batches":forest.batches.size(),
			"draws":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			"primitives":Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)}))
		if "--shots" in OS.get_cmdline_user_args():
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("res://.build/forest_" + mode + ".png")
	quit()
