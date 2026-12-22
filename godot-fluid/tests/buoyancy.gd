extends SceneTree


func _init() -> void:
	run.call_deferred()


func run() -> void:
	var pool := FluidDomain3D.new()
	pool.side = 12
	pool.open_edges = false
	pool.paused = true
	root.add_child(pool)
	var body := RigidBody3D.new()
	body.mass = 12.
	body.gravity_scale = 0.
	var collision := CollisionShape3D.new()
	collision.shape = BoxShape3D.new()
	body.add_child(collision)
	var buoy := FluidBuoyancy3D.new()
	buoy.domain = pool
	body.add_child(buoy)
	body.position = Vector3(3, 2, 3)
	root.add_child(body)
	await physics_frame
	await physics_frame
	var fluid := FluidGrid3D.new()
	fluid.configure(12, .5, 500, 8, false)
	fluid.emitter(0, body.position, Vector3.ONE * .25, Vector3.RIGHT, 8.)
	fluid.step(1. / 30)
	var before := fluid.sample(body.position)
	pool.before_step.emit(fluid, 1. / 30)
	var after := fluid.sample(body.position)
	await physics_frame
	await physics_frame
	print("Buoyancy ", body.linear_velocity, " / reaction ", after.velocity - before.velocity)
	var ok: bool = body.linear_velocity.y > 0. and after.velocity.y < before.velocity.y
	body.queue_free()
	pool.queue_free()
	await process_frame
	quit(0 if ok else 1)
