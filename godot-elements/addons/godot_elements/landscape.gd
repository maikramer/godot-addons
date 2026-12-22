extends Node3D
class_name ElementsLandscape
## Optional terrain, water and surface renderer. Coordinates are metres in world space.
const Field = preload("field.gd")
const Motion = preload("motion.gd")
const Atmosphere = preload("atmosphere.gd")
const LAND = preload("landscape.gdshader")
const ROCK = preload("stone.gdshader")
@export var elements_path: NodePath = ^"../Elements"
@export_enum("Flat", "Hills", "Mountains", "Dunes", "Heightmap") var preset := "Hills"
@export var heightmap: Texture2D
@export var height_range := Vector2(0., 45.)
@export_range(32, 1024, 32) var resolution := 128
@export_range(.05, 32.) var cell_m := 1.
@export_range(.01, 10.) var scale_factor := .1
@export var terrain_seed := 22
@export var base_height := 0.
@export var water_level := -100.
@export var open_edges := false
@export var hydraulic_erosion := false
@export var thermal_erosion := false
@export var sand_transport := true
@export var draw_water := true
@export var draw_rocks := true
@export var contact_waves := true
@export var wind_solver := true
@export var footprints := true
@export var gpu_atmosphere := true
@export var follow_camera := true
@export var climate_scale := 72.
@export_range(1., 30.) var ticks_per_second := 12.
var field := Field.new()
var motion := Motion.new()
var atmosphere := Atmosphere.new()
var sky: Node
var focus := Vector3.ZERO
var running := false
var paused := false
var elapsed := 0.
var clouds_elapsed := 0.
var rock_count := 0
var _textures: Dictionary = {}
var _rock_cache: Dictionary = {}
var _materials: Array[ShaderMaterial] = []
var _rocks: Node3D
var _particle_tex: ImageTexture
var _probe: Cubemap
var _fog: FogVolume
var _density: ImageTexture3D
var _old_fog: Dictionary = {}
var _wake: Texture2DArray
var _stone: ShaderMaterial
var _pending := false
var _initialized := false


func _ready() -> void:
	sky = get_node_or_null(elements_path)
	if not sky or not sky._active or DisplayServer.get_name() == "headless":
		return
	if not field.open(resolution, cell_m, Vector2(global_position.x, global_position.z)):
		push_error("ElementsLandscape requer RenderingDevice e uma resolução múltipla de 32")
		return
	running = true
	if preset == "Heightmap" and heightmap:
		field.import_heightmap(heightmap.get_image(), height_range.x, height_range.y)
	else:
		field.generate(preset, terrain_seed, base_height, scale_factor)
	field.fill_to(water_level)
	field.erosion = hydraulic_erosion
	field.thermal = thermal_erosion
	field.closed = not open_edges
	field.dust = sand_transport
	motion.setup(field)
	motion.air_enabled = wind_solver
	motion.trails_enabled = footprints
	motion.waves_enabled = contact_waves
	if gpu_atmosphere:
		atmosphere.setup(field.gpu)
	sky.simulation = self
	sky.ground = height_at
	_build()
	_step(0.)
	_publish()
	if draw_rocks:
		scatter()


func height_at(pos: Vector3) -> float:
	return field.sample(field.heights, Vector2(pos.x, pos.z), 2)


func _build() -> void:
	for water: bool in [false, true]:
		if water and not draw_water:
			continue
		var node := MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2.ONE * (resolution - 1) * cell_m
		plane.subdivide_width = resolution - 2
		plane.subdivide_depth = resolution - 2
		node.mesh = plane
		node.custom_aabb = AABB(
			Vector3(-plane.size.x / 2, -2000., -plane.size.y / 2),
			Vector3(plane.size.x, 4000., plane.size.y)
		)
		var mat := ShaderMaterial.new()
		mat.shader = LAND
		mat.set_shader_parameter("river", water)
		mat.set_shader_parameter("step_m", cell_m)
		if water:
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_materials.append(mat)
		node.material_override = mat
		add_child(node)
	_stone = ShaderMaterial.new()
	_stone.shader = ROCK
	for mat in _materials + [_stone]:
		mat.set_shader_parameter("length_m", resolution * cell_m)
		mat.set_shader_parameter("corner", field.origin)
	_update("normals", 256, Image.FORMAT_RGBA8, field.gpu.pixels("wave_normal"))
	set_paths([])


