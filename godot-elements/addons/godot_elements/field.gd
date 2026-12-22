extends RefCounted
class_name ElementsField
## One metre-frame square heightfield. Updates are batched, readback is explicit.
const Device = preload("compute.gd")
const BEDS = {
	"rock": 1,
	"sand": 1,
	"water": 1,
	"flux": 4,
	"vel": 2,
	"silt": 1,
	"move": 2,
	"map": 2,
	"h": 4,
	"ha": 4,
	"hb": 4,
	"slope": 2,
	"flow": 4,
	"snow": 4,
	"drift": 4,
	"wet": 1,
	"shelter": 2,
	"cover": 4,
	"cap": 1,
	"qx": 1,
	"qz": 1,
	"height_rb": 2,
	"depth_rb": 1,
	"vel_rb": 2,
	"cover_rb": 4
}
const BRUSHES = ["raise", "lower", "smooth", "flatten", "noise"]
const PRESETS = {
	"Hills": [600., 120., .2, 0.], "Mountains": [1500., 900., .7, 0.], "Dunes": [300., 40., 0., 4.]
}
const PERSIST = ["rock", "sand", "water", "flux", "vel", "silt", "snow", "wet"]
const PACK = ["grid", "rock", "sand", "water", "h", "height_rb", "bounds"]
const SNOW = ["climate", "snow", "drift", "wet", "shelter", "h", "water", "cover"]
var gpu := Device.new()
var size: int
var cell: float
var origin: Vector2
var dims: Vector3i
var grid: Array
var heights := PackedFloat32Array()
var flow := PackedFloat32Array()
var cover := PackedFloat32Array()
var water := PackedFloat32Array()
var sources: Array = []
var roofs: Array = []
var routes: Array = []
var closed := true
var erosion := false
var thermal := false
var dust := true
var melting := true
var rain_to_water := true
var timestamp := 0
var image_size := Vector2i.ZERO


func open(n := 128, step := 1., center := Vector2.ZERO) -> bool:
	if n < 32 or n % 32 != 0 or n > 1024 or step <= 0. or gpu.rd or not gpu.open():
		return false
	size = n
	cell = step
	dims = Vector3i(n, n, 1)
	origin = center - Vector2.ONE * cell * n * .5
	grid = [[origin.x, origin.y, cell], Vector4i(n, n, 0, 0)]
	gpu.uniform("grid", terrain_params())
	for key in BEDS:
		gpu.buffer(key, n * n * BEDS[key])
	gpu.buffer("bounds", n * n / 256)
	gpu.buffer("sources", 64 * 4)
	gpu.buffer("roofs", 64 * 20)
	return true


func terrain_params() -> Array:
	return grid + [[0, 1, 1]]


func land(op: String, args: Dictionary) -> Dictionary:
	args.domain = "land"
	args.op = op
	return gpu.kernel.request(args)


func generate(preset: String, seed_value := 1, base := 0., scale := 1.) -> void:
	var p: Array = PRESETS.get(preset, [cell, 0., 0., 0.])
	var feature := maxf(cell, p[0] * scale)
	var octaves := clampi(1 + int(floor(log(maxf(1., feature / (2. * cell))) / log(2.))), 1, 8)
	gpu.uniform(
		"gen",
		[
			Vector4i(size, size, octaves, ((seed_value & 4095) * 2654435761) & 4095),
			[cell, feature, p[1] * scale, p[2]],
			[base, p[3]],
			[.33, .21, .71, .5],
			[2, 2.39996]
		]
	)
	gpu.dispatch("terrain_generate", ["gen", "rock", "sand"], dims)
	pack_bed()
	refresh()


func import_heightmap(map: Image, low := 0., high := 1.) -> bool:
	if map == null or map.is_empty() or map.is_compressed():
		return false
	var source := Image.create_from_data(
		map.get_width(), map.get_height(), map.has_mipmaps(), map.get_format(), map.get_data()
	)
	source.clear_mipmaps()
	source.convert(Image.FORMAT_RF)
	if source.get_size() != image_size:
		if image_size != Vector2i.ZERO:
			gpu.finish()
			gpu.drop("source")
		image_size = source.get_size()
		gpu.texture(
			"source",
			Vector3i(image_size.x, image_size.y, 1),
			RenderingDevice.DATA_FORMAT_R32_SFLOAT,
			RenderingDevice.TEXTURE_TYPE_2D,
			source.get_data()
		)
	else:
		gpu.rd.texture_update(gpu.buffers.source, 0, source.get_data())
	gpu.uniform("range", [Vector4i(size, size, 0, 0), [low, high]])
	gpu.dispatch("terrain_heightmap", ["range", "rock", "sand", "source"], dims)
	pack_bed()
	refresh()
	return not gpu.failed


