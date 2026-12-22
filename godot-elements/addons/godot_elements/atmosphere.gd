extends RefCounted
## Off-screen cloud and fog pass. Owns the low-resolution sky history and a six-face light probe.
const Device = preload("compute.gd")
const RGB8 = RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM
const HALF = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
const VOL = RenderingDevice.TEXTURE_TYPE_3D
const ARRAY = RenderingDevice.TEXTURE_TYPE_2D_ARRAY
const WIDTH = 320
const HEIGHT = 180
const FACE = 64
const FOG = Vector3i(64, 16, 64)
var gpu: Device
var frame := 0
var previous: Array = []
var w_shift := Vector2.ZERO
var pos := Vector3.ZERO
var low := Vector3i(WIDTH / 2, HEIGHT / 2, 1)
var map_origin := Vector2.ZERO
var shadow := PackedFloat32Array()
var probe_key: String
var result_key: String
var exposure := 1.
var initialized := false
var update_screen := true
var update_probe := true


func setup(device: Device) -> void:
	gpu = device
	if not gpu.buffers.has("repeat"):
		gpu.sampler("repeat")
	gpu.sampler("clamp", false)
	gpu.texture("cloud_noise", Vector3i.ONE * 128, RGB8, VOL)
	gpu.texture("cloud_detail", Vector3i.ONE * 32, RGB8, VOL)
	gpu.texture("weather_map", Vector3i(512, 512, 1), RGB8)
	gpu.texture("shadow_map", Vector3i(1024, 1024, 1), HALF)
	gpu.texture("density", FOG, HALF, VOL)
	gpu.buffer("coarse", 256 * 256)
	gpu.buffer("hist", 256)
	gpu.buffer("threshold", 4)
	gpu.buffer("horizon", 128)
	var full := Vector3i(WIDTH, HEIGHT, 1)
	gpu.texture("march", low, HALF)
	for k in ["resolve_a", "resolve_b"]:
		gpu.texture(k, full, HALF)
	for k in ["probe_a", "probe_b", "probe"]:
		gpu.texture(k, Vector3i(FACE, FACE, 6), HALF, ARRAY)
	var depth := PackedByteArray()
	depth.resize(WIDTH * HEIGHT * 4)
	gpu.texture(
		"depth",
		full,
		RenderingDevice.DATA_FORMAT_D32_SFLOAT,
		RenderingDevice.TEXTURE_TYPE_2D,
		depth
	)
	var cube := RDTextureFormat.new()
	cube.width = 4
	cube.height = 4
	cube.texture_type = RenderingDevice.TEXTURE_TYPE_CUBE
	cube.array_layers = 6
	cube.format = HALF
	cube.usage_bits = (
		RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_CAN_UPDATE_BIT
	)
	gpu.buffers["sky_input"] = gpu.rd.texture_create(cube, RDTextureView.new())
	gpu.kinds["sky_input"] = RenderingDevice.UNIFORM_TYPE_TEXTURE
	# Rayleigh optical depth along a chord in a spherical shell. Coordinates
	# are the inverse of transmittance_uv in the original cloud shader.
	var lut := Image.create_empty(96, 32, false, Image.FORMAT_RGBAH)
	const R = 6360000.
	const TOP = 6460000.
	var h := sqrt(TOP * TOP - R * R)
	for y in 32:
		var rho := h * (y + .5) / 32.
		var radius := sqrt(rho * rho + R * R)
		for x in 96:
			var d := lerpf(TOP - radius, rho + h, (x + .5) / 96.)
			var r_mu := (TOP * TOP - radius * radius - d * d) / (2. * d)
			var optical := 0.
			for j in 20:
				var t := d * (j + .5) / 20.
				optical += exp((R - sqrt(radius * radius + t * (2. * r_mu + t))) / 8000.) * d / 20.
			lut.set_pixel(
				x,
				y,
				Color(exp(-.0000058 * optical), exp(-.0000135 * optical), exp(-.0000331 * optical))
			)
	gpu.texture(
		"transmit", Vector3i(96, 32, 1), HALF, RenderingDevice.TEXTURE_TYPE_2D, lut.get_data()
	)
	gpu.texture("aerial", Vector3i(1, 1, 16), HALF, VOL)


static func _matrix(p: Projection) -> Array:
	var out: Array = []
	for i in 4:
		out.append([p[i].x, p[i].y, p[i].z, p[i].w])
	return out


