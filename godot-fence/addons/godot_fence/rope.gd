extends Node
## Near the observer each rope is a chain of point masses with fixed ends.
## Upload only displacements. The tube, UVs and junctions stay on the GPU.

const Materials = preload("materials.gd")
const STEPS := 8
const DT := 1.0 / 60.0
static var kernel: RefCounted
var reference := PackedVector3Array()
var current := PackedVector3Array()
var previous := PackedVector3Array()
var lengths := PackedFloat32Array()
var offsets: Image
var texture: ImageTexture
var mat: ShaderMaterial
var target_mesh: ArrayMesh
var surface: int
var elapsed := 0.0
var weight := 0.0
var wait := randf() * 0.25
var bounds := AABB()


func setup(lines: Array, mesh: ArrayMesh, slot: int) -> void:
	for line: Array in lines:
		var a := Vector3(line[0][0], line[0][1], line[0][2])
		var b := Vector3(line[1][0], line[1][1], line[1][2])
		if reference.is_empty():
			bounds.position = a
		bounds = bounds.expand(a).expand(b)
		for i in STEPS + 1:
			var t := float(i) / STEPS
			var p := a.lerp(b, t) - Vector3.UP * float(line[2]) * sin(t * PI)
			lengths.append(p.distance_to(reference[-1]) if i else 0.0)
			reference.append(p)
	current = reference.duplicate()
	previous = current.duplicate()
	offsets = Image.create_empty(STEPS+1, lines.size(), false, Image.FORMAT_RGBAF)
	texture = ImageTexture.create_from_image(offsets)
	target_mesh = mesh
	surface = slot
	mat = mesh.surface_get_material(slot).duplicate()
	mat.set_shader_parameter("offsets", texture)


func _physics_process(delta: float) -> void:
	if weight == 0.0:
		wait -= delta
		if wait > 0.0:
			return
		wait = 0.25  # A rope at rest only looks for the camera now and then.
	var fence: Node3D = get_parent()
	var camera := get_viewport().get_camera_3d()
	if not camera or not fence.is_visible_in_tree():
		return
	var local := fence.to_local(camera.global_position)
	var distance := local.distance_to(local.clamp(bounds.position, bounds.end))
	if distance >= 22.0 and weight == 0.0:
		return
	var was_active := weight > 0
	weight = move_toward(weight, 1.0 - smoothstep(14.0, 22.0, distance), delta*3)
	if not was_active and weight > 0:
		target_mesh.surface_set_material(surface, mat)
	elif was_active and weight <= 0:
		target_mesh.surface_set_material(surface, Materials.get_set("rope_hemp"))
		current = reference.duplicate()
		previous = current.duplicate()
		return
	var wind := fence.global_basis.inverse() * Vector3(Materials.wind.x, 0, Materials.wind.y)
	var actor := fence.to_local(Materials.actor)
	elapsed = minf(elapsed + delta, DT * 3)
	while elapsed >= DT:
		solve(wind, actor)
		elapsed -= DT
	var moved := PackedFloat32Array()
	moved.resize(current.size() * 4)
	for i in current.size():
		var v := current[i] - reference[i]
		moved[i * 4] = v.x
		moved[i * 4 + 1] = v.y
		moved[i * 4 + 2] = v.z
		moved[i * 4 + 3] = 1.0
	offsets.set_data(STEPS + 1, current.size() / (STEPS + 1), false, Image.FORMAT_RGBAF, moved.to_byte_array())
	texture.update(offsets)
	mat.set_shader_parameter("near_weight", weight)
	mat.set_shader_parameter("wind", Materials.wind)
	mat.set_shader_parameter("actor", Materials.actor)


func solve(wind: Vector3, actor: Vector3) -> void:
	if not kernel:
		kernel = ClassDB.instantiate("FenceKernel")
	var next: Array = kernel.relax(current, previous, lengths, STEPS, wind, actor, Time.get_ticks_msec() * 0.003)
	current = next[0]
	previous = next[1]
