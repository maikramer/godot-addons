@tool
extends Node3D
class_name Elements3D

## Hours are civil hours relative to the configured starting date.
signal weather_changed(previous: String, current: String)
signal season_changed(current: String)
signal lightning(at: Vector3)
signal thunder(at: Vector3, strength: float)
signal updated(state: Dictionary)
const Effects = preload("res://addons/godot_elements/effects.gd")
const SKY = preload("res://addons/godot_elements/sky.gdshader")
const PRESETS = [
	"Auto",
	"Clear",
	"PartlyCloudy",
	"Overcast",
	"Fog",
	"Drizzle",
	"Rain",
	"Thunderstorm",
	"Snow",
	"Blizzard",
	"DustStorm"
]
@export var enable_variable := ""
@export var environment_path: NodePath = ^"../Environment"
@export var sun_path: NodePath = ^"../Sun"
@export_group("Calendário")
@export var date := Vector3i(2026, 6, 21)
@export_range(0., 23.999, .001) var start_hour := 8.
@export_range(0., 3600., 1.) var time_scale := 72.
@export_range(-90., 90.) var latitude := 50.
@export_range(-180., 180.) var longitude := 0.
@export_range(-14., 14., .25) var utc_offset := 0.
@export_group("Clima")
@export_enum("Temperate", "Alpine", "Desert", "Tropical", "Tundra")
var profile: String = "Temperate"
@export var weather_seed := 0
@export_enum(
	"Auto",
	"Clear",
	"PartlyCloudy",
	"Overcast",
	"Fog",
	"Drizzle",
	"Rain",
	"Thunderstorm",
	"Snow",
	"Blizzard",
	"DustStorm"
)
var weather: String = "Auto"
@export_enum("Baixa", "Média", "Alta") var quality := 1
@export_range(0., 1., .01) var sky_diffuse := .3
## How much of the ambient light comes from the sky's directions instead of one flat colour.
@export_range(0., 1., .01) var sky_ambient := 0.
@export_color_no_alpha var ground_bounce := Color(.031, .046, .052)
@export_range(.25, 4., .01) var brightness := 1.
## Daytime density of the volumetric fog. It thins out at night, when lamps would fill it. Zero leaves it alone.
@export_range(0., .05, .0005) var beams := 0.
@export_group("Iluminação noturna")
@export var moon_gain := 20000.
@export var night_sky_gain := 3000000.
@export_range(0., 85.) var moon_minimum := 35.
@export_range(1., 30.) var moon_full := 5.
@export var floor_ev := 8.
@export_range(.5, 6., .1) var moon_scale := 1.
var simulation: Node
var kernel := ElementsKernel.new()
var state: Dictionary = {}
var hours := 0.
var external_clock := false
var indoors := false
var rain_scale := 1.
var fog_offset := 0.
var biome_tint := Color.TRANSPARENT
var wind := Vector2.ZERO
var rain := 0.
var snow := 0.
var ev := 0.
var env: Environment
var sun: DirectionalLight3D
var moon: DirectionalLight3D
var fx: Effects
var horizon: ShaderMaterial
var volume: ImageTexture3D
var drift := Vector2.ZERO
var ground: Callable
var _elapsed := 0.
var _transition := 0.
var _original: Environment
var _light: Dictionary = {}
var _observer: WorldEnvironment
var _active := false
var _time := 0.
var _visual := true
var _config := ""
var _base_fog := .0015


func _ready() -> void:
	if Engine.is_editor_hint():
		set_process(false)
		return
	if not enable_variable.is_empty() and OS.get_environment(enable_variable) == "0":
		set_process(false)
		return
	activate()


func activate() -> void:
	if _active:
		return
	_observer = get_node_or_null(environment_path) as WorldEnvironment
	sun = get_node_or_null(sun_path) as DirectionalLight3D
	if not _observer or not sun:
		push_warning("Elements requer WorldEnvironment e DirectionalLight3D")
		return
	_light = {
		"transform": sun.transform,
		"light_color": sun.light_color,
		"light_energy": sun.light_energy,
		"shadow_enabled": sun.shadow_enabled,
		"visible": sun.visible
	}
	_original = _observer.environment
	env = _original.duplicate() if _original else Environment.new()
	_observer.environment = env
	_base_fog = env.fog_density if env.fog_enabled else .0008
	moon = DirectionalLight3D.new()
	moon.directional_shadow_max_distance = sun.directional_shadow_max_distance
	add_child(moon, false, Node.INTERNAL_MODE_BACK)
	fx = Effects.new()
	add_child(fx, false, Node.INTERNAL_MODE_BACK)
	fx.lightning.connect(lightning.emit)
	fx.thunder.connect(thunder.emit)
	_visual = DisplayServer.get_name() != "headless"
	if _visual:
		_setup_sky()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_sky_contribution = sky_ambient
	env.fog_enabled = true
	env.fog_sky_affect = 0.
	env.fog_aerial_perspective = .24
	_active = true
	hours = start_hour
	set_process(true)
	advance(0.)