func _update(key: String, n: int, format: int, data: PackedByteArray) -> void:
	var image := Image.create_from_data(n, n, false, format, data)
	if _textures.has(key):
		_textures[key].update(image)
	else:
		_textures[key] = ImageTexture.create_from_image(image)
		for mat in _materials:
			mat.set_shader_parameter(key, _textures[key])
		if key == "packed_cover":
			_stone.set_shader_parameter(key, _textures[key])


func set_paths(routes: Array) -> bool:
	if not field.set_paths(routes):
		return false
	var n := mini(1024, resolution * 4)
	_update(
		"road",
		n,
		Image.FORMAT_RGBAF,
		field.gpu.kernel.path_mask(n, cell_m * resolution / n, field.origin)
	)
	return true


func scatter() -> void:
	if _rocks:
		_rocks.queue_free()
	_rocks = Node3D.new()
	add_child(_rocks)
	var groups: Dictionary = {}
	var origin := Vector2(global_position.x, global_position.z)
	var output := field.land(
		"scatter",
		{
			"x": origin.x,
			"z": origin.y,
			"radius": resolution * cell_m * .66,
			"talus": .30,
			"meadow": .05,
			"floor": .015,
			"seed": terrain_seed
		}
	)
	rock_count = 0
	for r in output.rocks:
		if r[1] < water_level - .35:
			continue
		var up := Vector3(r[6][0], r[6][1], r[6][2])
		var b := (
			Basis(Quaternion(Vector3.UP, Vector3.UP.lerp(up, .7).normalized()))
			* Basis.from_euler(Vector3(r[7][0], r[5], r[7][1]))
		)
		var p := Vector3(r[0], r[1] + r[4] * (.5 - r[8]) * .42, r[2])
		var key := int(r[3]) + (12 if r[4] > 1.25 else 0)
		if not groups.has(key):
			groups[key] = []
		groups[key].append(Transform3D(b.scaled(Vector3.ONE * r[4]), to_local(p)))
		rock_count += 1
	for k in groups:
		if not _rock_cache.has(k):
			_rock_cache[k] = field.rock_mesh(k % 12, k >= 12)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = _rock_cache[k]
		mm.instance_count = groups[k].size()
		for i in mm.instance_count:
			mm.set_instance_transform(i, groups[k][i])
		var batch := MultiMeshInstance3D.new()
		batch.multimesh = mm
		batch.material_override = _stone
		_rocks.add_child(batch)


func _process(dt: float) -> void:
	if not running or paused:
		return
	elapsed += dt
	if elapsed < 1. / ticks_per_second:
		return
	_step(minf(elapsed, .15))
	_publish()
	elapsed = 0.