func pack_bed() -> void:
	gpu.dispatch("terrain_pack", PACK, dims)
	gpu.dispatch("flow_pack", ["grid", "vel", "silt", "water", "flow"], dims)


func sculpt(
	at: Vector2,
	radius: float,
	brush: String,
	amount: float,
	target := 1.,
	hardness := .3,
	seed_value := 1.
) -> bool:
	if radius <= 0. or brush not in BRUSHES or (brush == "noise" and target <= 0.):
		return false
	gpu.finish()
	gpu.uniform(
		"brush",
		(
			grid
			+ [
				[at.x, at.y, radius, clampf(hardness, 0., .999)],
				[BRUSHES.find(brush), amount, target, seed_value]
			]
		)
	)
	gpu.dispatch("terrain_sculpt", ["brush", "rock", "h"], dims)
	pack_bed()
	refresh()
	return true


func set_paths(lines: Array) -> bool:
	if not land("paths", {"routes": lines}).get("ok", false):
		return false
	routes = lines.duplicate(true)
	return true


func add_roof(center: Vector3, extent: Vector3, rotation := Basis.IDENTITY) -> void:
	var r := rotation.orthonormalized()
	if roofs.size() >= 64:
		return
	roofs.append(
		[
			[r.x.x, r.x.y, r.x.z],
			[r.y.x, r.y.y, r.y.z],
			[r.z.x, r.z.y, r.z.z],
			[center.x, center.y, center.z],
			[extent.x, extent.y, extent.z]
		]
	)


func fill_to(level: float) -> void:
	var values := PackedFloat32Array()
	values.resize(size * size)
	for i in values.size():
		values[i] = maxf(level - heights[2 * i], 0.)
	gpu.write("water", values.to_byte_array())
	pack_bed()
	refresh()