func deactivate() -> void:
	if not _active:
		return
	_active = false
	set_process(false)
	if is_instance_valid(_observer):
		_observer.environment = _original
	if is_instance_valid(sun):
		for key in _light:
			sun.set(key, _light[key])
	for child in [fx, moon]:
		if is_instance_valid(child):
			child.queue_free()
	env = null
	horizon = null
	volume = null
	state = {}
	kernel.request({"op": "reset"})


func _exit_tree() -> void:
	if Engine.is_editor_hint():
		deactivate()


func _setup_sky() -> void:
	horizon = ShaderMaterial.new()
	horizon.shader = SKY
	var star := Image.create_from_data(2048, 1024, false, Image.FORMAT_RGB8, kernel.star_map())
	var lunar := Image.create_from_data(512, 256, false, Image.FORMAT_R8, kernel.moon_map())
	lunar.generate_mipmaps()
	horizon.set_shader_parameter("stars_tex", ImageTexture.create_from_image(star))
	horizon.set_shader_parameter("lunar", ImageTexture.create_from_image(lunar))
	var data := kernel.cloud_map()
	var slices: Array[Image] = []
	for z in 64:
		slices.append(
			Image.create_from_data(
				64, 64, false, Image.FORMAT_R8, data.slice(z * 4096, (z + 1) * 4096)
			)
		)
	volume = ImageTexture3D.new()
	volume.create(Image.FORMAT_R8, 64, 64, 64, false, slices)
	horizon.set_shader_parameter("vapour", volume)
	horizon.set_shader_parameter("ground_bounce", Vector3(ground_bounce.r, ground_bounce.g, ground_bounce.b))
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	sky.radiance_size = Sky.RADIANCE_SIZE_256
	sky.process_mode = Sky.PROCESS_MODE_REALTIME
	sky.sky_material = horizon
	env.sky = sky


func _parameters() -> Dictionary:
	return {
		"year": date.x,
		"month": date.y,
		"day": date.z,
		"hours": hours,
		"latitude": latitude,
		"longitude": longitude,
		"utc": utc_offset,
		"profile": profile,
		"seed": weather_seed,
		"preset": weather,
		"transition": _transition,
		"moon_gain": moon_gain,
		"night_gain": night_sky_gain,
		"moon_full": moon_full,
		"floor_ev": floor_ev
	}


func force_weather(name: String, seconds := 0.) -> bool:
	for item: String in PRESETS:
		if name.to_lower() == item.to_lower():
			weather = item
			_transition = maxf(0., seconds)
			if _active:
				advance(0.)
			return true
	return false


func forecast(count := 24) -> Array:
	var q := _parameters()
	q.op = "forecast"
	q.count = count
	return kernel.request(q).forecast


func history(days := 7) -> Dictionary:
	return kernel.request({"op": "history", "days": days})


func snapshot() -> Dictionary:
	return {
		"schema": 1,
		"date": [date.x, date.y, date.z],
		"hours": hours,
		"weather": weather,
		"profile": profile,
		"seed": weather_seed,
		"drift": [drift.x, drift.y],
		"time": _time,
		"data": kernel.request({"op": "save"}).data
	}


func restore(saved: Dictionary) -> bool:
	if (
		saved.get("schema") != 1
		or not saved.has_all(
			["data", "date", "hours", "weather", "profile", "seed", "drift", "time"]
		)
	):
		return false
	if (
		not saved.date is Array
		or saved.date.size() != 3
		or not saved.drift is Array
		or saved.drift.size() != 2
	):
		return false
	if (
		saved.weather not in PRESETS
		or saved.profile not in ["Temperate", "Alpine", "Desert", "Tropical", "Tundra"]
	):
		return false
	if not kernel.request({"op": "restore", "data": saved.data}).get("ok", false):
		return false
	if _active:
		fx.reset()
	_elapsed = 0.
	_transition = 0.
	date = Vector3i(saved.date[0], saved.date[1], saved.date[2])
	hours = saved.hours
	weather = saved.weather
	weather_seed = saved.seed
	profile = saved.profile
	drift = Vector2(saved.drift[0], saved.drift[1])
	_time = saved.time
	_config = signature()
	advance(0.)
	return true


func signature() -> String:
	return str([profile, weather_seed, date, latitude < 0.])


