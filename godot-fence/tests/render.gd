extends SceneTree

func _init() -> void:
	run.call_deferred()

func run() -> void:
	var scene := (load("res://demo/showcase.tscn") as PackedScene).instantiate()
	root.add_child(scene)
	for i in [-1,9,5,8]:
		scene.select(i)
		await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://.build/sample%d.png" % i)
	quit()
