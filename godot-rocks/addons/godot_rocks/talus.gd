@tool
extends RefCounted
## Loose fragments placed against the mesh foot on dry, unobstructed ground.

const GROUPS := 5
const CHIPS := 4

static var block: ArrayMesh


static func scatter(rock: Node3D, sample_ground: Callable) -> MultiMeshInstance3D:
	var view := MultiMeshInstance3D.new()
	view.name = "Talus"
	view.visibility_range_end = 24.0
	view.visibility_range_end_margin = 2.0
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var stone := rock.get_node("Stone") as MeshInstance3D
	view.material_override = stone.get_active_material(0)
	var poses := placements(stone, sample_ground)
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	if not block:
		block = chipped_block()
	batch.mesh = block
	batch.instance_count = poses.size()
	var local := rock.global_transform.affine_inverse()
	for i in poses.size():
		batch.set_instance_transform(i, local * poses[i])
		var shade := 0.68 + 0.44 * fposmod(poses[i].origin.x * 7.0, 1.0)
		batch.set_instance_color(i, Color(shade, shade, shade))
	view.multimesh = batch
	return view


static func placements(stone: MeshInstance3D, sample_ground: Callable) -> Array[Transform3D]:
	var poses: Array[Transform3D] = []
	var rock := stone.get_parent_node_3d()
	var surface := stone.mesh.generate_triangle_mesh()
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(["talus", rock.name, rock.global_position.snappedf(0.1)])
	var phase := rng.randf() * TAU
	for group in GROUPS:
		var angle := phase + (group + rng.randf_range(-0.34, 0.34)) * TAU / GROUPS
		var out := Vector3(cos(angle), 0, sin(angle))
		# Trace the actual foot of the mesh. The bounding box often spans empty air.
		var hit := surface.intersect_ray(Vector3.UP * 0.14 + out * 2.5, -out)
		if hit.is_empty() or hit.position.dot(out) < 0.1:
			continue
		var size := rng.randf_range(0.115, 0.225)
		for i in CHIPS:
			var r := size if i == 0 else size * rng.randf_range(0.17, 0.56)
			var distance := 0.025 if i == 0 else rng.randf_range(0.85, 2.4) * size
			var offset := out.rotated(Vector3.UP, rng.randf_range(-1.15, 1.15)) * distance
			var at := stone.to_global(hit.position + offset)
			var floor_hit: Dictionary = sample_ground.call(at.x, at.z)
			if floor_hit.is_empty() or floor_hit.has("deck") or floor_hit.has("road_y") or floor_hit.get("depth", 0.0) > 0.0:
				continue
			if absf(floor_hit.ground - rock.global_position.y) > 0.52:
				continue
			at.y = floor_hit.ground
			var spin := Basis(Vector3.UP, angle + rng.randf_range(-1.0, 1.0))
			var tilt := Basis(Vector3.RIGHT, rng.randf_range(-0.48, 0.48))
			var shape := Vector3(1.0, rng.randf_range(0.48, 1.12), rng.randf_range(0.48, 0.87)) * r
			poses.append(Transform3D(spin * tilt * Basis.from_scale(shape), at))
	return poses


static func chipped_block() -> ArrayMesh:
	# A buried heel, an uneven belt and a sheared crown. Duplicate the ridges
	# for flat normals and shade the base without allocating a shadow caster.
	var belt := PackedVector3Array([
		Vector3(-0.98, 0.18, -0.34), Vector3(-0.46, 0.34, -0.93),
		Vector3(0.67, 0.20, -0.71), Vector3(1, 0.11, 0.38),
		Vector3(0.38, 0.36, 0.81), Vector3(-0.79, 0.25, 0.59)])
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_smooth_group(-1)
	for i in belt.size():
		var a := belt[i]
		var b := belt[(i + 1) % belt.size()]
		var c := a * 0.62 + Vector3(-0.12, 0.61 + a.x * 0.16, 0)
		var d := b * 0.62 + Vector3(-0.12, 0.61 + b.x * 0.16, 0)
		var side := (b - a).normalized()
		for p: Vector3 in [Vector3.DOWN, b, a, a, b, c, b, d, c]:
			tool.set_uv(Vector2(side.dot(p), p.y) * 0.26)
			var light := lerpf(0.19, 0.47, smoothstep(-0.05, 0.85, p.y))
			tool.set_color(Color(light, light, light))
			tool.add_vertex(p)
		for p: Vector3 in [c, d, Vector3.UP * 0.88]:
			tool.set_uv(Vector2(p.x, p.z) * 0.26)
			tool.set_color(Color(0.52, 0.52, 0.52))
			tool.add_vertex(p)
	tool.generate_normals()
	tool.generate_tangents()
	return tool.commit()
