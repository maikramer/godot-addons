@tool
extends RefCounted


# One row per plant, shared by all tiles. Linear colours from the source.
static func rgb(a: Array, w: float) -> Color:
	return Color(a[0], a[1], a[2], w)


static func palette(styles: Array) -> ImageTexture:
	var count := 0
	for style: Dictionary in styles:
		count += style.plants.size()
	var image := Image.create_empty(11, count, false, Image.FORMAT_RGBAF)
	var row := 0
	for s: Dictionary in styles:
		for b: Dictionary in s.plants:
			image.set_pixel(0, row, rgb(b.root_color, b.root_occlusion))
			image.set_pixel(1, row, rgb(b.tip_color, b.translucency))
			image.set_pixel(2, row, rgb(s.dry_color, s.patch_amount))
			image.set_pixel(3, row, rgb(s.ground_color, s.ground_amount))
			image.set_pixel(4, row, Color(b.lean, b.droop, b.twist, b.fold))
			image.set_pixel(5, row, Color(b.stiffness, s.wind_scale, b.leaf_taper, b.specular))
			image.set_pixel(6, row, Color(b.head_length, b.head_width, b.head_shape, b.head_bulge))
			image.set_pixel(7, row, rgb(b.head_color, b.heart))
			image.set_pixel(8, row, rgb(b.heart_color, b.petals))
			image.set_pixel(9, row, Color(b.head_cup, b.head_tiers, s.dry_tips, s.dead_share))
			image.set_pixel(10, row, Color(s.toon_bands, 0, 0, 0))
			row += 1
	return ImageTexture.create_from_image(image)


# X is the side, Y the stem fraction. Z identifies the separate botanical
# head (1), distant tip (2), or one of the two short side leaves (3/4).
static func mesh(rows: int, flower: bool) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	for i in rows + 1:
		var y := float(i) / rows
		# Negative Z encodes the row count for the spike tip in the shader.
		var kind := 2. if rows == 1 else -float(rows)
		vertices.append(Vector3(-1, y, kind))
		vertices.append(Vector3(1, y, kind))
		if i:
			var k := 2 * i
			indices.append_array([k - 2, k, k - 1, k - 1, k, k + 1])
	# Two tapered leaves on the close mesh only. Each uses two triangles
	# and shares the root, palette, wind and footprint of the main blade.
	if rows >= 4:
		for kind: float in [3., 4.]:
			var k := vertices.size()
			vertices.append(Vector3(0, 0, kind))
			vertices.append(Vector3(-1, .42, kind))
			vertices.append(Vector3(1, .42, kind))
			vertices.append(Vector3(0, 1, kind))
			indices.append_array([k, k + 1, k + 2, k + 1, k + 3, k + 2])
	if flower and rows > 1:
		var start := vertices.size()
		var segments := 24 if rows >= 4 else 8
		vertices.append(Vector3(0, 0, 1))
		for i in segments:
			vertices.append(Vector3(float(i) / segments, 1, 1))
			indices.append_array([start, start + i + 1, start + 1 + (i + 1) % segments])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out
