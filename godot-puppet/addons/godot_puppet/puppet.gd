@tool
class_name Puppet3D
extends SkeletonModifier3D
## Add directly below Skeleton3D. Commands use world-space points and impulses (N·s).

signal mode_changed(previous: StringName, current: StringName)
signal getting_up(face_up: bool)
signal root_moved(new_transform: Transform3D)
signal body_impact(part: int, point: Vector3, normal: Vector3, impulse: float, speed: float)
signal step_taken(side: int, point: Vector3)
signal wall_braced(part: int, point: Vector3, normal: Vector3)
signal tripped(side: int)
signal failed(reason: String)
signal sampled(snapshot: Dictionary)

enum Part {
	PELVIS,
	SPINE_LOWER,
	SPINE_UPPER,
	HEAD,
	UPPER_ARM_L,
	LOWER_ARM_L,
	HAND_L,
	UPPER_ARM_R,
	LOWER_ARM_R,
	HAND_R,
	THIGH_L,
	CALF_L,
	FOOT_L,
	THIGH_R,
	CALF_R,
	FOOT_R
}
enum BodySide { LEFT, RIGHT }
enum HitKind { BLUNT, SLASH, PIERCE, BLAST }

const Space := preload("space.gd")
const SkinUpload := preload("skin.gd")
const Profile := preload("profile.gd")
const DebugDraw := preload("debug_draw.gd")

@export var profile: Profile
## Ancestor to reposition during recovery. Defaults to Skeleton3D.
@export var motion_root: Node3D
## Rename bones for matching only. Keys are imported bone names, values are UE or Mixamo names.
@export var bone_map: Dictionary[StringName, StringName] = {}
## Optional import map for SkeletonProfileHumanoid (including custom names).
@export var humanoid_map: BoneMap
@export_tool_button("Validar esqueleto", "Skeleton3D") var validate_rig = _validate_rig
@export var fit_skin := true
@export var start_mounted := true
## Seconds of inactivity before removing physics. Zero keeps the rig mounted.
@export_range(0.0, 60.0) var release_after := 0.0
@export_group("World")
@export var exclude_bodies: Array[PhysicsBody3D] = []
@export_group("Inspection")
@export var debug_draw := false
@export var detailed_state := false
@export var observe := false

var info := {}
var mode: StringName = &"Animated"
var mounted := false
var skin_vertices := 0
var _id: String
var _space: Node
var _inbox := []
var _pose := {}
var _previous := []
var _bone_count := 0
var _idle := 0.0
var _recording: FileAccess
var _debug: MeshInstance3D
var _wanted := false


func _get_configuration_warnings() -> PackedStringArray:
	var warnings := PackedStringArray()
	if not get_parent() is Skeleton3D:
		warnings.append("Puppet3D deve ser filho direto de Skeleton3D.")
	if motion_root and not motion_root.is_ancestor_of(self):
		warnings.append("Motion Root deve ser um antepassado de Puppet3D.")
	return warnings


func _validate_rig() -> void:
	var sk := get_skeleton()
	if not sk:
		push_warning("Selecione um Skeleton3D como pai.")
		return
	var report := inspect_rig()
	if report.has("error"):
		push_warning(report.error)
		return
	print("Puppet3D • ", sk.get_path())
	for i in report.bones.size():
		print("  ", Part.keys()[i], " → ", sk.get_bone_name(int(report.bones[i])))


func inspect_rig() -> Dictionary:
	var sk := get_skeleton()
	if not sk:
		return {"error": "Missing Skeleton3D"}
	return PuppetKernel.new().dispatch(_description(sk), _locals(sk))


func _enter_tree() -> void:
	if Engine.is_editor_hint():
		set_physics_process(false)
		return
	_id = str(get_instance_id())
	_wanted = start_mounted or not _inbox.is_empty()
	process_physics_priority = 900


func _exit_tree() -> void:
	if Engine.is_editor_hint():
		return
	release()
	_space = null
	stop_recording()


func _physics_process(_delta: float) -> void:
	if Engine.is_editor_hint():
		return
	if not active:
		if mounted:
			release()
			_wanted = start_mounted
		return
	var sk := get_skeleton()
	if not sk:
		return
	if mounted and sk.get_bone_count() != _bone_count:
		release()
		failed.emit("Skeleton changed. Rebuild the puppet.")
		return
	if not _wanted:
		_previous = _locals(sk)
		return
	if not is_instance_valid(_space):
		var viewport := get_viewport()
		var key := "_puppet_space_" + str(get_world_3d().space.get_id())
		if not viewport.has_meta(key):
			_space = Space.new()
			_space.name = "PuppetSpace"
			viewport.set_meta(key, _space)
			viewport.add_child.call_deferred(_space)
		else:
			_space = viewport.get_meta(key)
	_space.actors[_id] = self


