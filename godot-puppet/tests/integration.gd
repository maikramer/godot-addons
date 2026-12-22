extends SceneTree
const Rig := preload("res://addons/godot_puppet/test_rig.gd")
const Puppet := preload("res://addons/godot_puppet/puppet.gd")
const Profile := preload("res://addons/godot_puppet/profile.gd")
const Part := Puppet.Part
const SideId := Puppet.BodySide

var scene := Node3D.new()
var checks := 0
var errors := 0
var events := []
var shown := 10.0
var platform: StaticBody3D
var rig: Skeleton3D
var p: Puppet


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		printerr("FAIL ", message)


func ticks(count: int) -> void:
	for i in count:
		await physics_frame


func body(parent: Node, shape: Shape3D, pos: Vector3, dynamic := false) -> PhysicsBody3D:
	var obj: PhysicsBody3D = RigidBody3D.new() if dynamic else StaticBody3D.new()
	var collider := CollisionShape3D.new()
	collider.shape = shape
	obj.add_child(collider)
	obj.position = pos
	parent.add_child(obj)
	return obj


func _initialize():
	run.call_deferred()


func run():
	root.add_child(scene)
	var floor_shape := BoxShape3D.new()
	floor_shape.size = Vector3(40, 1, 40)
	platform = body(scene, floor_shape, Vector3.DOWN * 0.5)
	var actor := CharacterBody3D.new()
	scene.add_child(actor)
	rig = Rig.make()
	actor.add_child(rig)
	p = Puppet.new()
	p.motion_root = actor
	p.detailed_state = true
	p.debug_draw = true
	p.observe = true
	p.profile = Profile.new()
	p.profile.getup_delay = -1
	p.profile.impact_event_threshold = 1
	p.mode_changed.connect(func(_prev, now): events.append(str(now)))
	p.tripped.connect(func(side): events.append("trip%d" % side))
	p.body_impact.connect(
		func(_part, _position, _normal, _impulse, _speed): events.append("impact")
	)
	p.getting_up.connect(func(_face_up): events.append("rise"))
	p.root_moved.connect(func(_t): events.append("move"))
	p.failed.connect(func(reason): check(false, reason))
	rig.add_child(p)
	p.modification_processed.connect(func(): shown = rig.get_bone_global_pose(0).origin.y)
	await ticks(25)
	var report := p.inspect_rig()
	check(report.bones.size() == 16 and report.bones[Part.HAND_R] == 13, "inspector validation")
	var hit := p.intersect_ray(Vector3(0, 1.32, -1), Vector3(0, 1.32, 1))
	check(hit.has("part") and hit.part == Part.SPINE_UPPER and hit.point.z < 0, "anatomical ray")
	check(p.intersect_ray(Vector3(3, 0, -1), Vector3(3, 0, 1)).is_empty(), "ray miss")
	check(p.info.feet_down == 2, "standing contacts")
	var physical_mass := 0.0
	for i in 16:
		var rid := p.body_rid(i)
		physical_mass += float(PhysicsServer3D.body_get_param(rid, PhysicsServer3D.BODY_PARAM_MASS))
	check(is_equal_approx(physical_mass, p.info.mass), "native segment masses")
	var spine := p.body_rid(Part.SPINE_UPPER)
	var cast := PhysicsRayQueryParameters3D.create(
		Vector3(0, 1.32, -1), Vector3(0, 1.32, 1), 1 << 30
	)
	check(
		scene.get_world_3d().direct_space_state.intersect_ray(cast).get("rid") == spine,
		"world query finds the same spine"
	)
	check(p._space.rigs[p._id].excluded.has(actor.get_rid()), "controller exception")
	check(p.info.pose.size() == 16 and p.info.mass == 70, "16 bodies, mass")
	check(p.info.obs.size() == 353 and p.info.drive.size() == 16, "observation and drive layout")
	check(p.info.detail.support.size() >= 3, "convex support")
	check(p.info.detail.parts.size() == 16, "debug geometry")
	check(p.info.ticks >= 20, "space advances once per physics tick")
	p.gaze(Vector3(1, 1.5, -1), 0.6)
	p.bump(Part.UPPER_ARM_L, Vector3.RIGHT * 8, Vector3(-1, 1, 0))
	await ticks(4)
	check(p.info.gaze != null and "bump_reaction" in p.info.behaviours, "bump and gaze")
	p.guard(SideId.RIGHT, Vector3.BACK * 6)
	await ticks(3)
	check("guard_recoil" in p.info.behaviours and p.info.trauma == 0, "guard")
	await ticks(55)
	p.contact(
		Part.SPINE_UPPER, Vector3.BACK * 15, Vector3(0.33, 0.90, 0), Puppet.HitKind.SLASH, false
	)
	await ticks(5)
	check(
		(
			not p.busy()
			and p.info.wound != null
			and p.info.wound[0] == Part.HAND_R
			and p.info.trauma > 0
		),
		"partial contact"
	)
	check(
		p.info.weights[Part.FOOT_L] == 0 and p.info.weights[Part.FOOT_R] == 0,
		"stride channels preserved"
	)
	await ticks(60)
	p.hit(Part.SPINE_LOWER, Vector3.BACK * 8, null, Puppet.HitKind.PIERCE)
	await ticks(3)
	check("hit_reaction" in p.info.behaviours, "pierce reaction")
	var rec := "user://puppet_test.jsonl"
	check(p.start_recording(rec) == OK, "recorder opens")
	var residual := PackedVector3Array()
	residual.resize(16)
	residual[Part.HEAD] = Vector3(0, 0.12, 0)
	p.set_action(residual, PackedFloat32Array([1, 1, 1, 1, 1]))
	p.start_behavior("arms_windmill")
	await ticks(4)
	check(
		"policy" in p.info.behaviours and "arms_windmill" in p.info.behaviours,
		"policy and manual behaviour"
	)
	p.stop_behavior("policy")
	p.stop_behavior("arms_windmill")
	p.stop_recording()
	var record: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string(rec).get_slice("\n", 0)
	)
	check(record.obs.size() == 353 and record.drive.size() == 16, "JSONL sample")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(rec))
	await ticks(4)
	check("policy" not in p.info.behaviours, "stopping policy")
	p.trip(SideId.RIGHT, Vector3.FORWARD * 36)
	await ticks(5)
	check("trip1" in events, "trip event")
	p.kill()
	await ticks(190)
	check(p.mode == "Dead" and p.info.com[1] < 0.45, "death settles")
	check(
		shown < 0.55 and rig.get_bone_pose(0).origin.y > 0.90,
		"modifier renders and restores the animation"
	)
	check("impact" in events, "impact")
	p.revive()
	await ticks(150)
	check(
		"rise" in events and "move" in events and p.mode == "Animated", "revive with root alignment"
	)
	check(
		actor.position.length() > 0.01 and rig.position.is_zero_approx(),
		"moves controller, preserves skeleton offset"
	)
	p.release_after = 0.12
	await ticks(45)
	check(
		not p.mounted and not p.body_rid(Part.PELVIS).is_valid() and p._space.rigs.is_empty(),
		"idle teardown"
	)
	p.release_after = 0
	p.activate()
	await ticks(5)
	check(p.mode == "Active" and p.mounted, "remount")
	p.fall()
	await ticks(4)
	check(p.mode == "Falling", "fall")
	p.kill()
	await ticks(120)
	p.get_up()
	await ticks(150)
	check(p.mode == "Animated", "explicit get-up")
	await multi()
	await wall()
	await geometry()
	await airborne()
	print("Godot Puppet: %d checks / %d failures" % [checks, errors])
	quit(1 if errors else 0)


