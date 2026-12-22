extends RefCounted
## An articulated body in the character's own World3D. Godot owns integration,
## contact impulses, collision filtering, and all angular/linear constraints.
const LAYER := 1 << 30
const FEET := [12, 15]
const OVERLAPS := [[1, 10], [1, 13], [1, 4], [1, 7], [3, 4], [3, 7], [0, 11], [0, 14], [10, 13]]
var bodies: Array[RID] = []
var joints: Array[RID] = []
var plants: Array[RID] = []
var anchor: RID
var parts: Array
var excluded: Array[RID] = []
var mask: int
var height: float
var fallen := false
var query := PhysicsRayQueryParameters3D.new()


static func vec(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


static func arr(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


static func quat(q: Array) -> Quaternion:
	return Quaternion(q[0], q[1], q[2], q[3]).normalized()


func clear() -> void:
	for list in [plants, joints, bodies]:
		for rid: RID in list:
			if rid.is_valid():
				PhysicsServer3D.free_rid(rid)
		list.clear()
	if anchor.is_valid():
		PhysicsServer3D.free_rid(anchor)
		anchor = RID()
	parts.clear()
	excluded.clear()


func _make_body(p: Dictionary, spec: Dictionary, space: RID) -> RID:
	var size := vec(p.size)
	var shape: Shape3D
	if size.z == 0.0:
		var capsule := CapsuleShape3D.new()
		capsule.radius = size.x
		capsule.height = size.y
		shape = capsule
	else:
		var box := BoxShape3D.new()
		box.size = size
		shape = box
	var center := vec(p.center)
	p.local = Transform3D(Basis(quat(p.orientation)), center)
	p.shape = shape
	if p.hull != null:
		var poly := ConvexPolygonShape3D.new()
		var points := PackedVector3Array()
		for point in p.hull:
			points.append(vec(point))
		poly.points = points
		p.hull = poly
	var b := PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(b, PhysicsServer3D.BODY_MODE_RIGID)
	PhysicsServer3D.body_add_shape(b, shape.get_rid(), p.local)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_MASS, p.mass)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_CENTER_OF_MASS, center)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_FRICTION, spec.friction)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_LINEAR_DAMP, 0.05)
	PhysicsServer3D.body_set_param(b, PhysicsServer3D.BODY_PARAM_ANGULAR_DAMP, 0.3)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_CAN_SLEEP, false)
	PhysicsServer3D.body_set_state(
		b, PhysicsServer3D.BODY_STATE_TRANSFORM, Transform3D(Basis(quat(p.rot)), vec(p.pos))
	)
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, vec(p.velocity))
	PhysicsServer3D.body_set_state(b, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, vec(p.spin))
	PhysicsServer3D.body_set_collision_layer(b, int(spec.layer))
	PhysicsServer3D.body_set_collision_mask(b, mask)
	PhysicsServer3D.body_set_max_contacts_reported(b, 12)
	PhysicsServer3D.body_set_enable_continuous_collision_detection(b, true)
	PhysicsServer3D.body_set_space(b, space)
	for other in excluded:
		PhysicsServer3D.body_add_collision_exception(b, other)
	return b


func _joint(p: Dictionary, b: RID) -> RID:
	if p.parent == null:
		return RID()
	var j := PhysicsServer3D.joint_create()
	var f: Array = p.joint
	PhysicsServer3D.joint_make_generic_6dof(
		j,
		bodies[int(p.parent)],
		Transform3D(Basis(quat(f[0])), vec(p.anchor)),
		b,
		Transform3D(Basis(quat(f[1])), Vector3.ZERO)
	)
	PhysicsServer3D.joint_disable_collisions_between_bodies(j, true)
	for axis in 3:
		PhysicsServer3D.generic_6dof_joint_set_flag(
			j, axis, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_LINEAR_LIMIT, true
		)
		# Godot stores angular stops in the opposite direction to Jolt.
		PhysicsServer3D.generic_6dof_joint_set_param(
			j, axis, PhysicsServer3D.G6DOF_JOINT_ANGULAR_LOWER_LIMIT, -f[3][axis]
		)
		PhysicsServer3D.generic_6dof_joint_set_param(
			j, axis, PhysicsServer3D.G6DOF_JOINT_ANGULAR_UPPER_LIMIT, -f[2][axis]
		)
		PhysicsServer3D.generic_6dof_joint_set_flag(
			j, axis, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_ANGULAR_LIMIT, true
		)
	return j


