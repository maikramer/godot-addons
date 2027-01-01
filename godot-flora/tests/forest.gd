extends SceneTree
const Forest = preload("res://addons/godot_flora/forest.gd")
var failed := 0


func verify(ok: bool, message: String) -> void:
	print(message, " ", ok)
	if not ok:
		failed += 1


func _init() -> void:
	go.call_deferred()


func go() -> void:
	var f := Forest.new()
	root.add_child(f)
	var cam := Camera3D.new()
	root.add_child(cam)
	cam.position = Vector3(0, 3, 8)
	f.species = {"apple": {"preset": "apple"}, "oak": {"preset": "oak"}}
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	body.add_child(shape)
	root.add_child(body)
	f.plant("a", "apple", Transform3D.IDENTITY)
	f.plant("b", "apple", Transform3D(Basis.IDENTITY, Vector3.RIGHT * 5))
	var n := f.scatter(Rect2(-35, -35, 70, 70), ["oak"], 6., 123)
	verify(n >= 40, "scatter")
	var deadline := Time.get_ticks_msec() + 7000
	while Time.get_ticks_msec() < deadline:
		if f.pools.size() == 5 and f.bodies.has("a"):
			break
		await process_frame
	verify(f.pools.size() == 5 and f.batches.size() > 0 and f.bodies.has("a"), "pool and collider")
	f._stream(cam, cam.position, 0.)
	var grouped := f.batches.size()
	var instances := 0
	for batch in f.batches.values():
		instances += batch.multimesh.visible_instance_count
	f.batch_size = 12.
	f._stream(cam, cam.position, 0.)
	for batch in f.batches.values():
		instances -= batch.multimesh.visible_instance_count
	verify(f.batches.size() > grouped and instances == 0, "spatial batches keep all instances")
	var apple: Dictionary = f.pools["apple#0"]
	var batch: MultiMesh
	for node in f.batches.values():
		if node.multimesh.mesh == apple.meshes[0]:
			batch = node.multimesh
			break
	verify(batch != null, "close tree retains full detail")
	if batch:
		f.year = .94
		f._stream(cam, cam.position, 0.)
		verify(batch.mesh == apple.bare_meshes[0] and batch.mesh.get_surface_count() == 1, "winter wood only")
		f.year = .015
		f._stream(cam, cam.position, 0.)
		verify(batch.mesh == apple.meshes[0], "spring restores blossoms on the same batch")
		f.year = .28
	var original_fov := cam.fov
	cam.fov = 85.
	var wide := FloraLibrary.lod_factor(cam)
	cam.fov = 35.
	verify(FloraLibrary.lod_factor(cam) > wide, "zoom increases apparent size")
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	verify(FloraLibrary.lod_factor(cam) == 0., "orthographic zoom uses size")
	cam.projection = Camera3D.PROJECTION_PERSPECTIVE
	cam.fov = original_fov
	var count := f.ripe("a").size()
	verify(
		(
			count > 0
			and f.pick("a", Vector3.ZERO, 60., true)
			and f.ripe("b").size() == count
			and f.ripe("a").size() == count - 1
		),
		"independent fruit"
	)
	f.condition("b", 1, .5)
	f.ignite(Vector3.RIGHT * 5)
	f.gust(Vector2.ZERO)
	f.chop("a", Vector2.UP)
	verify(f.actors.a.model.materials.has(3), "notch")
	var path := "user://flora-test.bin"
	verify(f.save_state(path) == OK, "save")
	f.chop("a", Vector2.UP)
	f.chop("a", Vector2.UP)
	verify(f.logs.size() == 1 and f.stations.a.felled >= 0., "fell")
	verify(
		(
			f.load_state(path)
			and f.stations.a.progress == 1
			and f.logs.is_empty()
			and f.ripe("a").size() == count - 1
		),
		"restore"
	)
	f.chop("a", Vector2.UP)
	f.chop("a", Vector2.UP)
	for i in 270:
		await physics_frame
		if f.logs[0].landed:
			break
	verify(f.logs[0].landed, "impact")
	verify(f.save_state(path) == OK and f.load_state(path) and f.logs[0].landed, "restore timber")
	print("log length ", f.logs[0].length)
	var split := f.buck(0, .3)
	verify(split > 1 and f.logs.size() == split, "buck")
	f.day = 1.5
	await create_timer(.35).timeout
	verify(f.actors.a.has("sprout"), "sprout")
	f.day = 3.1
	await create_timer(.3).timeout
	verify(f.stations.a.felled < 0. and f.logs.size() == split, "maturity")
	DirAccess.remove_absolute(path)
	f.queue_free()
	await process_frame
	print("Forest failures ", failed)
	quit(int(failed > 0))