func step(view: Transform3D, projection: Projection, w: Dictionary, dt: float, flash := 0.) -> void:
	gpu.finish()
	var sky: Dictionary = w.sky
	pos = view.origin
	var prev_exp := exposure
	exposure = 1. / (1.2 * pow(2., sky.ev))
	var clip := projection * Projection(view.affine_inverse())
	var current := (
		_matrix(Projection(view.affine_inverse()))
		+ _matrix(clip)
		+ _matrix(clip)
		+ _matrix(projection)
		+ _matrix(clip.inverse())
		+ _matrix(projection.inverse())
	)
	gpu.uniform(
		"view", _matrix(clip.inverse()) + _matrix(projection) + [[pos.x, pos.y, pos.z, exposure]]
	)
	gpu.uniform("last_view", current if previous.is_empty() else previous)
	previous = current
	var light: Array = sky.sun if sky.altitude >= 0. else sky.moon
	var lux: float = 130000. if sky.altitude >= 0. else sky.played_moon_lux
	var day: float = sky.daylight
	var wind: Vector2 = Vector2(w.wind_direction[0], w.wind_direction[1]) * w.wind_speed_ms
	w_shift = (w_shift + wind * dt).posmod(32768.)
	var origin := Vector2(pos.x, pos.z) - Vector2.ONE * 32000.
	map_origin = Vector2(pos.x, pos.z) - Vector2.ONE * 2048.
	var ext := 3.912 / maxf(1., w.visibility_m)
	var g := clampf(w.precipitation_mm_h / 25., 0., 1.)
	var haze := Vector3(.55, .7, .95) * (.01 + .8 * day)
	var air := haze * .16 / exposure
	var reset := not initialized or absf(log(prev_exp / exposure)) > 1.
	var rows := [
		[pos.x, pos.y, pos.z, 6360000.],
		[6460000., 32000., 16.],
		[1., air.x, air.y, air.z],
		[1050., 2100., .6, w.cloud_cover],
		light,
		[lux, lux, lux, sky.cloud_luma + day * 850.],
		[w_shift.x, w_shift.y, fposmod(w_shift.x, 8192.), fposmod(w_shift.y, 8192.)],
		[
			fposmod(w_shift.x, 1024.),
			fposmod(w_shift.y, 1024.),
			w.wind_direction[0],
			w.wind_direction[1]
		],
		[origin.x, origin.y, 64000., g],
		[map_origin.x, map_origin.y, 4096.],
		[pos.x, 1100., pos.z, flash * 1e10],
		Vector4i(frame, 24, 2, 4),
		Vector4i(WIDTH, HEIGHT, low.x, low.y),
		[prev_exp / exposure, 0., 0., float(reset)],
		Vector4i.ZERO,
		[haze.x, haze.y, haze.z, ext],
		[maxf(0., ext - .0000978)],
		[1.],
		[exposure, 1., FACE, 1. if reset else .55],
		[],
		[],
		[0., 0., 0., -1.],
		[]
	]
	gpu.uniform("cloud", rows)
	if not initialized:
		var inputs := ["cloud", "cloud_noise", "cloud_detail"]
		gpu.dispatch("cloud_noise_base", inputs, Vector3i.ONE * 128)
		gpu.dispatch("cloud_noise_detail", inputs, Vector3i.ONE * 32)
		initialized = true
	var sky_input := Image.create_empty(4, 4, false, Image.FORMAT_RGBAH)
	for face in 6:
		var energy := (.3 if face == 2 else (.065 if face == 3 else .75)) / exposure
		sky_input.fill(Color(haze.x * energy, haze.y * energy, haze.z * energy))
		gpu.rd.texture_update(gpu.buffers.sky_input, face, sky_input.get_data())
	var aerial := Image.create_empty(1, 16, false, Image.FORMAT_RGBAH)
	for z in 16:
		var c := air * (1. - exp(-.00006 * 2000. * (z + 1)))
		aerial.set_pixel(0, z, Color(log(c.x), log(c.y), log(c.z)))
	gpu.rd.texture_update(gpu.buffers.aerial, 0, aerial.get_data())
	var weather := ["cloud", "hist", "threshold", "weather_map"]
	gpu.dispatch("cloud_histogram_clear", weather, Vector3i(256, 1, 1))
	gpu.dispatch("cloud_field", weather, Vector3i(512, 512, 1))
	gpu.dispatch("cloud_threshold", weather, Vector3i.ONE)
	gpu.dispatch("cloud_weather", weather, Vector3i(512, 512, 1))
	gpu.dispatch(
		"cloud_shadow",
		["cloud", "@weather_map", "@cloud_noise", "repeat", "shadow_map", "coarse"],
		Vector3i(1024, 1024, 1)
	)
	var rain := ext * .65 * minf(1., g * 10.)
	gpu.uniform(
		"fog",
		[
			[pos.x - 256., pos.y - 32., pos.z - 256., 2.],
			[512., 128., 512., ext - rain],
			[68., 0., w_shift.x, w_shift.y],
			Vector4i(FOG.x, FOG.y, FOG.z, 0),
			[rain, .14, 64000., g],
			[wind.x, wind.y, origin.x, origin.y]
		]
	)
	gpu.dispatch("fog_density", ["fog", "density", "@weather_map", "clamp"], FOG)
	var a := frame % 2 == 0
	probe_key = "probe_b" if a else "probe_a"
	result_key = "resolve_b" if a else "resolve_a"
	var keys := [
		"view",
		"cloud",
		"@cloud_noise",
		"@cloud_detail",
		"@weather_map",
		"transmit",
		"@aerial",
		"depth",
		"repeat",
		"clamp",
		"march",
		"sky_input",
		"@probe_a" if a else "@probe_b",
		probe_key,
		"probe",
		"horizon"
	]
	gpu.dispatch("cloud_horizon_ring", keys, Vector3i(32, 1, 1))
	if update_probe:
		gpu.dispatch("cloud_sky_probe", keys, Vector3i(FACE, FACE, 6))
	if update_screen:
		gpu.dispatch("cloud_march", keys, low)
		gpu.dispatch(
			"cloud_resolve",
			[
				"view",
				"last_view",
				"cloud",
				"@march",
				"@resolve_a" if a else "@resolve_b",
				"clamp",
				result_key
			],
			Vector3i(WIDTH, HEIGHT, 1)
		)
	gpu.submit()
	frame += 1


func refresh() -> void:
	shadow = gpu.read("coarse")


func cloud_shadow_at(point: Vector2) -> float:
	var uv := Vector2i(((point - map_origin) / 16.).floor())
	if shadow.is_empty() or not Rect2i(0, 0, 256, 256).has_point(uv):
		return NAN
	return shadow[uv.y * 256 + uv.x]


func image() -> Image:
	return Image.create_from_data(WIDTH, HEIGHT, false, Image.FORMAT_RGBAH, gpu.pixels(result_key))
