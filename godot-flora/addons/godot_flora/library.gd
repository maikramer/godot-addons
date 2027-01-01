@tool
extends RefCounted
class_name FloraLibrary

const SHADER = preload("res://addons/godot_flora/flora.gdshader")
const BASE = "res://addons/godot_flora/"
var kernel := FloraKernel.new()
var weather := Image.create_empty(32, 1, false, Image.FORMAT_RGBAF)
var climate := ImageTexture.create_from_image(weather)
var veins: Texture2D
var time := 0.
var snow := 0.
var gust := Vector4.ZERO
var gust_speed := 0.
var elevation := 10.
var atlas_size := 64


class Build:
	var id: int
	var query: Dictionary
	var result: Dictionary
	var atlas_size: int
	var elevation: float

	func run() -> void:
		var k := FloraKernel.new()
		result = k.generate(query)
		if query.op == "pool" and not result.has("error") and atlas_size > 0:
			result.atlas = k.impostor(result.surfaces.slice(4, 7), atlas_size, elevation)


func submit(q: Dictionary) -> Build:
	var job := Build.new()
	job.query = q.duplicate(true)
	job.atlas_size = atlas_size
	job.elevation = elevation
	job.id = WorkerThreadPool.add_task(job.run, false, "Flora · " + q.get("preset", "pool"))
	return job


static func seasons(year: float) -> Color:
	var t := fposmod(year, 1.)
	if t < .07:
		return Color(
			0.,
			1. - clampf((t - .02) / .05, 0., 1.),
			0.,
			clampf(minf(t / .015, (.07 - t) / .04), 0., 1.)
		)
	return Color(
		clampf((t - .55) / .2, 0., 1.),
		clampf((t - .7) / .2, 0., 1.),
		clampf((t - .88) / .04, 0., 1.) * clampf((1. - t) / .02, 0., 1.),
		0.
	)


func weather_step(
	dt: float,
	year: float,
	wind: Vector2,
	rain: float,
	cover: float,
	push: Array,
	see: Vector4,
	fade := Vector3(.35, .6, .9)
) -> void:
	time += dt
	var season := seasons(year)
	var target := season.b if cover < 0. else cover
	snow = target + (snow - target) * exp(-dt / (4. if target > snow else 14.))
	season.b = snow
	weather.set_pixel(0, 0, season)
	weather.set_pixel(1, 0, Color(rain, 0., minf(push.size(), 24.), 0.))
	var dir := wind.normalized() if wind.length_squared() > 0. else Vector2.RIGHT
	weather.set_pixel(2, 0, Color(dir.x, dir.y, wind.length(), time))
	gust.x += dir.x * dt * gust_speed
	gust.y += dir.y * dt * gust_speed
	weather.set_pixel(3, 0, Color(gust.x, gust.y, gust.z, gust.w))
	weather.set_pixel(4, 0, Color(see.x, see.y, see.z, see.w))
	weather.set_pixel(5, 0, Color(fade.x, fade.y, fade.z, 0))
	for i in mini(24, push.size()):
		var p: Vector4 = push[i]
		weather.set_pixel(6 + i, 0, Color(p.x, p.y, p.z, p.w))
	climate.update(weather)