func wind_at(p: Vector3, height := 10.) -> Vector3:
	if is_instance_valid(simulation) and simulation.running and simulation.motion.air_enabled:
		if ground.is_valid():
			p.y = float(ground.call(p)) + height
		return simulation.motion.wind_at(p)
	return kernel.wind_at(p, height, wind, state.get("gustiness", 0.), _time)


func strike(at: Vector3, seed_value: Variant = 1) -> void:
	if not _active:
		return
	var cam := get_viewport().get_camera_3d()
	var observer := cam.global_position if cam else Vector3.ZERO
	fx.strike(at, observer, kernel.request({"op": "bolt", "height": 950., "seed": seed_value}))


func _process(dt: float) -> void:
	if external_clock:
		return
	if Engine.is_editor_hint():
		hours = start_hour
	else:
		hours += dt * time_scale / 3600.
	advance(dt)


func advance(dt: float) -> void:
	if not _active:
		return
	_elapsed += dt
	if dt > 0. and _elapsed < .049:
		return
	dt = _elapsed
	_elapsed = 0.
	_time += dt
	if signature() != _config:
		kernel.request({"op": "reset"})
		_config = signature()
	var q := _parameters()
	q.dt = dt if not Engine.is_editor_hint() else 0.
	_transition = 0.
	var next := kernel.request(q)
	if next.has("error"):
		push_error(next.error)
		return
	var old := state
	state = next
	if not old.is_empty():
		if state.weather != old.weather:
			weather_changed.emit(old.weather, state.weather)
		if state.season.season != old.season.season:
			season_changed.emit(state.season.season)
	var s: Dictionary = state.sky
	ev = (
		s.ev
		if old.is_empty() or s.jump or dt == 0.
		else maxf(s.ev_floor, lerpf(ev, s.ev, 1. - exp(-dt / 1.5)))
	)
	wind = Vector2(state.wind_direction[0], state.wind_direction[1]) * state.wind_speed_ms
	drift -= wind * dt / 5600.
	var wet: float = state.precipitation_mm_h * rain_scale
	rain = clampf(wet * (1. - state.snow_fraction) / 8., 0., 1.)
	snow = clampf(wet * state.snow_fraction / 4., 0., 1.)
	var cam := get_viewport().get_camera_3d()
	if Engine.is_editor_hint():
		cam = Engine.get_singleton("EditorInterface").get_editor_viewport_3d(0).get_camera_3d()
	if cam and not indoors:
		for draw: Array in state.strikes:
			var p := cam.global_position + Vector3(draw[0][0], 0., draw[0][1])
			p.y = ground.call(p) if ground.is_valid() else 0.
			strike(p, draw[1])
	fx.ground = ground
	fx.advance(dt, cam, state, wind, rain + snow, quality, indoors)
	_light_scene(s, cam)
	updated.emit(state)


static func vec(a: Array, i := 0) -> Vector3:
	return Vector3(a[i], a[i + 1], a[i + 2])


static func orient(lamp: DirectionalLight3D, v: Vector3) -> void:
	var orientation := Basis.looking_at(-v, Vector3.RIGHT if absf(v.y) > .9999 else Vector3.UP)
	if lamp.is_inside_tree():
		lamp.global_basis = orientation
	else:
		# Offline lighting queries use standalone lights without a world transform.
		lamp.basis = orientation


