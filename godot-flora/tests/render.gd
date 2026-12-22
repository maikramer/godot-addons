extends SceneTree


func _init() -> void:
	go.call_deferred()


func go() -> void:
	var scene := load("res://demo/grove.tscn").instantiate() as Node3D
	root.add_child(scene)
	for i in 75:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://.build/grove.png")
	var tree := scene.get_node("Exemplar") as FloraTree3D
	tree.preset = "oak"
	tree.age = 0.
	tree.rebuild()
	tree.age = tree.result.mature * .54
	for i in 8:
		await process_frame
	await RenderingServer.frame_post_draw
	print("Growth shader ", tree._using_gpu, " age ", tree.age)
	root.get_texture().get_image().save_png("res://.build/growth.png")
	quit(int(not tree._using_gpu))
