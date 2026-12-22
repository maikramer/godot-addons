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
			grass.snow = 1.
			var buried := await capture("snow")
			grass.snow = 0.
			var thaw := await capture("thaw")
			if not differs(image, buried) or differs(thaw, image) or count != grass.generated:
				failures += 1
	print("Render failures: ", failures)
	quit(failures)