func advance(
	seconds: float,
	weather: Dictionary,
	climate_seconds := -1.,
	seed_cover := Vector2(-1., 0.),
	batch := false
) -> void:
	gpu.finish()
	var wind_speed: float = weather.get("wind_speed_ms", 0.)
	var wind: Array = weather.get("wind_direction", [1., 0.])
	var wet: float = weather.get("precipitation_mm_h", 0.)
	var temp: float = weather.get("temperature_c", 14.)
	var possible := float(weather.get("snow_possible", true))
	var humidity: float = weather.get("relative_humidity", .5)
	var daylight: float = weather.get("sky", {}).get("daylight", .7)
	var elapsed := clampf(seconds if climate_seconds < 0. else climate_seconds, 0., 3600.)
	var substeps := clampi(ceili(seconds / minf(.05, cell / 16.)), 1, 128)
	var dt := clampf(seconds / substeps, 0., minf(.05, cell / 16.))
	var count := mini(64, sources.size())
	var boxes: Array = []
	for box in roofs:
		boxes.append_array(box)
	gpu.write("roofs", gpu.pack(boxes))
	gpu.write("sources", gpu.pack(sources.slice(0, count)))
	var rainfall := wet * .001 * elapsed / 3600. / substeps if rain_to_water else 0.
	gpu.uniform(
		"hydro",
		(
			grid
			+ [
				[dt, .03, 2., .0001],
				[rainfall, 0., 0., temp],
				[-.0065, cell / maxf(dt, .001) * .5, 0., possible],
				Vector4i(int(closed), int(erosion), count, roofs.size()),
				[1., .01, 1. - exp(-dt * .3), 1. - exp(-dt * .6)],
				[tan(deg_to_rad(34.)), tan(deg_to_rad(44.)), .15],
				[0., 1.]
			]
		)
	)
	gpu.dispatch("source_map_build", ["hydro", "rock", "sand", "sources", "roofs", "map"], dims)
	var hydro = ["hydro", "rock", "sand", "water", "map", "flux", "vel", "silt", "move"]
	for i in substeps:
		if dt > 0.:
			gpu.dispatch("flux_step", hydro, dims)
			gpu.dispatch("depth_erode", hydro, dims)
	var blowing := dust and wind_speed > 8. and dt > 0.
	if blowing:
		var keys = ["dust", "rock", "sand", "cap", "qx", "qz"]
		gpu.uniform(
			"dust", grid + [[wind[0], wind[1], wind_speed, float(closed)], [2e-6, 8.], [10., dt]]
		)
		for i in substeps:
			gpu.dispatch("aeolian_capacity", keys, dims)
			gpu.dispatch("aeolian_flux", keys, Vector3i(2 * size, 1, 1))
			gpu.dispatch("aeolian_move", keys, dims)
	if (thermal or blowing) and dt > 0.:
		var keys = ["hydro", "rock", "sand", "ha", "hb", "slope"]
		for j in 2:
			gpu.dispatch("thermal_flux", keys, dims)
			gpu.dispatch("thermal_apply", keys, dims)
	pack_bed()
	var steps := clampi(ceili(elapsed / 30.), 1, 120)
	var wx: float = -wind[0] * wind_speed
	var wz: float = -wind[1] * wind_speed
	gpu.uniform(
		"climate",
		(
			grid
			+ [
				[elapsed / steps, wet, temp, -.0065],
				[0., 0., wind_speed, elapsed],
				[100., 300., 72., 4.],
				[deg_to_rad(35.), deg_to_rad(55.), 5., 3.7e-8],
				wind,
				[.5, .05, humidity, daylight],
				[wind_speed, possible],
				[wx, wz, 0., 7.],
				[wx, wz, 0., 1.25],
				Vector4i(roofs.size(), 0, 1, 0),
				[seed_cover.x, seed_cover.x * .1, seed_cover.y]
			]
		)
	)
	gpu.dispatch("shelter_mask", ["climate", "roofs", "h", "shelter"], dims)
	if seed_cover.x >= 0.:
		gpu.dispatch("cover_seed", SNOW, dims)
	if melting and elapsed > 0.:
		for i in steps:
			gpu.dispatch("snow_source", SNOW, dims)
			if wind_speed > 5.:
				gpu.dispatch("snow_drift_flux", SNOW, dims)
				gpu.dispatch("snow_drift_apply", SNOW, dims)
			gpu.dispatch("snow_diffuse_a", SNOW, dims)
			gpu.dispatch("snow_diffuse_b", SNOW, dims)
		gpu.dispatch("wetness_update", SNOW, dims)
	gpu.dispatch("cover_pack", SNOW, dims)
	pack_bed()
	if not batch:
		gpu.submit()


func refresh() -> void:
	if gpu.pending:
		gpu.finish()
	gpu.dispatch("terrain_readback", PACK, dims)
	gpu.dispatch("terrain_minmax", PACK, Vector3i(size / 2, size / 2, 1))
	var live := gpu.buffers.has("hydro")
	if live:
		var keys = ["hydro", "water", "vel", "depth_rb", "vel_rb"]
		gpu.dispatch("downsample_depth", keys, dims)
		gpu.dispatch("downsample_velocity", keys, dims)
		gpu.dispatch("cover_readback", ["climate", "cover", "cover_rb"], dims)
	var n := size * size
	var parts := {"height_rb": n * 2}
	parts["depth_rb" if live else "water"] = n
	parts["cover_rb" if live else "cover"] = 4 * n
	parts["flow"] = 4 * n
	var packed := gpu.gather("field_readback", parts)
	heights = packed.slice(0, 8 * n).to_float32_array()
	water = packed.slice(8 * n, 12 * n).to_float32_array()
	cover = packed.slice(12 * n, 28 * n).to_float32_array()
	flow = packed.slice(28 * n).to_float32_array()
	gpu.kernel.update_grid(size, cell, origin, heights, cover)
	timestamp = Time.get_ticks_usec()


func sample(layer: PackedFloat32Array, point: Vector2, stride := 1, lane := 0) -> float:
	var p := ((point - origin) / cell - Vector2.ONE * .5).clamp(
		Vector2.ZERO, Vector2.ONE * (size - 1)
	)
	var x := int(p.x)
	var z := int(p.y)
	var a := (z * size + x) * stride + lane
	var b := a + (stride if x < size - 1 else 0)
	var r := stride * size if z < size - 1 else 0
	return lerpf(
		lerpf(layer[a], layer[b], p.x - x), lerpf(layer[a + r], layer[b + r], p.x - x), p.y - z
	)


