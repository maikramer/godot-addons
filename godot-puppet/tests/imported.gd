extends SceneTree
const Puppet := preload("res://addons/godot_puppet/puppet.gd")


func _initialize():
	run.call_deferred()


func run():
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	if OS.get_cmdline_user_args().is_empty():
		printerr("Pass the absolute path of a humanoid GLB after --")
		quit(1)
		return
	var path := OS.get_cmdline_user_args()[0]
	if doc.append_from_file(path, state) != OK:
		quit(1)
		return
	var model := doc.generate_scene(state)
	root.add_child(model)
	var skeletons := model.find_children("*", "Skeleton3D", true, false)
	if skeletons.is_empty():
		printerr("No skeleton in ", path)
		quit(1)
		return
	var sk: Skeleton3D = skeletons[0]
	print("model ", sk.get_path(), " ", sk.get_bone_count(), " ", sk.global_transform)
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(30, 1, 30)
	floor_body.add_child(shape)
	root.add_child(floor_body)
	floor_body.position.y = -0.5
	var p := Puppet.new()
	p.failed.connect(
		func(reason):
			print("FAIL ", reason)
			quit(1)
	)
	p.mode_changed.connect(func(a, b): print(a, " -> ", b))
	p.motion_root = model
	sk.add_child(p)
	var players := model.find_children("*", "AnimationPlayer", true, false)
	if players:
		var player: AnimationPlayer = players[0]
		print(player.get_animation_list().slice(0, 8))
		for clip in player.get_animation_list():
			if clip.to_lower() == "idle":
				player.play(clip)
				break
	for i in 360:
		await physics_frame
		if i % 60 == 10:
			print(
				i,
				" ",
				p.mode,
				" ",
				p.info.get("height"),
				" ",
				p.info.get("com"),
				" vertices ",
				p.skin_vertices
			)
		if i == 35:
			p.hit(Puppet.Part.UPPER_ARM_L, Vector3(10, 0, 0))
		if i == 100:
			p.kill()
		if i == 245:
			p.revive()
	quit(0 if p.mode == "Animated" and p.skin_vertices > 0 else 1)
