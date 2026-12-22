extends RefCounted
const Device = preload("compute.gd")
const Land = preload("field.gd")
## Moving windows in world coordinates. Each simulation owns a distinct toroidal origin.
const AIR = Vector3i(32, 16, 32)
const DROPS = 4096
const N = 128
const PATCH = Vector3i(N, N, 1)
const WAVE = Vector3i(N, N, 3)
const RES = N * N
const TRAIL_M = .04
const WAVE_M = .12
var gpu: Device
var field: Land
var time := 0.
var previous: Dictionary = {}
var stamps: Array = []
var contacts: Array = []
var gusts: Array = []
var weights: Dictionary
var flip := false
var wind_data := PackedFloat32Array()
var trail_data := PackedFloat32Array()
var wave_data := PackedFloat32Array()
var active_particles := 0
var precipitation_center := Vector3.INF
var prevailing := Vector3.ZERO
var air_step := 2.
var at := Vector3.ZERO
var air_origin := Vector3i.ZERO
var still_level := -1e9
var ground_override: Array = []
var air_enabled := true
var waves_enabled := true
var trails_enabled := true
var precip_enabled := true


func setup(land: Land) -> void:
	field = land
	gpu = field.gpu
	var volume := AIR.x * AIR.y * AIR.z
	for key in ["wind_a", "wind_b"]:
		gpu.buffer(key, volume * 4)
	for key in ["solid", "div", "pa", "pb"]:
		gpu.buffer(key, volume)
	gpu.texture(
		"wind_volume",
		AIR,
		RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
		RenderingDevice.TEXTURE_TYPE_3D
	)
	gpu.sampler("repeat")
	var parked := PackedByteArray()
	parked.resize(DROPS * 32)
	for i in DROPS:
		parked.encode_u32(i * 32 + 12, 3)
	gpu.buffer("particles", DROPS * 8, parked)
	gpu.buffer("splashes", 4096 * 4 + 4)
	for key in ["marks_a", "marks_b", "stamp"]:
		gpu.buffer(key, RES * 2)
	gpu.buffer("soles", 64 * 16)
	gpu.buffer("blocks", RES / 64)
	gpu.buffer("track_rb", RES + 4)
	gpu.texture("tracks", PATCH, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT)
	if not waves_enabled:
		return
	for key in ["wave_a", "wave_b"]:
		gpu.buffer(key, RES * 9)
	gpu.buffer("head", RES * 5)
	gpu.buffer("bodies", 32 * 12)
	gpu.buffer("force", RES * 12)
	gpu.texture(
		"wake",
		WAVE,
		RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
		RenderingDevice.TEXTURE_TYPE_2D_ARRAY
	)
	weights = field.land("waves", {"cell": WAVE_M})
	gpu.texture("wave_normal", Vector3i(256, 256, 1), RenderingDevice.DATA_FORMAT_R8G8B8A8_UNORM)
	gpu.uniform("normal_params", [Vector4i(0, 256, 5, 5), [.65]])
	gpu.dispatch("water_normals", ["normal_params", "wave_normal"], Vector3i(256, 256, 1))
	gpu.finish()


func imprint(
	to: Vector3, half := Vector2(.15, .065), yaw := 0., load_n := 740., start := Vector2.INF
) -> bool:
	if stamps.size() >= 256:
		return false
	if start == Vector2.INF:
		start = Vector2(to.x, to.z)
	var data := field.land(
		"stamp",
		{
			"x": to.x,
			"z": to.z,
			"from": [start.x, start.y],
			"half": [half.x, half.y],
			"load": load_n,
			"yaw": yaw,
			"sole": to.y,
			"cell": TRAIL_M
		}
	)
	if not data.has("rows"):
		return false
	stamps.append_array(data.rows)
	return true


func displace(
	center: Vector3,
	half: Vector3,
	rotation := Quaternion.IDENTITY,
	previous_y := INF,
	level := 0.,
	dt := .01667
) -> bool:
	if contacts.size() >= 96 or not rotation.is_normalized():
		return false
	var data := field.land(
		"contact",
		{
			"center": [center.x, center.y, center.z],
			"half": [half.x, half.y, half.z],
			"rotation": [rotation.x, rotation.y, rotation.z, rotation.w],
			"previous": center.y if not is_finite(previous_y) else previous_y,
			"level": level,
			"dt": dt
		}
	)
	if not data.has("rows"):
		return false
	contacts.append_array(data.rows)
	return true


