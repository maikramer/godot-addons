extends SceneTree


func _initialize():
	run.call_deferred()


func run():
	var lab := preload("res://sandbox.tscn").instantiate()
	root.add_child(lab)
	for i in 180:
		await process_frame
		if i == 25:
			lab.puppet.kill()
		if i in [20, 80, 170]:
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("res://.build/frame%d.png" % i)
	quit()
