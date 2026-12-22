@tool
extends Node3D
class_name GrassField3D
## World-space ground cover. A worker only receives immutable scatter settings
## and a thread-safe height provider. All rendering resources stay on main.
const Blades = preload("blades.gd")
const Tracks = preload("tracks.gd")
const ShaderSource = preload("grass.gdshader")
const TILE := 12
const RADII := [40., 70., 100., 150.]
const DENSITY := [.6, .8, 1., 1.]
const LIMITS := [100000, 280000, 520000, 1200000]
const MAX_WORKERS := 4

@export var enabled := true
@export_enum("Low", "Medium", "High", "Ultra") var quality := 1:
	set(v):
		quality = clampi(v, 0, 3)
		rebuild = true
@export_range(0., 4.) var density := 1.:
	set(v):
		density = clampf(v, 0., 4.)
		rebuild = true
@export var shadows := true:
	set(v):
		shadows = v
		last_focus = Vector3.INF
@export var seed := 17:
	set(v):
		seed = v
		rebuild = true
@export var preset := "FLOWERING_MEADOW":
	set(v):
		preset = v
		rebuild = true
@export var wind := Vector2(.32, .05)
@export_range(0., 4.) var wind_scale := 1.
@export_range(0., 1.) var gust_pulse := 0.
@export var tint := Vector3.ONE
@export_range(0., 1.) var snow := 0.
@export_range(.1, 10.) var recovery := 1.5
@export_range(1, 4) var tiles_per_frame := 4
@export var preview_in_editor := true
## Optional host preview. Never serialize trial values into the field.
var preview_weather: Dictionary = {}
var gust_front := Vector4.ZERO
var _wind_phase := 0.
var sample_grid: Callable
var style_map: Dictionary = {}
var mask := PackedByteArray()
## World XZ cell -> coverage and palette index. A new layout owns a snapshot.
@export_storage var paint: Dictionary = {}:
	set(value):
		paint = value
		rebuild = true
var scatter: GrassScatter
var material: ShaderMaterial
var tracks := Tracks.new()
var meshes: Array[ArrayMesh] = []
var radius := 70.
var jobs: Dictionary = {}
var tiles: Dictionary = {}
var wanted: Dictionary = {}
var pending: Array[Vector2i] = []
var last_focus := Vector3.INF
var last_ortho := false
var rebuild := true
var selected_count := 0
var generated := 0
var _elapsed := 0.
var _active := false
var _dirty: Dictionary = {}
var _limits: Dictionary = {}
var resident_instances := 0


class Job:
	var scatter: GrassScatter
	var grid: Callable
	var origin: Vector2i
	var density: float
	var seed: int
	var rank_limit: float
	var task: int
	var result: Array = []
	var canceled := false

	func run() -> void:
		var heights := PackedFloat32Array()
		if grid.is_valid():
			heights = grid.call(origin - Vector2i.ONE, TILE + 3)
		else:
			heights.resize((TILE + 3) * (TILE + 3))
		result = scatter.tile(origin, heights, density, seed, rank_limit)


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY


func _exit_tree() -> void:
	_clear()
	for job: Job in jobs.values():
		WorkerThreadPool.wait_for_task_completion(job.task)
	jobs.clear()


func _clear() -> void:
	for key: Vector2i in tiles.keys():
		_drop(key)
	for job: Job in jobs.values():
		job.canceled = true
	wanted.clear()
	pending.clear()
	_dirty.clear()
	last_focus = Vector3.INF
	selected_count = 0
	_active = false


func _drop(key: Vector2i) -> void:
	for batch: MultiMeshInstance3D in tiles.get(key, []):
		resident_instances -= batch.multimesh.instance_count
		batch.queue_free()
	tiles.erase(key)
	_limits.erase(key)