func multi() -> void:
	var other := Rig.make()
	other.position.x = -3
	scene.add_child(other)
	other.set_bone_name(0, "CustomRoot")
	other.set_bone_name(14, "MyLeg")
	var b := Puppet.new()
	b.bone_map[&"CustomRoot"] = &"Hips"
	b.humanoid_map = BoneMap.new()
	b.humanoid_map.profile = SkeletonProfileHumanoid.new()
	b.humanoid_map.set_skeleton_bone_name(&"LeftUpperLeg", &"MyLeg")
	b.profile = Profile.new()
	b.profile.total_mass = 95
	b.start_mounted = false
	other.add_child(b)
	await ticks(3)
	check(not b.mounted, "lazy rig")
	b.push(Vector3.LEFT * 25)
	await ticks(8)
	check(
		b.mounted and b.info.mass == 95 and p.mode == "Animated" and b.mode == "Active",
		"two independent rigs and bone map"
	)
	b.kill()
	await ticks(5)
	check(b.mode == "Dead" and p.mode == "Animated", "command routing")
	b.failed.connect(func(_reason): events.append("isolated"))
	b.start_behavior("does_not_exist")
	await ticks(3)
	check("isolated" in events and p.mounted and not b.mounted, "bad command isolated")
	other.free()
	await ticks(5)
	check(p._space.actors.size() == 1, "despawn")
	var bad := Skeleton3D.new()
	scene.add_child(bad)
	var broken := Puppet.new()
	broken.failed.connect(func(_msg): events.append("invalid"))
	bad.add_child(broken)
	await ticks(5)
	check("invalid" in events and p.mounted, "reject incomplete skeleton in isolation")
	bad.free()