func _origin(key: String, step: float) -> Vector4i:
	var next := Vector2i(floori(at.x / step) - N / 2, floori(at.z / step) - N / 2)
	var prev: Vector2i = previous.get(key, next)
	previous[key] = next
	return Vector4i(next.x, next.y, prev.x, prev.y)


func _trails(dt: float, speed: float) -> void:
	var reset := int(not previous.has("marks"))
	var shift := _origin("marks", TRAIL_M)
	gpu.uniform(
		"tracks_p",
		(
			field.terrain_params()
			+ [
				shift,
				Vector4i(N, stamps.size() / 4, reset, 128),
				[TRAIL_M, dt, minf(.00003 * speed, .0004), .000002 * speed],
				ground_override,
				Vector4i(int(not ground_override.is_empty()), 1, 0, 0),
				[0.]
			]
		)
	)
	var keys = [
		"tracks_p",
		"marks_a",
		"marks_b",
		"stamp",
		"soles",
		"h",
		"cover",
		"tracks",
		"blocks",
		"track_rb"
	]
	if not stamps.is_empty():
		gpu.write("soles", gpu.pack(stamps))
		gpu.dispatch("trail_stamp", keys, Vector3i(128, 128, stamps.size() / 4))
		stamps.clear()
	gpu.dispatch("trail_merge", keys, PATCH)
	gpu.dispatch("trail_blocks", keys, Vector3i(N / 8, N / 8, 1))
	gpu.dispatch("trail_relax", keys, PATCH)
	gpu.dispatch("trail_readback", keys, PATCH)


func _waves(dt: float) -> void:
	var reset := int(not previous.has("0"))
	var rows := field.terrain_params()
	for c in 3:
		rows.append(_origin(str(c), WAVE_M * pow(4., c)))
	rows.append_array(
		[
			Vector4i(N, contacts.size() / 3, reset, 128),
			[WAVE_M, 1. / 60., .38, still_level],
			weights.band
		]
	)
	rows.append_array(weights.weights)
	gpu.uniform("waves_p", rows)
	var keys = ["waves_p", "wave_a", "wave_b", "head", "bodies", "h", "flow", "wake", "force"]
	if not contacts.is_empty():
		var reach := 1.
		for i in range(0, contacts.size(), 3):
			reach = maxf(reach, contacts[i][3])
		var edge := ceili(2. * reach / WAVE_M) + 4
		gpu.write("bodies", gpu.pack(contacts))
		gpu.dispatch("wave_head", keys, Vector3i(edge, edge, contacts.size() / 3 * 5))
		contacts.clear()
	gpu.dispatch("wave_force", keys, WAVE)
	var steps := 1 if reset else clampi(roundi(dt * 60.), 1, 4)
	for i in steps:
		keys[1] = "wave_b" if flip else "wave_a"
		keys[2] = "wave_a" if flip else "wave_b"
		gpu.dispatch("wave_step", keys, Vector3i(N / 2, N / 2, 3))
		flip = not flip
	gpu.dispatch("wave_publish", keys, WAVE)


func _wind(dt: float, w: Dictionary) -> void:
	var dir: Array = w.get("wind_direction", [1., 0.])
	var speed: float = w.get("wind_speed_ms", 0.)
	prevailing = Vector3(dir[0], 0., dir[1]) * speed
	var v := Vector3i((at / air_step).floor()) - Vector3i(AIR.x / 2, 4, AIR.z / 2)
	var reset := int(not previous.has("air"))
	var old: Vector3i = previous.get("air", v)
	air_origin = v
	previous.air = v
	var drift := -prevailing * time / 64.
	var rows := (
		[
			Vector4i(AIR.x, AIR.y, AIR.z, 0),
			Vector4i(v.x, v.y, v.z, reset),
			Vector4i(old.x, old.y, old.z, 0),
			[dir[0], dir[1], speed, w.get("gustiness", .3)],
			[.03, 1. - exp(-dt * 1.4), speed * .22, 64.],
			[air_step, dt, 0., mini(16, gusts.size())],
			[drift.x, 12.4, drift.z]
		]
		+ field.terrain_params()
	)
	for i in 16:
		if i < gusts.size():
			rows.append_array(gusts[i])
		else:
			rows.append_array([[], []])
	gpu.uniform("wind_p", rows)
	var a = ["wind_p", "wind_a", "wind_b", "solid", "div", "pa", "pb", "wind_volume", "h"]
	var b = ["wind_p", "wind_b", "wind_a", "solid", "div", "pb", "pa", "wind_volume", "h"]
	gpu.dispatch("forcing", a, AIR)
	gpu.dispatch("advect", b, AIR)
	var rev := a.duplicate()
	rev[5] = "pb"
	rev[6] = "pa"
	gpu.dispatch("divergence", rev, AIR)
	for i in 8:
		gpu.dispatch("jacobi", a if i % 2 == 0 else b, AIR)
	gpu.dispatch("project", a, AIR)
	gpu.dispatch("publish", b, AIR)


