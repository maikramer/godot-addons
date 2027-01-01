extends Node
## Wind and tyre/foot pressure on a host's terrain, without running a second water solver.
const Field = preload("field.gd")
const Motion = preload("motion.gd")
var field := Field.new()
var motion := Motion.new()
var sky: Node
var running := false
var sample_surface: Callable
var _time := 0.
var _age := INF
var _origin := Vector2.INF
var _track: ImageTexture
var _center: Vector2
var _data: Dictionary
var _ready_to_read := false


func setup(controller: Node, host_surface: Callable) -> bool:
	if not field.open(32, 2.):
		return false
	sky = controller
	sample_surface = host_surface
	motion.waves_enabled = false
	motion.precip_enabled = false
	motion.setup(field)
	sky.simulation = self
	running = true
	return true


func reset() -> void:
	if not running:
		return
	field.gpu.finish()
	motion.previous.clear()
	motion.stamps.clear()
	motion.trail_data.clear()
	motion.wind_data.clear()
	_age = INF
	_ready_to_read = false
	_track = null


func _terrain(p: Vector2) -> void:
	_age = 0.
	_origin = p.snapped(Vector2.ONE * 8.)
	field.origin = _origin - Vector2.ONE * 32.
	field.grid[0] = [field.origin.x, field.origin.y, field.cell]
	var heights := PackedFloat32Array()
	heights.resize(32 * 32 * 4)
	for z in 32:
		for x in 32:
			var v := field.origin + Vector2(2 * x + 1, 2 * z + 1)
			heights[4 * (z * 32 + x)] = sky.ground.call(Vector3(v.x, 0., v.y))
	field.gpu.write("h", heights.to_byte_array())


func tick(point: Vector3, data: Dictionary, dt: float) -> void:
	_data = data
	_time += dt
	_age += dt
	if _time < .085:
		return
	var p := Vector2(point.x, point.z)
	if _ready_to_read:
		motion.refresh()
		if motion.trails_enabled:
			var img := Image.create_from_data(
				Motion.N, Motion.N, false, Image.FORMAT_RGBAH, field.gpu.pixels("tracks")
			)
			if not _track:
				_track = ImageTexture.create_from_image(img)
			else:
				_track.update(img)
			_center = Vector2(motion.at.x, motion.at.z)
	if p.distance_to(_origin) > 12. or _age > 2.:
		_terrain(p)
	motion.trails_enabled = data.snow_depth_m > .001 or data.wetness > .3
	if not motion.trails_enabled:
		_track = null
		motion.trail_data.clear()
		motion.previous.erase("marks")
		motion.stamps.clear()
	motion.ground_override = [data.snow_depth_m, 180., data.wetness, 0.]
	motion.step(_time, point, data)
	_time = 0.
	_ready_to_read = true


func stamp(position: Vector3, yaw: float) -> void:
	if motion.trails_enabled:
		motion.imprint(Vector3(position.x, 0., position.z), Vector2(.15, .065), yaw)


func apply(mat: ShaderMaterial) -> void:
	if not mat:
		return
	mat.set_shader_parameter(
		"pressure_center", Vector3(_center.x, _center.y, float(_track != null))
	)
	if _track and mat.get_shader_parameter("pressure") != _track:
		mat.set_shader_parameter("pressure", _track)


func query(p: Vector2, _half: Vector2, _load_n: float) -> Dictionary:
	var d: Dictionary = sample_surface.call(p)
	d.height = sky.ground.call(Vector3(p.x, 0., p.y))
	d.water_depth = d.get("depth", 0.)
	d.velocity = d.get("flow", Vector2.ZERO)
	d.trail_depth = motion.trail_depth(p)
	return d


func _exit_tree() -> void:
	if is_instance_valid(sky) and sky.simulation == self:
		sky.simulation = null
	field.close()
	running = false