func query(p: Vector2, half := Vector2(.14, .06), load_n := 750.) -> Dictionary:
	if heights.is_empty() or not Rect2(origin, Vector2.ONE * size * cell).has_point(p):
		return {}
	var snow := sample(cover, p, 4)
	var wet := sample(cover, p, 4, 1)
	var density := 1000. * sample(cover, p, 4, 2) / maxf(snow, .000001)
	var q := land(
		"ground",
		{
			"x": p.x,
			"z": p.y,
			"half": [half.x, half.y],
			"load": load_n,
			"snow": snow,
			"density": density,
			"wet": wet
		}
	)
	q.water_depth = sample(water, p)
	q.velocity = Vector2(sample(flow, p, 4), sample(flow, p, 4, 1))
	q.snow_depth = snow
	q.wetness = wet
	var puddle := smoothstep(.002, .02, float(q.water_depth))
	q.ground_look = {
		"wet": wet,
		"puddle": puddle,
		"snow": smoothstep(0., .05, snow),
		"drawn_wet": minf(1.4, maxf(wet, puddle))
	}
	q.snow_density = density
	q.on_path = q.path != null and q.path.distance_m <= 0.
	q.age = (Time.get_ticks_usec() - timestamp) * .000001
	return q


func snapshot() -> Dictionary:
	gpu.finish()
	var layers: Dictionary = {}
	for key in PERSIST:
		layers[key] = gpu.rd.buffer_get_data(gpu.buffers[key])
	return {
		"schema": 1,
		"size": size,
		"cell": cell,
		"origin": origin,
		"routes": routes.duplicate(true),
		"sources": sources.duplicate(true),
		"roofs": roofs.duplicate(true),
		"layers": layers
	}


func restore(saved: Dictionary) -> bool:
	if (
		saved.get("schema") != 1
		or saved.get("size") != size
		or saved.get("cell") != cell
		or saved.get("origin") != origin
		or not saved.has_all(["layers", "routes", "sources", "roofs"])
	):
		return false
	for k in PERSIST:
		if (
			not saved.layers.get(k) is PackedByteArray
			or saved.layers[k].size() != 4 * size * size * BEDS[k]
		):
			return false
	if saved.sources.size() > 64 or saved.roofs.size() > 64 or not set_paths(saved.routes):
		return false
	gpu.finish()
	sources = saved.sources.duplicate(true)
	roofs = saved.roofs.duplicate(true)
	for k in PERSIST:
		gpu.write(k, saved.layers[k])
	pack_bed()
	advance(0., {})
	refresh()
	return true


func close() -> void:
	gpu.close()


## Signed distance is negative inside. Use the sampled top layer to keep tunnels snow-free.
func snowy_voxel(pos: Vector3, base_sdf: float, gradient: Vector3) -> Dictionary:
	if not Rect2(origin, Vector2.ONE * size * cell).has_point(Vector2(pos.x, pos.z)):
		return {"sdf": base_sdf, "gradient": gradient}
	var result := land(
		"voxel",
		{
			"x": pos.x,
			"y": pos.y,
			"z": pos.z,
			"base": base_sdf,
			"gradient": [gradient.x, gradient.y, gradient.z]
		}
	)
	if result.has("gradient"):
		result.gradient = Vector3(result.gradient[0], result.gradient[1], result.gradient[2])
	return result


func raycast(start: Vector3, dir: Vector3, distance := 10000.) -> Variant:
	var d := dir.normalized()
	var result := land(
		"ray",
		{
			"origin": [start.x, start.y, start.z],
			"dir": [d.x, d.y, d.z],
			"low": start.y + d.y * distance,
			"high": start.y
		}
	)
	if result.get("hit") == null:
		return null
	return Vector3(result.hit[0], result.hit[1], result.hit[2])


func rock_mesh(shape: int, near: bool) -> ArrayMesh:
	var r := land("rock", {"shape": shape, "near": near})
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	for v in r.vertices:
		vertices.append(Vector3(v[0], v[1], v[2]))
	for v in r.normal:
		normals.append(Vector3(v[0], v[1], v[2]))
	for c in r.color:
		colors.append(Color(c[0], c[1], c[2], c[3]))
	var indices := PackedInt32Array(r.indices)
	indices.reverse()
	var mesh := ArrayMesh.new()
	var data: Array = []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = vertices
	data[Mesh.ARRAY_NORMAL] = normals
	data[Mesh.ARRAY_COLOR] = colors
	data[Mesh.ARRAY_INDEX] = indices
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
	return mesh
