@tool
extends RefCounted
## Decode the offline formation stream into native Godot resources.
## A formation can supply a simplified second mesh or separate convex walls.

const HABITAT := {"AlpineSpur": 1.0 / 7.0, "Slab": 1.0 / 7.0, "Boulder": 0.4, "Mesa": 0.1, "TidalShelf": 0.25}

static func texture(file: FileAccess) -> ImageTexture:
	var image := Image.create_from_data(512, 512, false, Image.FORMAT_RGBA8, file.get_buffer(512 * 512 * 4))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


static func mapped_material(file: FileAccess, profile: String,
		shader: Shader = preload("res://addons/godot_rocks/stone.gdshader")) -> ShaderMaterial:
	var stone := ShaderMaterial.new()
	stone.shader = shader
	stone.set_shader_parameter("mineral", texture(file))
	stone.set_shader_parameter("moss", texture(file))
	stone.set_shader_parameter("relief", texture(file))
	stone.set_shader_parameter("habitat", HABITAT.get(profile, 1.0))
	stone.set_shader_parameter("dry_roughness", 0.88 if profile == "TidalShelf" else 0.96)
	return stone


static func read_mesh(file: FileAccess, finish: Material) -> ArrayMesh:
	var n := file.get_32()
	var indices := file.get_32()
	var mapped := file.get_32() != 0
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = file.get_buffer(n * 12).to_vector3_array()
	arrays[Mesh.ARRAY_NORMAL] = file.get_buffer(n * 12).to_vector3_array()
	var rgb := file.get_buffer(n * 3)
	var colors := PackedColorArray()
	colors.resize(n)
	for i in n:
		colors[i] = Color8(rgb[3 * i], rgb[3 * i + 1], rgb[3 * i + 2])
	arrays[Mesh.ARRAY_COLOR] = colors
	if mapped:
		arrays[Mesh.ARRAY_TEX_UV] = file.get_buffer(n * 8).to_vector2_array()
		arrays[Mesh.ARRAY_TANGENT] = file.get_buffer(n * 16).to_float32_array()
	arrays[Mesh.ARRAY_INDEX] = file.get_buffer(indices * 4).to_int32_array()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, finish)
	return mesh


static func read_columns(file: FileAccess) -> Array[PackedVector3Array]:
	# The column around each fragment must leave the cleft open.
	var columns: Array[PackedVector3Array] = []
	for i in file.get_32():
		var points := file.get_buffer(file.get_32() * 12).to_vector3_array()
		var footprint := PackedVector2Array()
		for j in range(0, points.size(), 2):
			footprint.append(Vector2(points[j].x, points[j].z))
		var column := PackedVector3Array()
		for p in Geometry2D.convex_hull(footprint):
			column.append(Vector3(p.x, points[0].y, p.y))
			column.append(Vector3(p.x, points[1].y, p.y))
		columns.append(column)
	return columns


static func collision(mesh: Mesh, factor: Vector3, columns: Array = []) -> Array[Shape3D]:
	var parts: Array[Shape3D] = []
	var stretch := Transform3D(Basis.from_scale(factor), Vector3.ZERO)
	if columns.is_empty():
		var shape := ConcavePolygonShape3D.new()
		shape.set_faces(stretch * mesh.get_faces())
		parts.append(shape)
	else:
		for column: PackedVector3Array in columns:
			var hull := ConvexPolygonShape3D.new()
			hull.points = stretch * column
			parts.append(hull)
	return parts
