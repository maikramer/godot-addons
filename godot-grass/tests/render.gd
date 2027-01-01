extends SceneTree

var failures := 0


func _initialize() -> void:
	run.call_deferred()


func capture(label: String) -> Image:
	for i in 10:
		await process_frame
	await RenderingServer.frame_post_draw
	var img := root.get_texture().get_image()
	if img.save_png("res://.build/" + label + ".png") != OK:
		failures += 1
	return img


func differs(a: Image, b: Image) -> bool:
	var changed := 0
	for y in range(a.get_height() / 2, a.get_height(), 8):
		for x in range(0, a.get_width(), 8):
			if a.get_pixel(x, y) != b.get_pixel(x, y):
				changed += 1
	return changed > a.get_width() * a.get_height() / 1024


# At each handoff, force both meshes on the same patch from a fixed view.
# The rows and the petals should already have converged in the vertex shader.
func handoff(grass: Node, cam: Camera3D) -> void:
	var key := Vector2i(0, -12)
	var position := cam.position
	var rotation := cam.rotation
	grass.set_process(false)
	for tile: Vector2i in grass.tiles:
		for batch: MultiMeshInstance3D in grass.tiles[tile]:
			batch.visible = tile == key
			batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for lod in 2:
		cam.position = Vector3(6., 2., grass.radius * (.08 if lod == 0 else .5) - (0. if lod == 0 else 9.5))
		cam.look_at(Vector3(6., 0., -3.))
		var views: Array[Image] = []
		for level in [lod, lod + 1]:
			for batch in grass.tiles[key]:
				batch.multimesh.mesh = grass.meshes[level * 2 + batch.flower]
			views.append(await capture("handoff_%d_%d" % [lod, level]))
		var changed := 0
		for y in range(0, views[0].get_height(), 3):
			for x in range(0, views[0].get_width(), 3):
				var delta := views[0].get_pixel(x, y) - views[1].get_pixel(x, y)
				if maxf(absf(delta.r), maxf(absf(delta.g), absf(delta.b))) > .08:
					changed += 1
		print("LOD ", lod, " changed samples: ", changed)
		if changed * 9 > views[0].get_width() * views[0].get_height() * .001:
			failures += 1
	cam.position = position
	cam.rotation = rotation
	grass.set_process(true)


func run() -> void:
	var scene = load("res://demo.tscn").instantiate()
	root.add_child(scene)
	var grass = scene.get_node("Grass")
	grass.enabled = false
	var bare := await capture("bare")
	grass.enabled = true
	for preset in ["FLOWERING_MEADOW", "WHEAT_FIELD", "PASTURE"]:
		grass.preset = preset
		grass.snow = 0.
		grass.wind = Vector2.ZERO
		for i in 300:
			await process_frame
			if (
				grass.generated > 0
				and not grass.rebuild
				and grass.jobs.is_empty()
				and grass.pending.is_empty()
			):
				break
		var image := await capture(preset)
		print(preset, " ", grass.stats())
		if not differs(bare, image) or grass.selected_count == 0 or not grass.jobs.is_empty():
			failures += 1
		if preset == "FLOWERING_MEADOW":
			var count: int = grass.generated
			# Advance the wave by a known time, independent of GPU speed.
			grass.set_process(false)
			grass.ripple(Vector3(1., 0., -.5), 3.)
			grass._advance_ripples(.2)
			var crest := await capture("crest")
			grass._advance_ripples(.6)
			var recovered := await capture("recovered")
			grass.set_process(true)
			if not differs(image, crest) or differs(image, recovered):
				failures += 1
			grass.wetness = 1.
			var wet := await capture("wet")
			grass.wetness = 0.
			if not differs(image, wet):
				failures += 1
			grass.trample(Vector3(1., 0., .45), .8, 1.)
			# Synchronize with the 30 Hz footprint texture, even at high FPS.
			await create_timer(.07).timeout
			var pressed := await capture("pressed")
			if not differs(image, pressed):
				failures += 1
			grass.tracks.clear()
			grass.material.set_shader_parameter("snow_height_range", Vector2(80., 110.))
			grass.snow = 1.
			var valley := await capture("valley")
			if differs(image, valley):
				failures += 1
			grass.material.set_shader_parameter("snow_height_range", Vector2(-501., -500.))
			var buried := await capture("snow")
			grass.snow = 0.
			var thaw := await capture("thaw")
			if not differs(image, buried) or differs(thaw, image) or count != grass.generated:
				failures += 1
		if preset != "PASTURE":
			await handoff(grass, scene.get_node("Camera"))
	print("Render failures: ", failures)
	quit(failures)