func _configure() -> bool:
	_clear()
	rebuild = false
	var config := style_map
	if config.is_empty():
		if _presets.is_empty():
			_presets = JSON.parse_string(
				FileAccess.get_file_as_string("res://addons/godot_grass/presets.json")
			)
		if not _presets.has(preset):
			push_warning("Unknown grass preset: " + preset)
			return false
		config = {"styles": [_presets[preset]]}
	source_styles = config.styles
	var styles := Inspector.apply(source_styles, palette_edits)
	if Engine.is_editor_hint():
		notify_property_list_changed()
	scatter = GrassScatter.new()
	if not scatter.configure(
		styles, config.get("plots", []), mask, config.get("side", 0), config.get("cell", 4.), paint
	):
		push_error("Invalid grass mask, plot or palette")
		scatter = null
		return false
	material = ShaderMaterial.new()
	material.shader = ShaderSource
	material.set_shader_parameter("palette", Blades.palette(styles))
	material.set_shader_parameter("tracks", tracks.texture)
	radius = RADII[quality]
	material.set_shader_parameter("radius", radius)
	meshes.clear()
	for rows: int in [5 if quality == 1 else 7, 3, 1]:
		meshes.append(Blades.mesh(rows, false))
		meshes.append(Blades.mesh(rows, true))
	return true


func invalidate(a: Vector3, b: Vector3, brush_radius: float) -> void:
	var rect := Rect2(Vector2(a.x, a.z), Vector2.ZERO).expand(Vector2(b.x, b.z)).grow(
		brush_radius + 2.
	)
	for key: Vector2i in wanted:
		if not rect.intersects(Rect2(Vector2(key), Vector2.ONE * TILE)):
			continue
		if jobs.has(key):
			jobs[key].canceled = true
		_dirty[key] = Time.get_ticks_msec() + 600


func _select(focus: Vector3, ortho: bool) -> void:
	last_focus = focus
	last_ortho = ortho
	material.set_shader_parameter("ortho", ortho)
	var pos := Vector2(focus.x, focus.z)
	var center := Vector2i((pos / TILE).floor()) * TILE
	var n := ceili(radius / TILE) + 1
	var distance: Dictionary = {}
	for z in range(-n, n + 1):
		for x in range(-n, n + 1):
			var key := center + Vector2i(x, z) * TILE
			var d := pos.distance_to(Vector2(key) + Vector2.ONE * (TILE * .5))
			if d < radius + 9.:
				distance[key] = d
	var order := distance.keys()
	order.sort_custom(func(a, b): return distance[a] < distance[b])
	wanted.clear()
	pending.clear()
	for key: Vector2i in order:
		wanted[key] = distance[key]
		if jobs.has(key) or _dirty.has(key):
			continue
		# Four capacity levels. Expand before the next band, shrink late
		# to keep walks along a tile boundary from constantly rescheduling.
		var current: float = _limits.get(key, 0.)
		var required := _capacity(distance[key], 11.)
		if current < required or current > _capacity(distance[key], 22.):
			pending.append(key)
	for key: Vector2i in tiles.keys():
		if not wanted.has(key):
			_drop(key)
	for key: Vector2i in jobs:
		if not wanted.has(key):
			jobs[key].canceled = true
	_refresh()


static func falloff(d: float, r: float) -> float:
	var t := d / r
	var mid := 1. - .5 * clampf((d - .1 * r + 2.) * .25, 0., 1.)
	var outer := 1. - .5 * clampf((t - .2) / .3, 0., 1.) - .35 * clampf((t - .5) / .4, 0., 1.)
	return mid * outer * clampf((1. - t) * 10., 0., 1.)


func _capacity(distance: float, padding: float) -> float:
	if last_ortho:
		return 1.
	var need := falloff(maxf(0., distance - padding), radius)
	for limit: float in [.125, .25, .5, 1.]:
		if need <= limit:
			return limit
	return 1.


func _refresh() -> void:
	selected_count = 0
	for key: Vector2i in wanted:
		if not tiles.has(key):
			continue
		var d: float = wanted[key]
		var lod := 1 if last_ortho else (0 if d < radius * .2 else (1 if d < radius * .5 else 2))
		var fraction := 1. if last_ortho else falloff(maxf(0., d - 10.), radius)
		for batch: MultiMeshInstance3D in tiles[key]:
			var mm := batch.multimesh
			var next := meshes[lod * 2 + int(batch.get_meta("flower"))]
			if mm.mesh != next:
				mm.mesh = next
			var part := minf(1., fraction / maxf(_limits[key], .001))
			var count := mini(ceili(mm.instance_count * part), LIMITS[quality] - selected_count)
			if mm.visible_instance_count != count:
				mm.visible_instance_count = count
			batch.visible = count > 0
			var cast := shadows and quality > 0 and (lod == 0 or quality == 3)
			batch.cast_shadow = (
				GeometryInstance3D.SHADOW_CASTING_SETTING_ON
				if cast
				else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			)
			selected_count += count


