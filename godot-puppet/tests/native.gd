extends SceneTree
## Exercise the controller with real physics ticks, independent of rendering.
const Rig := preload("res://addons/godot_puppet/test_rig.gd")
const Puppet := preload("res://addons/godot_puppet/puppet.gd")
const Profile := preload("res://addons/godot_puppet/profile.gd")
const Part := Puppet.Part

var actor := CharacterBody3D.new()
var puppet := Puppet.new()
var checks := 0
var errors := 0
var steps := 0
var modes := []


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		printerr("FAIL ", message)


func ticks(count: int) -> void:
	for i in count:
		await physics_frame


func _initialize() -> void:
	run.call_deferred()


func reset_rig() -> void:
	puppet.release()
	actor.global_transform = Transform3D.IDENTITY
	puppet.profile = Profile.new()
	puppet.profile.getup_delay = -1.0
	modes.clear()
	steps = 0


func run() -> void:
	var floor_body := StaticBody3D.new()
	var floor_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(80, 1, 80)
	floor_shape.shape = box
	floor_body.add_child(floor_shape)
	floor_body.position.y = -0.5
	root.add_child(floor_body)
	root.add_child(actor)
	var skeleton := Rig.make()
	actor.add_child(skeleton)
	puppet.detailed_state = true
	puppet.motion_root = actor
	puppet.start_mounted = false
	puppet.mode_changed.connect(func(_a, b): modes.append(b))
	puppet.step_taken.connect(func(_side, _position): steps += 1)
	puppet.failed.connect(func(reason): check(false, reason))
	skeleton.add_child(puppet)

	# Match the reference unassisted stance and directional recovery trials.
	for impulse: Vector3 in [
		Vector3.ZERO,
		Vector3.RIGHT * 25,
		Vector3.LEFT * 25,
		Vector3.FORWARD * 25,
		Vector3.BACK * 25,
		Vector3.BACK * 70,
		Vector3.FORWARD * 140
	]:
		reset_rig()
		if impulse.is_zero_approx():
			puppet.profile.upright_assist = 0.0
		puppet.gaze(Vector3.FORWARD, 0.05)
		await ticks(30)
		var rest: float = puppet.info.pelvis_height
		if impulse.is_zero_approx():
			puppet.activate()
		else:
			puppet.push(impulse)
		var low := rest
		var lifted := false
		for i in 300:
			await physics_frame
			low = minf(low, puppet.info.pelvis_height)
			lifted = lifted or puppet.info.feet_down < 2
		if impulse.length() > 100:
			check(
				"Falling" in modes and puppet.mode == &"Down" and puppet.info.com[1] < 0.45,
				"overwhelming push lands"
			)
		else:
			check(
				"Falling" not in modes and puppet.mode == &"Animated" and low > 0.80 * rest,
				"recovery %s" % impulse
			)
			if impulse.length() > 60:
				check(steps > 0 and lifted, "recovery actually moved a foot")

	reset_rig()
	puppet.profile.self_collision = true
	puppet.profile.foot_mass_scale = 2
	puppet.gaze(Vector3.FORWARD, 0.05)
	await ticks(30)
	var rig = puppet._space.rigs[puppet._id]
	var knee: RID = rig.joints[Part.CALF_L]
	check(PhysicsServer3D.joint_get_type(knee) == PhysicsServer3D.JOINT_TYPE_6DOF, "native knee")
	check(
		PhysicsServer3D.generic_6dof_joint_get_flag(
			knee, 0, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_ANGULAR_SPRING
		),
		"knee motor"
	)
	check(
		(
			PhysicsServer3D.generic_6dof_joint_get_param(
				knee, 0, PhysicsServer3D.G6DOF_JOINT_ANGULAR_DRIVE_TORQUE_LIMIT
			)
			> 0
		),
		"bounded angular drive"
	)
	check(
		PhysicsServer3D.body_get_collision_mask(puppet.body_rid(Part.HEAD)) & (1 << 30) != 0,
		"self collision mask"
	)
	check(
		puppet.info.feet_down == 2 and is_equal_approx(puppet.info.mass, 70.0),
		"standing with self collision and adjusted feet"
	)
	var origin: Vector3 = puppet.center()
	puppet.release()
	await ticks(2)
	var cast := PhysicsRayQueryParameters3D.create(
		origin - Vector3.BACK, origin + Vector3.BACK, 1 << 30
	)
	check(root.world_3d.direct_space_state.intersect_ray(cast).is_empty(), "no ghost after release")

	reset_rig()
	actor.position = Vector3(8, 0, 2)
	puppet.gaze(Vector3.FORWARD, 0.05)
	await ticks(15)
	check(
		(
			puppet.center().distance_to(actor.position + Vector3.UP) < 0.2
			and Puppet.vector(puppet.info.velocity).length() < 0.2
		),
		"teleport has no inherited kick"
	)
	# A gravity override in the live scene must reach both Jolt and the balance sensors.
	var area := Area3D.new()
	var area_shape := CollisionShape3D.new()
	var volume := BoxShape3D.new()
	volume.size = Vector3.ONE * 10
	area_shape.shape = volume
	area.add_child(area_shape)
	area.collision_mask = 1 << 30
	area.gravity_space_override = Area3D.SPACE_OVERRIDE_REPLACE
	area.gravity_direction = Vector3(0.15, -1, 0).normalized()
	area.gravity = 6.0
	area.position = actor.position
	root.add_child(area)
	await ticks(8)
	check(
		Puppet.vector(puppet.info.detail.up).dot(-area.gravity_direction) > 0.999,
		"live area gravity"
	)
	area.free()
	await ticks(8)
	check(
		Puppet.vector(puppet.info.detail.up).is_equal_approx(Vector3.UP), "world gravity restored"
	)
	# A supported body can rise without an explicit get_up command, even
	# with the low-amplitude ground reaction enabled.
	reset_rig()
	puppet.profile.getup_delay = 0.75
	puppet.profile.writhe_when_down = true
	puppet.fall()
	var writhing := false
	for i in 360:
		await physics_frame
		if puppet.mode == &"Down" and "body_writhe" in puppet.info.behaviours:
			writhing = true
	check(writhing, "ground reaction")
	check(
		"GettingUp" in modes and puppet.mode == &"Animated" and puppet.info.pelvis_height > 0.75,
		"automatic physical recovery"
	)
	print("Native Puppet: %d checks / %d failures" % [checks, errors])
	quit(1 if errors else 0)