func _light_scene(s: Dictionary, cam: Camera3D) -> void:
	var day: float = s.daylight
	var warm: float = s.warm
	var night: float = s.night
	var twilight := exp(-pow((s.altitude - 1.) / 6.5, 2.))
	var eye := clampf(pow(2., (12.4 - ev) * .19), .72, 1.75)
	var solar := smoothstep(-1.2, 8., s.altitude)
	orient(sun, vec(s.sun))
	sun.visible = not indoors and s.altitude > -1.2
	sun.light_color = Color(.999, .951, .86).lerp(Color(1., .53, .27), warm * .79)
	sun.light_energy = s.sun_lux / 130000. * 1.32 * solar * eye
	sun.shadow_enabled = s.altitude > -.5 and sun.light_energy > .02
	var m := vec(s.moon)
	var az := Vector2(m.x, m.z).normalized()
	var a := maxf(deg_to_rad(moon_minimum), asin(clampf(m.y, -1., 1.)))
	orient(moon, Vector3(az.x * cos(a), sin(a), az.y * cos(a)))
	moon.visible = not indoors and s.moon_light_lux > .001
	moon.light_color = Color(.64, .76, 1.)
	moon.light_energy = s.moon_light_lux / 20000.
	moon.shadow_enabled = moon.visible and s.altitude < -6.
	var diffuse := sky_diffuse * (.94 + .34 * day) * day * eye
	var bounce := minf(.54, s.ambient_lux / 31000. * day)
	var floor_light := minf(.32, s.ambient_lux / 16100.) * (1. - day)
	env.ambient_light_color = Color(.56, .67, .93).lerp(Color(.75, .85, 1.), day).lerp(
		Color(.99, .75, .64), twilight * .46
	)
	env.ambient_light_energy = diffuse + bounce + floor_light + .105 * twilight + fx.flash * 1.6
	env.tonemap_exposure = brightness * pow(2., (float(s.ev) - ev) * .22)
	var haze := clampf(350. / state.visibility_m, 0., 1.)
	var tint := Color(.74, .84, .96).lerp(Color(.99, .60, .38), twilight * .74).lerp(
		Color(.24, .32, .52), night
	)
	tint = tint.lerp(biome_tint, biome_tint.a * .38).lerp(Color(.79, .59, .39), state.dust)
	env.fog_density = maxf(maxf(.0, _base_fog + fog_offset), 3.912 / maxf(1., state.visibility_m))
	if beams > 0.:
		env.volumetric_fog_density = beams * lerpf(.04, 1., day) * (1. - .7 * rain)
	env.fog_light_color = Color(tint.r, tint.g, tint.b)
	env.fog_light_energy = (.078 + .86 * day + .22 * twilight) * (1. - .5 * rain) + fx.flash
	if not horizon:
		return
	var j: Array = s.stars
	horizon.set_shader_parameter("j2000", Basis(vec(j), vec(j, 3), vec(j, 6)).transposed())
	horizon.set_shader_parameter("sun", vec(s.sun))
	horizon.set_shader_parameter("moon", m)
	horizon.set_shader_parameter("pole", vec(s.pole))
	horizon.set_shader_parameter("moon_radius", deg_to_rad(s.diameter * .5) * moon_scale)
	horizon.set_shader_parameter("light_state", Vector4(day, night, warm, twilight))
	horizon.set_shader_parameter("moon_halo", clampf(s.moon_lux / .25, 0., 1.))
	horizon.set_shader_parameter("moonlight", Vector3(.36, .54, .89) * s.played_moon_lux / 18500.)
	horizon.set_shader_parameter("air", Vector4(state.cloud_cover, state.dust, haze, fx.flash))
	var origin := cam.global_position if cam else Vector3.ZERO
	horizon.set_shader_parameter("drift", drift + Vector2(origin.x, origin.z) / 5600.)
	horizon.set_shader_parameter("rain", rain)
	horizon.set_shader_parameter("samples", [6, 12, 20][quality])


func exposure() -> float:
	return 1. / (1.2 * pow(2., ev))


func display_value(luminance: float) -> float:
	return minf(4096., luminance * exposure())


func luminance_for_display(value: float) -> float:
	return clampf(value, 0., 4096.) / exposure()


static func light_intensity(luminance: float, distance: float, albedo: float) -> float:
	return (
		TAU * TAU * distance * distance * maxf(0., luminance) / albedo
		if albedo > 0. and distance > 0.
		else 0.
	)


static func light_illuminance(lumens: float, distance: float) -> float:
	return maxf(0., lumens) / (2. * TAU * distance * distance) if distance > 0. else 0.


static func night_light_colour() -> Vector3:
	return Vector3(.72, .95, 1.28)


func environment_at(point: Vector3, half := Vector2(.15, .065), load_n := 740.) -> Dictionary:
	if state.is_empty():
		return {}
	var xz := Vector2(point.x, point.z)
	var d: Dictionary = {}
	var transmission: float = state.sky.beam
	if is_instance_valid(simulation) and simulation.running:
		d = simulation.query(xz, half, load_n)
		transmission = d.get("cloud_transmission", transmission)
	elif ground.is_valid():
		d.height = ground.call(point)
	d.weather = state.weather
	d.temperature_c = state.temperature_c
	d.hour = state.hour
	d.date = state.date
	d.daylight = state.sky.altitude > 0.
	d.wind = wind_at(point, maxf(0., point.y - d.get("height", point.y - 10.)))
	d.cloud_transmission = transmission
	d.exposure = exposure()
	# Undo the mean cloud transmission already in the physical meter, then apply
	# the local one. The isotropic floor and the gameplay moon gain stay separate.
	var clear: float = (state.sky.meter - .0005) / (.25 + .75 * state.sky.beam)
	d.illuminance = clear * (.25 + .75 * clampf(transmission, 0., 1.)) + .0005
	if not d.has("wetness"):
		d.wetness = state.wetness
	if not d.has("snow_depth"):
		d.snow_depth = state.snow_depth_m
	return d