func geometry() -> void:
	p.release()
	p.motion_root.position = Vector3.ZERO
	platform.free()
	var boundary := WorldBoundaryShape3D.new()
	var plane := body(scene, boundary, Vector3.ZERO)
	p.activate()
	await ticks(10)
	check(p.info.feet_down == 2, "plane")
	p.release()
	plane.free()
	var mesh := ConcavePolygonShape3D.new()
	mesh.set_faces(
		PackedVector3Array(
			[
				Vector3(-4, 0, -4),
				Vector3(4, 0, 4),
				Vector3(-4, 0, 4),
				Vector3(4, 0, 4),
				Vector3(-4, 0, -4),
				Vector3(4, 0, -4)
			]
		)
	)
	var ground := body(scene, mesh, Vector3.ZERO)
	p.activate()
	await ticks(12)
	check(p.info.feet_down == 2, "trimesh")
	p.release()
	ground.free()
	var heightmap := HeightMapShape3D.new()
	heightmap.map_width = 8
	heightmap.map_depth = 8
	var heights := PackedFloat32Array()
	heights.resize(64)
	heightmap.map_data = heights
	body(scene, heightmap, Vector3.ZERO)
	var hull := ConvexPolygonShape3D.new()
	hull.points = PackedVector3Array([Vector3.ZERO, Vector3.UP, Vector3.RIGHT, Vector3.BACK])
	var shapes := [hull, SphereShape3D.new(), CapsuleShape3D.new(), CylinderShape3D.new()]
	for i in shapes.size():
		body(scene, shapes[i], Vector3(-3 + i * 1.5, 0.5, 2.5))
	p.activate()
	await ticks(14)
	check(p.info.feet_down == 2, "heightmap")
	var pelvis := p.body_rid(Part.PELVIS)
	check(PhysicsServer3D.body_get_space(pelvis) == scene.get_world_3d().space, "native world")
	var prop_shape := BoxShape3D.new()
	prop_shape.size = Vector3(0.2, 1.6, 1.2)
	var prop: RigidBody3D = body(scene, prop_shape, Vector3(0.55, 0.81, 0), true)
	prop.mass = 30
	p.push(Vector3.RIGHT * 105)
	# Static friction can stop the box again before the end of the interval.
	var peak := 0.0
	var struck := false
	for tick in 35:
		await physics_frame
		peak = maxf(peak, prop.linear_velocity.x)
		for part in [Part.HAND_R, Part.LOWER_ARM_R, Part.UPPER_ARM_R]:
			var state := PhysicsServer3D.body_get_direct_state(p.body_rid(part))
			for contact in state.get_contact_count():
				if state.get_contact_collider(contact) == prop.get_rid():
					struck = struck or state.get_contact_impulse(contact).length() > 0.01
	check(struck and peak > 0.01, "native contact transfers impulse to prop")


func airborne() -> void:
	p.release()
	p.motion_root.position = Vector3(0, 4, 0)
	p.fall()
	await ticks(15)
	check(p.info.detail.free_fall > 0.0, "high fall")
	check("catch_fall" in p.info.behaviours, "catch-fall")
	await ticks(145)
	check(p.mode == "Down" and p.info.com[1] < 0.7, "floor catches fall")
	p.release()
	p.motion_root.position = Vector3.ZERO
	p.profile.partial_only = true
	p.hit(Part.SPINE_UPPER, Vector3.BACK * 45, null, Puppet.HitKind.BLAST)
	await ticks(6)
	check(p.mode == "Animated" and "hit_reaction" in p.info.behaviours, "partial-only blast")


func wall() -> void:
	p.release()
	p.motion_root.global_transform = Transform3D.IDENTITY
	var box := BoxShape3D.new()
	box.size = Vector3(6, 3, 0.4)
	var wall_body := body(scene, box, Vector3(0, 1.5, -0.98))
	p.wall_braced.connect(func(_part, _pos, _normal): events.append("wall_braced"))
	p.step_taken.connect(func(_side, _point): events.append("step_taken"))
	p.gaze(Vector3.FORWARD * 3, 0.1)
	await ticks(18)
	p.push(Vector3.FORWARD * 78)
	var head_z := INF
	var bracing := false
	for i in 150:
		await physics_frame
		head_z = minf(head_z, p.info.detail.parts[Part.HEAD].origin[2])
		bracing = bracing or "wall_brace" in p.info.behaviours
	check(bracing and "wall_braced" in events, "wall brace and signal")
	check(head_z > -0.76, "wall protects skull")
	p.release()
	wall_body.free()
	p.motion_root.global_transform = Transform3D.IDENTITY
	p.push(Vector3.RIGHT * 49)
	await ticks(100)
	check("step_taken" in events, "footstep signal")
