@tool
extends RefCounted
## Small mineral pockets on the exposed intersection of the seam and the rock.
## One instanced draw per nearby deposit, with a different habit for iron.

const GROUPS := 7
const OFFSETS := [0.0, -0.051, 0.046, 0.085]
const SHADER := preload("res://addons/godot_rocks/crystal.gdshader")
# Side count, shoulder height, flat tip ratio and habit of each mineral.
const HABITS := {
	"aquamarine": [6, 0.23, 0.34, Vector3(0.92, 1.0, 0.92)],
	"amethyst": [6, 0.17, 0.0, Vector3(1.06, 0.93, 1.06)],
	"topaz": [8, 0.23, 0.68, Vector3(1.17, 0.84, 0.81)],
	"iron_ore": [5, 0.19, 0.48, Vector3(1.48, 0.54, 1.19)],
}

static var shapes: Dictionary[String, ArrayMesh] = {}


static func attach(stone: MeshInstance3D, kind: String, crystal: Node3D = null) -> void:
	if stone.has_node("Inclusions"):
		return
	var seam: Variant = stone.get_instance_shader_parameter("bedding")
	if not seam is Vector4:
		return
	var pigment: Vector4 = stone.get_instance_shader_parameter("lode")
	if pigment.x <= 0.0:
		return
	if not HABITS.has(kind):
		return
	var poses := anchors(stone, seam, kind, crystal)
	if poses.is_empty():
		return
	if not shapes.has(kind):
		shapes[kind] = mineral_mesh(kind)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.use_custom_data = true
	batch.mesh = shapes[kind]
	batch.instance_count = poses.size()
	for i in poses.size():
		batch.set_instance_transform(i, poses[i])
		var root := poses[i].origin
		batch.set_instance_custom_data(i, Color(root.x, root.y, root.z, 1.0))
		var value := 0.66 + 0.34 * fposmod(root.dot(Vector3(7, 13, 23)), 1.0)
		batch.set_instance_color(i, Color(value, value, value))
	var view := MultiMeshInstance3D.new()
	view.name = "Inclusions"
	view.multimesh = batch
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	view.visibility_range_end = 15.0
	view.visibility_range_end_margin = 1.5
	stone.add_child(view)
	view.set_instance_shader_parameter("pigment", Vector3(pigment.x, pigment.y, pigment.z))
	view.set_instance_shader_parameter("exposure", pigment.w)
	view.set_instance_shader_parameter("strike", stone.get_instance_shader_parameter("strike"))


static func anchors(stone: MeshInstance3D, seam: Vector4, kind: String, crystal: Node3D = null) -> Array[Transform3D]:
	var result: Array[Transform3D] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(["inclusions", seam])
	var surface := stone.mesh.generate_triangle_mesh()
	var bounds := stone.get_aabb()
	var axis := Vector3(seam.x, seam.y, seam.z)
	var center := Plane(axis, seam.w).project(bounds.get_center())
	var start := axis.cross(Vector3.UP).normalized().rotated(axis, rng.randf() * TAU)
	var reach := bounds.size.length()
	var root := stone.transform.affine_inverse() * crystal.position if crystal else Vector3.INF
	for i in GROUPS:
		var angle := TAU * (i + rng.randf_range(-0.28, 0.28)) / GROUPS
		var radial := start.rotated(axis, angle)
		var side := radial.cross(axis)
		var size := rng.randf_range(0.18, 0.32)
		for j in OFFSETS.size():
			# Cast every satellite separately so an open joint stays open.
			var along: float = OFFSETS[j]
			var spread := side * along + axis * rng.randf_range(-0.018, 0.018)
			var hit := surface.intersect_ray(center + radial * reach + spread, -radial)
			if hit.is_empty() or hit.position.y < 0.14 or hit.normal.dot(radial) < 0.26:
				continue
			var p: Vector3 = hit.position
			if crystal and p.distance_squared_to(root) < 0.011:
				continue
			var out: Vector3 = hit.normal
			var tilt := (out + side * rng.randf_range(-0.42, 0.42) + Vector3.UP * 0.21).normalized()
			var spin := Basis(Quaternion(Vector3.UP, tilt)) * Basis(Vector3.UP, rng.randf() * TAU)
			var scale := size if j == 0 else size * rng.randf_range(0.38, 0.78)
			var shape: Vector3 = HABITS[kind][3]
			shape.y *= rng.randf_range(0.80, 1.25)
			result.append(Transform3D(spin * Basis.from_scale(shape * scale), p))
	return result


static func mineral_mesh(kind: String) -> ArrayMesh:
	# Closed prisms extend below the sampled surface. Flat normals make every
	# bevel catch the light separately, even on the much shorter iron grains.
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(-1)
	var sides: int = HABITS[kind][0]
	var neck: float = HABITS[kind][1]
	var cap: float = HABITS[kind][2]
	for i in sides:
		var a := Vector2.from_angle(i * TAU / sides)
		var b := Vector2.from_angle(((i + 1) % sides) * TAU / sides)
		var u := Vector3(a.x, 0, a.y) * 0.102
		var v := Vector3(b.x, 0, b.y) * 0.102
		var foot := Vector3.DOWN * 0.105
		var c := u + Vector3.UP * (neck + 0.027 * a.x)
		var d := v + Vector3.UP * (neck + 0.027 * b.x)
		var tip := Vector3(0.014, 0.325, -0.011)
		var light := 0.72 + 0.27 * fposmod(i * 0.618, 1.0)
		tool.set_color(Color(light, light, light))
		for p: Vector3 in [foot, v + foot, u + foot, u + foot, v + foot, c, v + foot, d, c]:
			tool.add_vertex(p)
		if cap > 0.0:
			var e := tip + u * cap
			var f := tip + v * cap
			for p: Vector3 in [c, d, e, d, f, e, e, f, tip]:
				tool.add_vertex(p)
		else:
			for p: Vector3 in [c, d, tip]:
				tool.add_vertex(p)
	tool.generate_normals()
	var finish := ShaderMaterial.new()
	finish.shader = SHADER
	finish.set_shader_parameter("iron", kind == "iron_ore")
	tool.set_material(finish)
	return tool.commit()
