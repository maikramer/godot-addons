@tool
extends RefCounted
## Seeded rock sculpting and mesh LODs, in metres.

## Width, height and depth in metres, how sharp the breaks are, and the tone of the stone.
const STONES := [
	[Vector3(0.31, 0.15, 0.28), 11.0, Color(0.86, 0.84, 0.80)],
	[Vector3(0.33, 0.17, 0.22), 18.0, Color(0.74, 0.76, 0.80)],
	[Vector3(0.23, 0.20, 0.23), 14.0, Color(0.90, 0.82, 0.70)],
	[Vector3(0.27, 0.18, 0.28), 22.0, Color(0.70, 0.70, 0.69)],
	[Vector3(0.35, 0.14, 0.20), 24.0, Color(0.62, 0.66, 0.72)],
	[Vector3(0.33, 0.12, 0.27), 9.0, Color(0.92, 0.89, 0.83)],
	[Vector3(0.28, 0.16, 0.23), 16.0, Color(0.80, 0.72, 0.62)],
	[Vector3(0.26, 0.19, 0.24), 12.0, Color(0.78, 0.80, 0.77)],
]


## A block broken along random planes and worn by water. The soft minimum over the planes rounds
## the edges: the higher the exponent, the fresher the break.
static func pebble(variant: int, finish: Material) -> ArrayMesh:
	var row: Array = STONES[posmod(variant, STONES.size())]
	var ball := sculpt(variant, row[1])
	var points: PackedVector3Array = ball[0]
	var indices: PackedInt32Array = ball[1]
	var noise := FastNoiseLite.new()
	noise.seed = variant + 7
	noise.frequency = 1.7
	var size: Vector3 = row[0]
	for i in points.size():
		var at := points[i]
		at.y = maxf(at.y + 0.14, 0.0) / 0.64
		points[i] = at * size + Vector3.DOWN * 0.03
	return build(points, indices, size.y, row[2], noise, finish)


static func sculpt(variant: int, sharpness: float, divisions := 3, closed_base := false) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(["pebble", variant])
	var planes: Array[Plane] = []
	if closed_base:
		planes.append(Plane(Vector3.DOWN, 0.85))
	for i in 11:
		var way := Vector3(rng.randfn(), rng.randfn(), rng.randfn()).normalized()
		planes.append(Plane(way, rng.randf_range(0.66, 0.95)))
	for way: Vector3 in [Vector3.UP, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		planes.append(Plane((way + Vector3(rng.randfn(), 0, rng.randfn()) * 0.16).normalized(), rng.randf_range(0.82, 0.98)))
	var noise := FastNoiseLite.new()
	noise.seed = variant + 7
	noise.frequency = 1.7
	var ball := icosphere(divisions)
	var points: PackedVector3Array = ball[0]
	var bounds := AABB()
	for i in points.size():
		var way := points[i]
		var sum := 0.0
		for plane in planes:
			sum += pow(maxf(way.dot(plane.normal), 0.0) / plane.d, sharpness)
		points[i] = way * pow(maxf(sum, 1e-6), -1.0 / sharpness) * (1.0 + 0.035 * noise.get_noise_3dv(way))
		bounds = AABB(points[i], Vector3.ZERO) if i == 0 else bounds.expand(points[i])
	for i in points.size():
		points[i] = (points[i] - bounds.get_center()) / bounds.size
	return [points, ball[1]]


static func build(points: PackedVector3Array, indices: PackedInt32Array, height: float,
		tone: Color, noise: FastNoiseLite, finish: Material) -> ArrayMesh:
	var normals := PackedVector3Array()
	normals.resize(points.size())
	for i in range(0, indices.size(), 3):
		var a := points[indices[i]]
		var face := (points[indices[i + 2]] - a).cross(points[indices[i + 1]] - a)
		for k in 3:
			normals[indices[i + k]] += face
	var colors := PackedColorArray()
	for i in points.size():
		normals[i] = normals[i].normalized() if normals[i].length_squared() > 1e-16 else Vector3.DOWN
		# Soil keeps the foot of the stone dark.
		var shade := lerpf(0.52, 1.0, smoothstep(-0.03, height * 0.5, points[i].y))
		shade *= 1.0 + 0.10 * noise.get_noise_3dv(points[i] * 22.0)
		colors.append(Color(tone.r * shade, tone.g * shade, tone.b * shade))
	return finished(points, normals, colors, PackedVector2Array(), indices, finish)


static func finished(points: PackedVector3Array, normals: PackedVector3Array, colors: PackedColorArray,
		uvs: PackedVector2Array, indices: PackedInt32Array, finish: Material) -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var tool := SurfaceTool.new()
	if uvs:
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		tool.create_from_arrays(arrays)
		tool.generate_tangents()
		arrays = tool.commit_to_arrays()
	var source := ImporterMesh.new()
	source.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, finish)
	source.generate_lods(25.0, 60.0, [])
	return source.get_mesh()


static func icosphere(times: int) -> Array:
	var t := (1.0 + sqrt(5.0)) / 2.0
	var points := PackedVector3Array()
	for p: Vector3 in [Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0), Vector3(0, -1, t), Vector3(0, 1, t),
			Vector3(0, -1, -t), Vector3(0, 1, -t), Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]:
		points.append(p.normalized())
	# Clockwise fronts, as Godot wants them.
	var faces := PackedInt32Array([0, 5, 11, 0, 1, 5, 0, 7, 1, 0, 10, 7, 0, 11, 10, 1, 9, 5, 5, 4, 11, 11, 2, 10, 10, 6, 7, 7, 8, 1,
		3, 4, 9, 3, 2, 4, 3, 6, 2, 3, 8, 6, 3, 9, 8, 4, 5, 9, 2, 11, 4, 6, 10, 2, 8, 7, 6, 9, 1, 8])
	for step in times:
		var halves := {}
		var next := PackedInt32Array()
		for i in range(0, faces.size(), 3):
			var mid := []
			for k in 3:
				var a := faces[i + k]
				var b := faces[i + (k + 1) % 3]
				var key := Vector2i(mini(a, b), maxi(a, b))
				if not halves.has(key):
					halves[key] = points.size()
					points.append(((points[a] + points[b]) * 0.5).normalized())
				mid.append(halves[key])
			next.append_array([faces[i], mid[0], mid[2], faces[i + 1], mid[1], mid[0], faces[i + 2], mid[2], mid[1], mid[0], mid[1], mid[2]])
		faces = next
	return [points, faces]