static func vec(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


static func rgb(a: Variant) -> Color:
	if a == null:
		return Color.WHITE
	return Color(a[0], a[1], a[2])


static func texture(bytes: PackedByteArray, w: int, h: int, format: Image.Format) -> ImageTexture:
	return ImageTexture.create_from_image(Image.create_from_data(w, h, false, format, bytes))


static func set_picked(mat: ShaderMaterial, keys: Array) -> void:
	mat.set_shader_parameter("picked_count", keys.size())
	if keys.is_empty():
		return
	var data := PackedByteArray()
	var rows := ceili(keys.size() / 256.)
	data.resize(1024 * rows)
	for i in keys.size():
		data.encode_u32(i * 4, keys[i])
	mat.set_shader_parameter("picked", texture(data, 256, rows, Image.FORMAT_RF))


func material(r: Dictionary, part: int, instanced: bool) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER
	var params := {
		"part": part,
		"height": r.height,
		"weather": climate,
		"instanced": instanced,
		"style": ["Natural", "Painterly", "Toon"].find(r.style),
		"deciduous": r.autumn != null,
		"needles": part == 1 and r.get("needle_spray", r.bark in ["Pine", "KnottedPine", "Metasequoia"]),
		"undergrowth": r.under,
		"bark_width": Vector2(r.smooth, r.fissured),
		"response":
		Vector4(r.wind.sway, r.wind.flutter, r.wind.sway_frequency, r.wind.flutter_frequency),
		"shading":
		Vector4(r.shading.translucency, r.shading.roughness, r.shading.underside, r.shading.veins)
	}
	for key in ["wood", "leaf", "fruit", "autumn", "bloom", "transmission"]:
		params[key] = rgb(r[key])
	var scan: Variant = r.bark if part == 0 else r.scan
	if scan != null and part < 2:
		var path := BASE + ("bark/" if part == 0 else "leaves/") + String(scan).to_snake_case()
		params.scanned = true
		params.scan_color = load(path + "_color.jpg")
		params.scan_normal = load(path + "_normal.jpg")
	if r.veins and part == 1:
		if not veins:
			var d := kernel.generate({"op": "veins"})
			veins = texture(d.pixels, 256, 256, Image.FORMAT_R8)
		params.veined = true
		params.veins = veins
	if part == 4:
		var layers: int = r.atlas.get("layers", 2)
		params.atlas_rows = float(layers)
		params.atlas = texture(r.atlas.pixels, atlas_size * 8, atlas_size * layers, Image.FORMAT_RGBA8)
		params.atlas_span = r.atlas.span
		params.atlas_y = r.atlas.center
	if r.has("state"):
		params.growing = true
		params.growth_table = r.growth_table
	for key in params:
		m.set_shader_parameter(key, params[key])
	return m


## Adapt distance to apparent size. A full-height tree at the default FOV
## keeps the configured distances. Zooming in restores detail on smaller trees.
static func lod_factor(camera: Camera3D) -> float:
	if camera.projection != Camera3D.PROJECTION_PERSPECTIVE:
		return 0.
	return camera.get_camera_projection().y.y / 16.


static func imesh() -> Array:
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = PackedVector3Array(
		[Vector3(-.5, -.5, 0), Vector3(.5, -.5, 0), Vector3(.5, .5, 0), Vector3(-.5, .5, 0)]
	)
	data[Mesh.ARRAY_NORMAL] = PackedVector3Array(
		[Vector3.BACK, Vector3.BACK, Vector3.BACK, Vector3.BACK]
	)
	data[Mesh.ARRAY_TEX_UV] = PackedVector2Array(
		[Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2.ZERO]
	)
	data[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 2, 1, 0, 3, 2])
	return data


static func append(mesh: ArrayMesh, arrays: Array, m: ShaderMaterial) -> void:
	var flags := 0
	for j in 4:
		if arrays[Mesh.ARRAY_CUSTOM0 + j] != null:
			flags |= Mesh.ARRAY_CUSTOM_RGBA_FLOAT << (Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT + j * 3)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	mesh.surface_set_material(mesh.get_surface_count() - 1, m)


func finish(r: Dictionary, instanced := false) -> Dictionary:
	if r.has("error"):
		push_error(r.error)
		return {}
	if r.has("state"):
		r.growth_table = texture(r.state, 256, r.state.size() / 4096, Image.FORMAT_RGBAF)
	r.meshes = []
	# A dormant stand needs only bark. Build once per variant, not per tree,
	# and keep the full mesh for the first spring blossoms.
	r.bare_meshes = []
	var deciduous := instanced and r.autumn != null and r.surfaces[1] != null
	r.materials = {}
	for lod in 3:
		var mesh := ArrayMesh.new()
		var bare := ArrayMesh.new() if deciduous else null
		for part in 4:
			var arrays: Variant = r.surfaces[4 * lod + part]
			if arrays == null:
				continue
			if not r.materials.has(part):
				r.materials[part] = material(r, part, instanced)
			append(mesh, arrays, r.materials[part])
			if bare and part in [0, 3]:
				append(bare, arrays, r.materials[part])
		if mesh.get_surface_count() > 0:
			r.meshes.append(mesh)
			if bare:
				r.bare_meshes.append(bare if bare.get_surface_count() else mesh)
	# Use all three axes so a broad, low tree still gets a detailed crown.
	r.extent = r.meshes[0].get_aabb().get_longest_axis_size() if not r.meshes.is_empty() else 0.
	if r.has("atlas") and r.atlas.has("pixels"):
		var quad := ArrayMesh.new()
		r.materials[4] = material(r, 4, instanced)
		append(quad, imesh(), r.materials[4])
		var a: float = r.atlas.span
		quad.custom_aabb = AABB(Vector3(-a, -a, -a), Vector3.ONE * a * 2.)
		r.meshes.append(quad)
		r.erase("atlas")
	r.erase("surfaces")
	return r


func build(q: Dictionary, instanced := false) -> Dictionary:
	var job := Build.new()
	job.query = q
	job.atlas_size = atlas_size
	job.elevation = elevation
	job.run()
	return finish(job.result, instanced)


func advance(tree: Dictionary, q: Dictionary, age: float) -> void:
	var request := q.duplicate()
	request.op = "state"
	request.age = age
	var bytes: PackedByteArray = kernel.generate(request).state
	tree.growth_table.update(
		Image.create_from_data(256, bytes.size() / 4096, false, Image.FORMAT_RGBAF, bytes)
	)
