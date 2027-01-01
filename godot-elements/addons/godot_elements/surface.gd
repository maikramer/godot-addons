@tool
extends RefCounted
class_name ElementsSurface
## Rolling tracks in world coordinates, recentred without GPU readback.
const RES = 512
const WIDTH = 32.
var center := Vector2.INF
var tracks := Image.create_empty(RES, RES, false, Image.FORMAT_L8)
var texture := ImageTexture.create_from_image(tracks)
var imprint_hook: Callable
var stamps: Array[Vector4] = []
var previous := Vector3.INF
var _time := 0.
var _dirty := false
var _step := 1.


func imprint(position: Vector3, yaw: float) -> void:
	if imprint_hook.is_valid():
		imprint_hook.call(position, yaw)
	_record(position, yaw)
	_dirty = true


func _record(position: Vector3, yaw: float) -> void:
	stamps.append(Vector4(position.x, position.z, yaw, _time))
	if stamps.size() > 96:
		stamps.pop_front()


func follow(p: Vector3, dt: float, walking: bool) -> void:
	_time += dt
	var xz := Vector2(p.x, p.z)
	if xz.distance_to(center) > 7.:
		center = xz.snapped(Vector2.ONE * 4.)
		_dirty = true
	while not stamps.is_empty() and _time - stamps.front().w > 55.:
		stamps.pop_front()
		_dirty = true
	var v := p - previous
	if walking and v.length_squared() > .36:
		if v.length_squared() < 9.:
			var side := Vector2(v.z, -v.x).normalized() * .12 * _step
			imprint(p + Vector3(side.x, 0., side.y), atan2(v.z, v.x))
			_step *= -1.
		previous = p
	if not walking:
		previous = Vector3.INF
	if not _dirty:
		return
	tracks.fill(Color.BLACK)
	_paint()
	texture.update(tracks)
	_dirty = false


func _paint() -> void:
	for s in stamps:
		var pos := (Vector2(s.x, s.y) - center) / WIDTH * RES + Vector2.ONE * RES * .5
		if pos.x < 4 or pos.x >= RES - 4 or pos.y < 4 or pos.y >= RES - 4:
			continue
		for dy in range(-3, 4):
			for dx in range(-3, 4):
				var local := Vector2(dx, dy).rotated(-s.z) / Vector2(3., 1.75)
				var strength := 1. - smoothstep(.63, 1.1, local.length())
				if strength > 0.:
					tracks.set_pixel(int(pos.x) + dx, int(pos.y) + dy, Color(strength, 0., 0.))


func apply(mat: ShaderMaterial, sky: Node) -> void:
	if not mat or not sky.volume:
		return
	var data: Dictionary = sky.state
	var sun: Vector3 = sky.vec(data.sky.sun)
	var projection := Vector2(sun.x, sun.z) * .263 / maxf(.15, sun.y)
	var offset: Vector2 = sky.drift + projection
	var shadow: float = .27 * data.sky.daylight * data.sky.beam
	mat.set_shader_parameter(
		"elements_cover", Vector4(data.wetness, data.snow_cover, sky.rain, data.dust)
	)
	mat.set_shader_parameter("elements_sky", Vector4(offset.x, offset.y, data.cloud_cover, shadow))
	# Sending a texture again, even the same one, makes the renderer rebuild every texture binding of
	# the material. On layered terrain that cost milliseconds per update.
	for pair: Array in [["elements_field", sky.volume], ["elements_trail", texture]]:
		if mat.get_shader_parameter(pair[0]) != pair[1]:
			mat.set_shader_parameter(pair[0], pair[1])
	mat.set_shader_parameter("trail_center", center)
	if is_instance_valid(sky.simulation) and sky.simulation.has_method("apply"):
		sky.simulation.apply(mat)


static func heat(height := 1.6, width := .84) -> MeshInstance3D:
	var patch := MeshInstance3D.new()
	var plane := QuadMesh.new()
	plane.size = Vector2(width, height)
	patch.mesh = plane
	var material := ShaderMaterial.new()
	material.shader = preload("res://addons/godot_elements/haze.gdshader")
	patch.material_override = material
	patch.position.y = height * .66
	patch.visibility_range_end = 36.
	patch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return patch
