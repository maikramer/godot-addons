@tool
extends Node3D

signal lightning(at: Vector3)
signal thunder(at: Vector3, strength: float)
const DROPS = preload("res://addons/godot_elements/precipitation.gdshader")
var simulated_count := -1
var rain_mesh := MultiMeshInstance3D.new()
var drops := ShaderMaterial.new()
var travel := Vector3.ZERO
var blockers: Array[Vector4] = []
var bolts: Array[Dictionary] = []
var sounds: Array[Dictionary] = []
var flash := 0.
var flash_scale := 1.  ## How much lightning brightens the world. 0 keeps the bolts and drops the flicker.
var timer := 0.
var ground: Callable


func _ready() -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = QuadMesh.new()
	mm.instance_count = 12000
	mm.visible_instance_count = 0
	mm.custom_aabb = AABB(Vector3.ONE * -160., Vector3.ONE * 320.)
	rain_mesh.multimesh = mm
	rain_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	drops.shader = DROPS
	rain_mesh.material_override = drops
	add_child(rain_mesh)


func reset() -> void:
	for bolt in bolts:
		bolt.node.queue_free()
	bolts.clear()
	sounds.clear()
	timer = 0.
	flash = 0.
	travel = Vector3.ZERO


func strike(at: Vector3, observer: Vector3, shape: Dictionary) -> void:
	var mesh := ImmediateMesh.new()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	var dist := observer.distance_to(at)
	var side := (observer - at).cross(Vector3.UP).normalized()
	if side.length_squared() < .1:
		side = Vector3.RIGHT
	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES, mat)
	for channel: Array in shape.channels:
		var points: Array = channel[2]
		var w: Vector3 = side * maxf(.28, dist * .00087) * channel[0]
		mesh.surface_set_color(Color(.66, .75, 1.) * channel[1])
		for j in points.size() - 1:
			var a := Vector3(points[j][0], points[j][1], points[j][2])
			var b := Vector3(points[j + 1][0], points[j + 1][1], points[j + 1][2])
			for p: Vector3 in [a + w, a - w, b + w, b + w, a - w, b - w]:
				mesh.surface_add_vertex(p)
	mesh.surface_end()
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(node)
	node.global_position = at
	bolts.append({"node": node, "mat": mat, "shape": shape, "t": 0.})
	sounds.append(
		{"at": at, "due": timer + dist / 343., "strength": clampf(1. - dist / 10000., .05, 1.)}
	)
	lightning.emit(at)


func advance(
	dt: float,
	cam: Camera3D,
	data: Dictionary,
	wind: Vector2,
	intensity: float,
	quality: int,
	inside: bool
) -> void:
	visible = not inside
	timer += dt
	flash = 0.
	for i in range(bolts.size() - 1, -1, -1):
		var b := bolts[i]
		var power := 0.
		for j in b.shape.times.size():
			var t: float = b.t - b.shape.times[j]
			if t >= 0.:
				power += b.shape.amplitudes[j] * exp(-t / .04343)
		b.t += dt
		b.mat.albedo_color = Color(7., 8., 10.) * power
		flash = maxf(flash, power * flash_scale)
		if b.t > b.shape.times[-1] + .38:
			b.node.queue_free()
			bolts.remove_at(i)
	for i in range(sounds.size() - 1, -1, -1):
		var s := sounds[i]
		if timer >= s.due:
			if not inside:
				thunder.emit(s.at, s.strength)
			sounds.remove_at(i)
	var mm := rain_mesh.multimesh
	mm.visible_instance_count = 0
	if inside or not cam:
		return
	var level := maxf(intensity, data.dust)
	if level <= .0001:
		return
	var anchor := precipitation_anchor(cam)
	var size := (
		clampf(cam.size / 13., 1., 7.) if cam.projection == Camera3D.PROJECTION_ORTHOGONAL else 1.
	)
	rain_mesh.global_position = anchor
	mm.visible_instance_count = int([3800., 7800., 12000.][quality] * sqrt(minf(1., level)))
	if simulated_count >= 0:
		mm.visible_instance_count = simulated_count
	var fall := lerpf(9., 1.24, data.snow_fraction)
	travel += dt * Vector3(wind.x * .42, -fall * (1. - data.dust), wind.y * .42)
	var bounds := PackedVector4Array(blockers.slice(0, 12))
	drops.set_shader_parameter("blocker_count", bounds.size())
	bounds.resize(12)
	drops.set_shader_parameter("blockers", bounds)
	drops.set_shader_parameter("anchor", anchor)
	drops.set_shader_parameter("seconds", timer)
	drops.set_shader_parameter("travel", travel)
	drops.set_shader_parameter("wind", wind)
	drops.set_shader_parameter("snow", data.snow_fraction)
	drops.set_shader_parameter("dust", data.dust)
	drops.set_shader_parameter("scale_factor", size)
	drops.set_shader_parameter("light", .22 + data.sky.daylight * .87 + flash)


func precipitation_anchor(cam: Camera3D) -> Vector3:
	var anchor := cam.global_position
	if cam.projection == Camera3D.PROJECTION_ORTHOGONAL:
		var ray := -cam.global_basis.z
		if ray.y < -.01:
			var h: float = ground.call(anchor) if ground.is_valid() else 0.
			anchor += ray * ((h - anchor.y) / ray.y)
	return anchor