func _step(dt: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam and follow_camera:
		focus = cam.global_position
	field.advance(dt, sky.state, dt * climate_scale, Vector2(-1., 0.), true)
	if cam:
		motion.precipitation_center = sky.fx.precipitation_anchor(cam)
	motion.step(dt, focus, sky.state, true)
	clouds_elapsed += dt
	if gpu_atmosphere and cam and (not _initialized or clouds_elapsed >= .4):
		atmosphere.step(
			cam.global_transform,
			cam.get_camera_projection(),
			sky.state,
			clouds_elapsed,
			sky.fx.flash
		)
		clouds_elapsed = 0.
		_pending = true


func _publish() -> void:
	field.refresh()
	motion.refresh()
	if motion.precip_enabled:
		var count := motion.active_particles
		if count > 0:
			var particles := Image.create_from_data(
				128,
				64,
				false,
				Image.FORMAT_RGBAF,
				field.gpu.rd.buffer_get_data(field.gpu.buffers.particles)
			)
			if not _particle_tex:
				_particle_tex = ImageTexture.create_from_image(particles)
			else:
				_particle_tex.update(particles)
			sky.fx.drops.set_shader_parameter("simulation", _particle_tex)
		sky.fx.drops.set_shader_parameter("active_count", count)
		sky.fx.simulated_count = count
	_update("bed", resolution, Image.FORMAT_RGF, field.heights.to_byte_array())
	_update("liquid", resolution, Image.FORMAT_RF, field.water.to_byte_array())
	_update("packed_cover", resolution, Image.FORMAT_RGBAF, field.cover.to_byte_array())
	_update("flow", resolution, Image.FORMAT_RGBAF, field.flow.to_byte_array())
	if footprints or not _initialized:
		_update("tracks", Motion.N, Image.FORMAT_RGBAH, field.gpu.pixels("tracks"))
	if contact_waves or not _initialized:
		var layers: Array[Image] = []
		for i in 3:
			var img := Image.create_from_data(
				Motion.N, Motion.N, false, Image.FORMAT_RGBAH, field.gpu.pixels("wake", i)
			)
			if _wake:
				_wake.update_layer(img, i)
			else:
				layers.append(img)
		if not _wake:
			_wake = Texture2DArray.new()
			_wake.create_from_images(layers)
			for mat in _materials:
				mat.set_shader_parameter("wake", _wake)
	if _pending:
		atmosphere.refresh()
		_publish_fog()
		_update("cloud", 256, Image.FORMAT_RF, atmosphere.shadow.to_byte_array())
		var faces: Array[Image] = []
		for i in 6:
			var face := Image.create_from_data(
				Atmosphere.FACE,
				Atmosphere.FACE,
				false,
				Image.FORMAT_RGBAH,
				field.gpu.pixels(atmosphere.probe_key, i)
			)
			if _probe:
				_probe.update_layer(face, i)
			else:
				faces.append(face)
		if not _probe:
			_probe = Cubemap.new()
			_probe.create_from_images(faces)
			sky.horizon.set_shader_parameter("cloud_probe", _probe)
		sky.horizon.set_shader_parameter("probe_gain", atmosphere.exposure * .54)
		for mat in _materials:
			mat.set_shader_parameter("shadows", true)
			mat.set_shader_parameter("shadow_origin", atmosphere.map_origin)
		_pending = false
	for mat in _materials:
		mat.set_shader_parameter("wind", sky.wind)
		mat.set_shader_parameter("focus", Vector2(focus.x, focus.z))
	_stone.set_shader_parameter("rain", sky.rain)
	_initialized = true


## Only the Forward+ renderer supports local fog volumes. Leave the far haze on Environment.
func _publish_fog() -> void:
	if RenderingServer.get_current_rendering_method() != "forward_plus":
		return
	var n := Atmosphere.FOG
	var bytes := field.gpu.pixels("density")
	var stride := n.x * n.y * 8
	if bytes.size() != stride * n.z:
		return
	var slices: Array[Image] = []
	for z in n.z:
		slices.append(
			Image.create_from_data(
				n.x, n.y, false, Image.FORMAT_RGBAH, bytes.slice(z * stride, (z + 1) * stride)
			)
		)
	if not _density:
		_density = ImageTexture3D.new()
		_density.create(Image.FORMAT_RGBAH, n.x, n.y, n.z, false, slices)
		_fog = FogVolume.new()
		_fog.size = Vector3(512., 128., 512.)
		var material := FogMaterial.new()
		material.density_texture = _density
		material.density = 1.
		_fog.material = material
		add_child(_fog)
		_old_fog = {
			"enabled": sky.env.volumetric_fog_enabled, "density": sky.env.volumetric_fog_density
		}
		if not _old_fog.enabled:
			sky.env.volumetric_fog_density = 0.
			sky.env.volumetric_fog_enabled = true
	else:
		_density.update(slices)
	_fog.global_position = atmosphere.pos + Vector3.UP * 32.


func _exit_tree() -> void:
	if is_instance_valid(sky) and sky.simulation == self:
		if sky.env and not _old_fog.is_empty():
			sky.env.volumetric_fog_enabled = _old_fog.enabled
			sky.env.volumetric_fog_density = _old_fog.density
		if sky.horizon:
			sky.horizon.set_shader_parameter("probe_gain", 0.)
			sky.horizon.set_shader_parameter("cloud_probe", null)
		if is_instance_valid(sky.fx):
			sky.fx.simulated_count = -1
			sky.fx.drops.set_shader_parameter("active_count", -1)
		sky.simulation = null
		sky.ground = Callable()
	field.close()
	running = false


func query(point: Vector2, half: Vector2, load_n: float) -> Dictionary:
	var d := field.query(point, half, load_n)
	d.trail_depth = motion.trail_depth(point)
	d.wave_height = motion.wave_at(point)
	var shadow := atmosphere.cloud_shadow_at(point)
	if is_finite(shadow):
		d.cloud_transmission = shadow
	return d
