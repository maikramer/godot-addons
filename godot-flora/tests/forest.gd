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