func _precipitate(dt: float, w: Dictionary) -> void:
	var mm: float = w.get("precipitation_mm_h", 0.)
	var snow: float = w.get("snow_fraction", 0.)
	var rain_count := int(DROPS * minf(1., mm / 12.) * (1. - snow))
	var flakes := mini(DROPS - rain_count, int(DROPS * minf(1., mm / 4.) * snow))
	var dust := mini(DROPS - rain_count - flakes, int(DROPS * w.get("dust", 0.)))
	var o := Vector3(air_origin) * air_step
	var extent := Vector3(AIR) * air_step
	active_particles = rain_count + flakes + dust
	var eye := at if not precipitation_center.is_finite() else precipitation_center
	gpu.uniform(
		"drops_p",
		(
			[
				[eye.x, eye.y, eye.z, dt],
				[time, 16., 12., 0.],
				Vector4i(rain_count, flakes, DROPS, field.roofs.size()),
				[4.1 * pow(maxf(.1, mm), -.21), .002],
				[.42, 1.3, .12, .8],
				[.25, 3.],
				Vector4i(dust, 0, 0, 0),
				[o.x, o.y, o.z],
				[extent.x, extent.y, extent.z, float(air_enabled)],
				[prevailing.x, 0., prevailing.z],
				[1.]
			]
			+ field.terrain_params()
		)
	)
	gpu.dispatch(
		"elements_precip_sim",
		["drops_p", "particles", "splashes", "roofs", "@wind_volume", "repeat", "h"],
		Vector3i(DROPS, 1, 1)
	)


func step(dt: float, observer: Vector3, w: Dictionary, batch := false) -> void:
	if gpu.pending:
		gpu.finish()
	time += dt
	at = observer
	if air_enabled:
		_wind(minf(dt, .1), w)
	if precip_enabled:
		_precipitate(minf(dt, .1), w)
	if waves_enabled:
		_waves(dt)
	if trails_enabled:
		_trails(dt, prevailing.length())
	if not batch:
		gpu.submit()


func refresh() -> void:
	gpu.finish()
	if air_enabled:
		wind_data = gpu.read("wind_a")
	if trails_enabled:
		trail_data = gpu.read("track_rb")
	if waves_enabled:
		wave_data = gpu.read("wave_b" if flip else "wave_a")


func wind_at(pos: Vector3) -> Vector3:
	var c := Vector3i((pos / air_step).floor())
	var d := c - air_origin
	if (
		wind_data.is_empty()
		or d.x < 0
		or d.y < 0
		or d.z < 0
		or d.x >= AIR.x
		or d.y >= AIR.y
		or d.z >= AIR.z
	):
		return prevailing
	var i := 4 * (posmod(c.x, AIR.x) + AIR.x * (posmod(c.y, AIR.y) + AIR.y * posmod(c.z, AIR.z)))
	return Vector3(wind_data[i], wind_data[i + 1], wind_data[i + 2])


func _slot(p: Vector2, step: float, key: String) -> int:
	var c := Vector2i((p / step).floor())
	var origin: Vector2i = previous[key]
	if not Rect2i(origin, Vector2i(N, N)).has_point(c):
		return -1
	return posmod(c.x, N) + N * posmod(c.y, N)


func trail_depth(p: Vector2) -> float:
	if trail_data.is_empty():
		return 0.
	var i := _slot(p, TRAIL_M, "marks")
	return -trail_data[4 + i] if i >= 0 else 0.


func wave_at(p: Vector2) -> float:
	if wave_data.is_empty():
		return 0.
	var h := 0.
	for c in 3:
		var i := _slot(p, WAVE_M * pow(4., c), str(c))
		if i >= 0:
			h += wave_data[3 * c * RES + i]
	return h