func _locals(sk: Skeleton3D) -> Array:
	var poses := [sk.global_transform]
	for i in sk.get_bone_count():
		poses.append(sk.get_bone_pose(i))
	return poses


func _description(sk: Skeleton3D) -> Dictionary:
	const HUMANOID := {
		&"LeftUpperLeg": &"thigh_l",
		&"RightUpperLeg": &"thigh_r",
		&"LeftLowerLeg": &"calf_l",
		&"RightLowerLeg": &"calf_r"
	}
	var names := []
	var parents := []
	for i in sk.get_bone_count():
		var bone := sk.get_bone_name(i)
		var mapped := humanoid_map.find_profile_bone_name(bone) if humanoid_map else &""
		if mapped.is_empty():
			mapped = bone
		names.append(bone_map.get(bone, HUMANOID.get(mapped, mapped)))
		parents.append(sk.get_bone_parent(i))
	return {
		"op": "mount",
		"id": _id,
		"names": names,
		"parents": parents,
		"config": profile.settings() if profile else {}
	}


func mount(kernel: PuppetKernel) -> bool:
	var sk := get_skeleton()
	var seed := _previous if _previous.size() == sk.get_bone_count() + 1 else _locals(sk)
	var result := kernel.dispatch(_description(sk), seed)
	_previous = []
	if result.has("error"):
		release()
		failed.emit(result.error)
		return false
	skin_vertices = 0
	if fit_skin:
		var model := sk.get_parent() if sk.get_parent() is Node3D else sk
		for mesh in model.find_children("*", "MeshInstance3D", true, false):
			skin_vertices += SkinUpload.upload(kernel, _id, sk, mesh)
	_bone_count = sk.get_bone_count()
	mounted = true
	return true


func release() -> void:
	if is_instance_valid(_space):
		_space.detach(_id)
	_pose.clear()
	_inbox.clear()
	_previous = []
	mounted = false
	_wanted = false
	_idle = 0.0
	mode = &"Animated"
	info = {}
	if is_instance_valid(_debug):
		_debug.queue_free()
		_debug = null


func mask() -> int:
	return profile.collision_filters if profile else 0xffffffff


func exclusions(out: Array[RID]) -> void:
	var parent := get_parent()
	while parent:
		if parent is PhysicsBody3D:
			out.append(parent.get_rid())
		parent = parent.get_parent()
	for body in exclude_bodies:
		if is_instance_valid(body):
			out.append(body.get_rid())


func center() -> Vector3:
	if info.get("ticks", 0) > 0:
		return vector(info.com)
	return get_skeleton().global_position


func sample(poses: Array) -> Dictionary:
	poses.append_array(_locals(get_skeleton()))
	var commands := _inbox
	_inbox = []
	return {
		"id": _id,
		"commands": commands,
		"detail": debug_draw or detailed_state,
		"observe": observe or _recording != null
	}


static func vector(values: Array) -> Vector3:
	return Vector3(values[0], values[1], values[2])


static func _transform(t: Array) -> Transform3D:
	var q: Array = t[1]
	return Transform3D(
		Basis(Quaternion(q[0], q[1], q[2], q[3]).normalized()).scaled_local(vector(t[2])),
		vector(t[0])
	)


func receive(frame: Dictionary, delta: float) -> void:
	if frame.has("error"):
		release()
		failed.emit(frame.error)
		return
	info = frame
	mode = frame.mode
	_pose.clear()
	for i in frame.pose.size():
		if frame.weights[i] > 0.0 or mode == &"GettingUp":
			var row: Array = frame.pose[i]
			_pose[int(row[0])] = _transform(row[1])
	if _recording:
		_recording.store_line(
			JSON.stringify(
				{
					"t": frame.time,
					"puppet": int(_id),
					"mode": mode,
					"obs": frame.obs,
					"drive": frame.drive
				}
			)
		)
	if debug_draw:
		if not is_instance_valid(_debug):
			_debug = DebugDraw.new()
			add_child(_debug)
		_debug.draw_frame(frame)
	elif is_instance_valid(_debug):
		_debug.queue_free()
		_debug = null
	for e in frame.events:
		match e[0]:
			"mode_changed":
				mode_changed.emit(e[1], e[2])
			"getting_up":
				getting_up.emit(e[1])
			"root_moved":
				var sk := get_skeleton()
				var target := motion_root if is_instance_valid(motion_root) else sk
				var correction := _transform(frame.root) * sk.global_transform.affine_inverse()
				target.global_transform = correction * target.global_transform
				root_moved.emit(target.global_transform)
			"body_impact":
				body_impact.emit(int(e[1]), vector(e[2]), vector(e[3]), e[4], e[5])
			"step_taken":
				step_taken.emit(int(e[1]), vector(e[2]))
			"wall_braced":
				wall_braced.emit(int(e[1]), vector(e[2]), vector(e[3]))
			"tripped":
				tripped.emit(int(e[1]))
		if not mounted:
			return
	sampled.emit(frame)
	_idle = _idle + delta if frame.idle and _inbox.is_empty() and not _recording else 0.0
	if release_after > 0.0 and _idle >= release_after:
		release()