func build(actor, frame: Dictionary) -> void:
	var spec: Dictionary = frame.rig
	var space: RID = actor.get_world_3d().space
	parts = spec.parts
	height = frame.height
	mask = int(spec.mask)
	if not spec.self_collision:
		mask &= ~LAYER
	actor.exclusions(excluded)
	for p in parts:
		bodies.append(_make_body(p, spec, space))
	for i in bodies.size():
		joints.append(_joint(parts[i], bodies[i]))
	for pair in OVERLAPS:
		PhysicsServer3D.body_add_collision_exception(bodies[pair[0]], bodies[pair[1]])
	excluded.append_array(bodies)
	query.exclude = excluded
	query.collision_mask = mask
	# A world-space rotational spring at each sole, with translation free.
	anchor = PhysicsServer3D.body_create()
	PhysicsServer3D.body_set_mode(anchor, PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_collision_layer(anchor, 0)
	PhysicsServer3D.body_set_collision_mask(anchor, 0)
	PhysicsServer3D.body_set_space(anchor, space)
	for index in FEET:
		var j := PhysicsServer3D.joint_create()
		PhysicsServer3D.joint_make_generic_6dof(
			j, anchor, Transform3D.IDENTITY, bodies[index], Transform3D.IDENTITY
		)
		for axis in 3:
			PhysicsServer3D.generic_6dof_joint_set_flag(
				j, axis, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_LINEAR_LIMIT, false
			)
			PhysicsServer3D.generic_6dof_joint_set_flag(
				j, axis, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_ANGULAR_LIMIT, false
			)
		plants.append(j)


func _drive(j: RID, motor: Array) -> void:
	PhysicsServer3D.generic_6dof_joint_set_angular_target_rotation(j, quat(motor[0]))
	for axis in 3:
		var scale: float = motor[4] if axis == 0 else 1.0
		var active: bool = motor[1] > 0 or motor[2] > 0
		PhysicsServer3D.generic_6dof_joint_set_flag(
			j, axis, PhysicsServer3D.G6DOF_JOINT_FLAG_ENABLE_ANGULAR_SPRING, active
		)
		if active:
			PhysicsServer3D.generic_6dof_joint_set_param(
				j, axis, PhysicsServer3D.G6DOF_JOINT_ANGULAR_SPRING_STIFFNESS, motor[1] * scale
			)
			PhysicsServer3D.generic_6dof_joint_set_param(
				j, axis, PhysicsServer3D.G6DOF_JOINT_ANGULAR_SPRING_DAMPING, motor[2] * sqrt(scale)
			)
			PhysicsServer3D.generic_6dof_joint_set_param(
				j,
				axis,
				PhysicsServer3D.G6DOF_JOINT_ANGULAR_DRIVE_TORQUE_LIMIT,
				maxf(motor[3], motor[5] * 40.0)
			)


func apply(frame: Dictionary) -> void:
	for i in bodies.size():
		var b := bodies[i]
		var p: Dictionary = parts[i]
		if fallen != frame.fallen and p.hull != null:
			var shape: Shape3D = p.hull if frame.fallen else p.shape
			PhysicsServer3D.body_set_shape(b, 0, shape.get_rid())
			PhysicsServer3D.body_set_shape_transform(
				b, 0, Transform3D.IDENTITY if frame.fallen else p.local
			)
		var row: Array = frame.actuation[i]
		PhysicsServer3D.body_apply_central_force(b, vec(row[0]))
		PhysicsServer3D.body_apply_torque(b, vec(row[1]))
		PhysicsServer3D.body_apply_central_impulse(b, vec(row[2]))
		PhysicsServer3D.body_apply_torque_impulse(b, vec(row[3]))
		if row[4] != null:
			_drive(joints[i], row[4])
	fallen = frame.fallen
	for i in plants.size():
		_drive(plants[i], frame.plants[i])


func _probe(world: PhysicsDirectSpaceState3D, start: Vector3, end: Vector3) -> Variant:
	if start.is_equal_approx(end):
		return null
	query.from = start
	query.to = end
	var hit := world.intersect_ray(query)
	if hit.is_empty():
		return null
	return [arr(hit.position), arr(hit.normal), start.distance_to(hit.position)]


# Each body occupies 23 floats followed by 8 floats per external contact.
# The offset addresses this actor in the space's shared buffer (native/sense.hpp).
func sample(actor, request: Dictionary, data: PackedFloat32Array) -> void:
	request.body_offset = data.size()
	var gravity := Vector3.ZERO
	var torso := PackedVector3Array()
	var com := Vector3.ZERO
	var velocity := Vector3.ZERO
	var mass := 0.0
	for i in bodies.size():
		var state := PhysicsServer3D.body_get_direct_state(bodies[i])
		var t := state.transform
		var q := t.basis.get_rotation_quaternion()
		var inverse := state.inverse_inertia_tensor
		var inertia := inverse.inverse() if inverse.determinant() > 0.0 else Basis.IDENTITY
		if i < 3:
			torso.append(t.origin)
		var v_lin := state.linear_velocity
		var spin := state.angular_velocity
		data.append_array(
			PackedFloat32Array(
				[
					t.origin.x,
					t.origin.y,
					t.origin.z,
					q.x,
					q.y,
					q.z,
					q.w,
					v_lin.x,
					v_lin.y,
					v_lin.z,
					spin.x,
					spin.y,
					spin.z,
					inertia.x.x,
					inertia.x.y,
					inertia.x.z,
					inertia.y.x,
					inertia.y.y,
					inertia.y.z,
					inertia.z.x,
					inertia.z.y,
					inertia.z.z,
					0.0
				]
			)
		)
		var count := data.size() - 1
		for k in state.get_contact_count():
			if bodies.has(state.get_contact_collider(k)):
				continue
			var n := state.get_contact_local_normal(k)
			var v := (
				state.get_contact_local_velocity_at_position(k)
				- state.get_contact_collider_velocity_at_position(k)
			)
			var impulse := absf(state.get_contact_impulse(k).dot(n))
			var point := state.get_contact_local_position(k)
			data.append_array(
				PackedFloat32Array(
					[point.x, point.y, point.z, n.x, n.y, n.z, impulse, maxf(-v.dot(n), 0.0)]
				)
			)
			data[count] += 1.0
		mass += parts[i].mass
		com += (t * vec(parts[i].center)) * parts[i].mass
		velocity += state.linear_velocity * parts[i].mass
		if i == 0:
			gravity = state.total_gravity
	com /= mass
	velocity /= mass
	request.impact_time = 0.0
	request.gravity = arr(gravity)
	var world: PhysicsDirectSpaceState3D = actor.get_world_3d().direct_space_state
	var up := -gravity.normalized() if not gravity.is_zero_approx() else Vector3.UP
	var pelvis := torso[0]
	var chest := torso[2]
	var start := pelvis + up * 0.12
	request.ground = _probe(world, start, start - up * 14.0)
	var horizontal := velocity.slide(up)
	var lean := (chest - pelvis).slide(up)
	var direction := (
		horizontal.normalized() if horizontal.length_squared() > 0.09 else lean.normalized()
	)
	if horizontal.length_squared() > 0.09 or lean.length_squared() > 0.01:
		for origin: Vector3 in [chest, torso[1]]:
			var hit = _probe(
				world,
				origin,
				origin + direction * clampf(0.75 + 0.25 * horizontal.length(), 0.75, 1.45)
			)
			if hit and vec(hit[1]).dot(direction) < -0.3 and absf(vec(hit[1]).dot(up)) < 0.65:
				request.wall = hit
				break
	var floor_height := (
		vec(request.ground[0]).dot(up) if request.ground else pelvis.dot(up) - height * 0.5
	)
	var h := maxf(com.dot(up) - floor_height, 0.05)
	var g := maxf(gravity.length(), 0.001)
	var ahead := com + horizontal * sqrt(h / g + horizontal.length_squared() / (4.0 * g * g))
	ahead += up * ((pelvis - ahead).dot(up) + 0.35)
	request.ahead = _probe(world, ahead, ahead - up * height * 1.4)
	if actor.mode == &"Falling":
		start = com - up * 0.24 * height
		var origin := start
		for i in range(1, 5):
			var t := i * 0.12
			var end := start + velocity * t + gravity * 0.5 * t * t
			var hit = _probe(world, origin, end)
			if hit:
				if vec(hit[1]).dot(up) > 0.45 and vec(hit[1]).dot(end - origin) < 0:
					request.impact_time = t - 0.12 + 0.12 * hit[2] / origin.distance_to(end)
					hit[2] = start.distance_to(vec(hit[0]))
					request.landing = hit
				break
			origin = end


func intersect_ray(world: PhysicsDirectSpaceState3D, start: Vector3, end: Vector3) -> Dictionary:
	var skip: Array[RID] = []
	var ray := PhysicsRayQueryParameters3D.create(start, end, LAYER)
	ray.hit_from_inside = true
	while true:
		var hit := world.intersect_ray(ray)
		if hit.is_empty():
			return {}
		var i := bodies.find(hit.rid)
		if i >= 0:
			return {
				"part": i,
				"point": hit.position,
				"normal": hit.normal,
				"distance": start.distance_to(hit.position)
			}
		skip.append(hit.rid)
		ray.exclude = skip
	return {}