func _publish(job: Job) -> void:
	var key := job.origin
	_drop(key)
	tiles[key] = []
	_limits[key] = job.rank_limit
	if job.result.size() != 3:
		push_error("Invalid grass terrain grid at " + str(key))
		return
	var limits: Vector2 = job.result[2]
	for i in 2:
		var buffer: PackedFloat32Array = job.result[i]
		if buffer.is_empty():
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = meshes[i]
		mm.custom_aabb = AABB(
			Vector3(-2, limits.x - 1., -2), Vector3(TILE + 4, limits.y - limits.x + 2., TILE + 4)
		)
		mm.instance_count = buffer.size() / 16
		mm.buffer = buffer
		resident_instances += mm.instance_count
		var batch := MultiMeshInstance3D.new()
		batch.multimesh = mm
		batch.set_meta("flower", i)
		batch.material_override = material
		batch.position = Vector3(key.x, 0, key.y)
		add_child(batch, false, Node.INTERNAL_MODE_BACK)
		tiles[key].append(batch)
	generated += 1


func _pump() -> void:
	var published := 0
	for key: Vector2i in jobs.keys():
		var job: Job = jobs[key]
		if not WorkerThreadPool.is_task_completed(job.task):
			continue
		WorkerThreadPool.wait_for_task_completion(job.task)
		jobs.erase(key)
		if not wanted.has(key):
			continue
		if job.canceled:
			if not _dirty.has(key) and not pending.has(key):
				pending.append(key)
			continue
		_publish(job)
		published += 1
		if published >= tiles_per_frame:
			break
	if published:
		_refresh()
	for key: Vector2i in _dirty.keys():
		if Time.get_ticks_msec() < _dirty[key] or jobs.has(key):
			continue
		_dirty.erase(key)
		if wanted.has(key):
			_limits[key] = 0.
			if not pending.has(key):
				pending.push_front(key)
	while jobs.size() < MAX_WORKERS and not pending.is_empty():
		var key: Vector2i = pending.pop_front()
		if jobs.has(key) or _dirty.has(key):
			continue
		var job := Job.new()
		job.origin = key
		job.scatter = scatter
		job.grid = sample_grid
		job.density = density * DENSITY[quality]
		job.seed = seed
		job.rank_limit = _capacity(wanted[key], 16.)
		jobs[key] = job
		job.task = WorkerThreadPool.add_task(job.run, false, "Grass • tile")


func trample(pos: Vector3, r: float = .45, strength: float = .9) -> void:
	tracks.stamp(Vector2(pos.x, pos.z), r, clampf(strength, 0., 1.))


func _interactors(focus: Vector3) -> void:
	for actor: Node3D in get_tree().get_nodes_in_group("grass_tramplers"):
		var at := actor.global_position
		if (
			not actor.is_visible_in_tree()
			or absf(at.x - focus.x) > 18.
			or absf(at.z - focus.z) > 18.
		):
			continue
		var r := .45
		if actor is CollisionObject3D:
			for child in actor.get_children():
				if child is CollisionShape3D and not child.disabled and child.shape:
					var shape: Shape3D = child.shape
					if (
						shape is CapsuleShape3D
						or shape is CylinderShape3D
						or shape is SphereShape3D
					):
						r = shape.radius
					elif shape is BoxShape3D:
						r = maxf(shape.size.x, shape.size.z) * .5
					r *= maxf(child.global_basis.x.length(), child.global_basis.z.length())
					break
		if sample_grid.is_valid():
			var ground: PackedFloat32Array = sample_grid.call(
				Vector2i(roundi(at.x), roundi(at.z)), 1
			)
			if (
				ground.is_empty()
				or not is_finite(ground[0])
				or absf(at.y - ground[0]) > actor.get_meta("grass_max_height", 1.)
			):
				continue
		trample(at, actor.get_meta("grass_radius", r), actor.get_meta("grass_strength", .9))