# Skeleton3D restores the unmodified channels after rendering the modifier stack.
func _process_modification_with_delta(_delta: float) -> void:
	var sk := get_skeleton()
	for i in _pose:
		sk.set_bone_pose(i, _pose[i])


## First physical intersection on this rig. Uses the current fall hulls when present.
func intersect_ray(from: Vector3, to: Vector3) -> Dictionary:
	if not mounted or from.is_equal_approx(to):
		return {}
	if not _space.rigs.has(_id):
		return {}
	return _space.rigs[_id].intersect_ray(get_world_3d().direct_space_state, from, to)


## A borrowed body RID. Valid only until release or removal from the scene.
func body_rid(part: Part) -> RID:
	if mounted and _space.rigs.has(_id) and part >= 0 and part < 16:
		return _space.rigs[_id].bodies[part]
	return RID()


func busy() -> bool:
	return mode != &"Animated"


func _queue(op: String, args := {}) -> void:
	args.op = op
	for field in args:
		if args[field] is Vector3:
			var v: Vector3 = args[field]
			args[field] = [v.x, v.y, v.z]
	_inbox.append(args)
	_wanted = true


func activate() -> void:
	_queue("activate")


func fall() -> void:
	_queue("fall")


func kill() -> void:
	_queue("kill")


func revive() -> void:
	_queue("revive")


func get_up() -> void:
	_queue("get_up")


func push(force: Vector3) -> void:
	_queue("push", {"impulse": force})


func impulse(part: Part, force: Vector3, point = null) -> void:
	_queue("impulse", {"part": part, "impulse": force, "point": point})


func hit(part: Part, impulse: Vector3, point = null, kind := HitKind.BLUNT) -> void:
	_queue("hit", {"part": part, "impulse": impulse, "point": point, "kind": kind})


func contact(
	hint: Part, impulse: Vector3, point: Vector3, kind := HitKind.BLUNT, can_stagger := true
) -> void:
	_queue(
		"contact",
		{"part": hint, "impulse": impulse, "point": point, "kind": kind, "can_stagger": can_stagger}
	)


func bump(part: Part, impulse: Vector3, source = null) -> void:
	_queue("bump", {"part": part, "impulse": impulse, "point": source})


func guard(side: BodySide, impulse: Vector3) -> void:
	_queue("guard", {"side": side, "impulse": impulse})


func trip(side: BodySide, impulse: Vector3) -> void:
	_queue("trip", {"side": side, "impulse": impulse})


func gaze(point: Vector3, duration := 1.0) -> void:
	_queue("look", {"point": point, "duration": duration})


func start_behavior(behavior: String, options := {}) -> void:
	var args := {
		"name": behavior,
		"severity": 1.0,
		"duration": 1.2,
		"part": Part.SPINE_UPPER,
		"kind": HitKind.BLUNT,
		"impulse": Vector3.FORWARD,
		"point": Vector3.ZERO
	}
	args.merge(options, true)
	_queue("start", args)


func stop_behavior(behavior: String) -> void:
	_queue("stop", {"name": behavior})


func set_action(
	residual: PackedVector3Array, stiffness: PackedFloat32Array, priority := 15
) -> void:
	if residual.size() != 16 or stiffness.size() != 5:
		push_error("Expected 16 rotations and 5 stiffness values")
		return
	var values := []
	for v in residual:
		values.append([v.x, v.y, v.z])
	_queue("action", {"residual": values, "stiffness": Array(stiffness), "priority": priority})


func start_recording(path: String) -> Error:
	stop_recording()
	_recording = FileAccess.open(path, FileAccess.WRITE)
	if not _recording:
		return FileAccess.get_open_error()
	_wanted = true
	return OK


func stop_recording() -> void:
	if _recording:
		_recording.close()
		_recording = null
