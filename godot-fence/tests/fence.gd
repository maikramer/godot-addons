extends SceneTree

const Fence = preload("res://addons/godot_fence/fence.gd")
var errors := 0


func _init() -> void:
	run.call_deferred()


func check(ok: bool, title: String) -> void:
	print("ok  " if ok else "FAIL ", title)
	errors += int(not ok)


func hits(x: float, z: float, delta: Vector3) -> bool:
	var point := Vector3(x, 0.7, z)
	var query := PhysicsRayQueryParameters3D.create(point - delta, point + delta)
	return not root.world_3d.direct_space_state.intersect_ray(query).is_empty()


func run() -> void:
	var fence := Fence.new()
	fence.style = "gate"
	root.add_child(fence)
	await process_frame
	await physics_frame
	await physics_frame
	check(hits(1.5, 0, Vector3.BACK), "closed leaf blocks path")
	var leaf := fence.leaf
	fence.swing(90, .15)
	await create_timer(.3).timeout
	await physics_frame
	check(leaf == fence.leaf and not hits(1.5, 0, Vector3.BACK), "opens without rebuilding")
	check(hits(.12, 1.5, Vector3.RIGHT), "collider follows hinge")
	check(hits(3, 0, Vector3.BACK), "latch post stays fixed")
	fence.collider = "posts"
	await process_frame
	await physics_frame
	await physics_frame
	check(not hits(.12, 1.5, Vector3.RIGHT) and hits(0, 0, Vector3.BACK), "posts only")
	fence.collider = "none"
	await process_frame
	await physics_frame
	await physics_frame
	check(not hits(0,0,Vector3.BACK), "no collision")
	fence.style = "picket"
	fence.position = Vector3(7,2,5)
	fence.rotation.y = PI/2
	fence.ground = func(_x: float, z: float) -> float: return z
	fence.overrides = {"spacing": 1.0, "boards": 4, "seed": 12, "board_length":[0.7,1.0]}
	await process_frame
	check(fence.posts.size() == 4 and is_zero_approx(fence.posts[-1].y), "rotated path on slope")
	fence.follow = "points"
	fence.closed = true
	fence.curve.add_point(Vector3(3,0,4))
	await process_frame
	check(fence.posts.size() == 12 and fence.posts[0].y == 0, "closed triangle, no duplicate posts")
	var mesh: ArrayMesh = fence.generated.get_child(0).mesh
	var arrays := mesh.surface_get_arrays(0)
	check(arrays[Mesh.ARRAY_TANGENT].size() == arrays[Mesh.ARRAY_VERTEX].size()*4, "normal mapping")
	var packed := PackedScene.new()
	packed.pack(fence)
	check(packed.get_state().get_node_count() == 1, "no generated state in scene")
	fence.curve.set_point_position(1, Vector3.ZERO)
	await process_frame
	check(fence.generated == null and not fence.problem.is_empty(), "invalid line clears stale geometry")
	fence.curve.clear_points()
	fence.curve.add_point(Vector3.ZERO)
	fence.curve.add_point(Vector3.RIGHT * 2.4)
	fence.style = "rope"
	fence.closed = false
	fence.overrides = {}
	await process_frame
	var solver := fence.generated.get_child(1)
	var ref: Vector3 = solver.reference[4]
	for step in 30:
		solver.solve(Vector3.ZERO, Vector3(ref.x,0.0,ref.z+0.15))
	check(solver.current[4].z < ref.z - .2, "rope yields to contact")
	check(solver.current[0] == solver.reference[0] and solver.current[8] == solver.reference[8], "pins stay fixed")
	for step in 180:
		solver.solve(Vector3.ZERO,Vector3.DOWN*10)
	check(absf(solver.current[4].z - ref.z) < .08, "rope settles")
	fence.queue_free()
	await process_frame
	quit(errors)