func _process(dt: float) -> void:
	if (
		not enabled
		or not is_visible_in_tree()
		or density <= 0.
		or (Engine.is_editor_hint() and not preview_in_editor)
	):
		if _active:
			_clear()
		if not jobs.is_empty():
			_pump()
		return
	var cam := get_viewport().get_camera_3d()
	if Engine.is_editor_hint():
		cam = Engine.get_singleton("EditorInterface").get_editor_viewport_3d(0).get_camera_3d()
	if not cam:
		return
	if _edit_due and Time.get_ticks_msec() >= _edit_due:
		rebuild = true
		_edit_due = 0
	if rebuild and not _configure():
		enabled = false
		return
	_active = true
	var focus := cam.global_position
	var ortho := cam.projection == Camera3D.PROJECTION_ORTHOGONAL
	if focus.distance_squared_to(last_focus) > 1. or ortho != last_ortho:
		_select(focus, ortho)
	if not jobs.is_empty() or not pending.is_empty() or not _dirty.is_empty():
		_pump()
	_elapsed += dt
	if _elapsed >= 1. / 30.:
		_interactors(focus)
		tracks.update(Vector2(focus.x, focus.z), _elapsed, recovery)
		material.set_shader_parameter("tracks_origin", Vector2(tracks.origin) * Tracks.STEP)
		_elapsed = 0.
	# Integrate speed, so changing wind at noon cannot teleport the wave
	# several kilometres as TIME * instantaneous_speed would.
	var breeze: Vector2 = preview_weather.get("wind",wind)
	var pulse: float = preview_weather.get("pulse",gust_pulse)
	var power := minf(1., breeze.length())
	var speed := minf(14., 3.4 + 8.6 * power + 3. * pulse)
	_wind_phase = fposmod(_wind_phase + dt * speed / (26. - 16. * power), 25.)
	material.set_shader_parameter("wind_phase", _wind_phase)
	material.set_shader_parameter("gust_front", gust_front)
	material.set_shader_parameter("wind", breeze)
	material.set_shader_parameter("wind_scale", wind_scale)
	material.set_shader_parameter("gust_pulse", pulse)
	material.set_shader_parameter("tint", preview_weather.get("tint",tint))
	material.set_shader_parameter("snow", preview_weather.get("snow",snow))


func stats() -> Dictionary:
	return {
		"enabled": enabled,
		"radius": radius,
		"resident": resident_instances,
		"tiles": tiles.size(),
		"jobs": jobs.size(),
		"queue": pending.size() + _dirty.size(),
		"instances": selected_count,
		"generated": generated,
		"tracks": tracks.cells.size()
	}


# The imported JSON stays read-only. Only artist edits are serialized into the scene.
const Inspector = preload("inspector.gd")
@export_group("Palette")
@export var style_index := 0:
	set(v):
		style_index = maxi(0, v)
		plant_index = 0
		notify_property_list_changed()
@export var plant_index := 0:
	set(v):
		plant_index = maxi(0, v)
		notify_property_list_changed()
@export_storage var palette_edits: Dictionary = {}
var source_styles: Array = []
var _edit_due := 0
var _presets: Dictionary = {}


func _validate_property(property: Dictionary) -> void:
	if property.name == "preset":
		if not style_map.is_empty():
			property.usage = PROPERTY_USAGE_STORAGE
		elif not _presets.is_empty():
			property.hint = PROPERTY_HINT_ENUM
			property.hint_string = ",".join(_presets.keys())
	if property.name in ["style_index", "plant_index"]:
		property.usage = PROPERTY_USAGE_EDITOR
		var count := source_styles.size()
		if property.name == "plant_index" and style_index < count:
			count = source_styles[style_index].plants.size()
		property.hint = PROPERTY_HINT_RANGE
		property.hint_string = "0,%d,1" % maxi(0, count - 1)


func _get_property_list() -> Array[Dictionary]:
	return Inspector.fields(source_styles, style_index, plant_index)


func _get(property: StringName) -> Variant:
	if not String(property).begins_with("style_") or not "/" in String(property):
		return null
	if palette_edits.has(String(property)):
		return palette_edits[String(property)]
	return Inspector.read(source_styles, property)


func _set(property: StringName, value: Variant) -> bool:
	if not String(property).begins_with("style_") or not "/" in String(property):
		return false
	var original: Variant = Inspector.read(source_styles, property)
	if original == null:
		return false
	if original == value:
		palette_edits.erase(String(property))
	else:
		palette_edits[String(property)] = value
	_edit_due = Time.get_ticks_msec() + 180
	return true


func _property_can_revert(property: StringName) -> bool:
	return palette_edits.has(String(property))


func _property_get_revert(property: StringName) -> Variant:
	return Inspector.read(source_styles, property)
