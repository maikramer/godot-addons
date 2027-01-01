@tool
extends Node3D
class_name FloraForest3D

## Static station poses are independent of pooled mesh lifetimes. All coordinates
## are world metres. A tree with a notch, fruit picks or cuts leaves its batch.
signal tree_landed(id: String, at: Vector3)
signal tree_burnt(id: String)
signal tree_bucked(id: String, count: int)
signal fruit_fell(id: String, point: Vector3)
signal harvest(id: String, resource: String, amount: int)
signal generated(pool_key: String)
signal tree_mature(id: String)
const Lib = preload("res://addons/godot_flora/library.gd")
const Debris = preload("res://addons/godot_flora/debris.gd")
@export var lod_distances := Vector3(45, 110, 260)
## Shorten LOD ranges for small trees and wide fields of view.
@export var adaptive_lod := true
## Width in metres for spatial batches of the two most detailed LODs. Zero groups by model only.
@export_range(0., 256., 1., "or_greater") var batch_size := 0.
@export_range(0., .25) var lod_blend := .08
@export var view_radius := 680.
@export var shadow_radius := 90.
@export var collider_radius := 42.
@export var impostor_shadows := false
@export var impostor_elevation := 10.
@export var units_per_metre := 1.
@export_range(0., 1.) var year := .28
@export var wind := Vector2(.33, .08)
@export_range(0., 1.) var rain := 0.
@export_range(-1., 1.) var snow := -1.
@export var viewer: Node3D
@export var see_radius := 1.
@export var fade := Vector3(.35, .6, .9)
@export var day := 0.
@export var auto_shed := true
@export var pushers: Array[Node3D] = []
var library := Lib.new()
var index := FloraSpatialIndex.new()
var fire := FloraFireGrid.new()
var effects: Debris
var editor_focus := Vector3.INF
var species: Dictionary = {}
var records: Array[Dictionary] = []
var stations: Dictionary = {}
var roots := PackedVector3Array()
var active_ids := PackedInt32Array()
var pools: Dictionary = {}
var bodies: Dictionary = {}
var batches: Dictionary = {}
var actors: Dictionary = {}
var logs: Array[Dictionary] = []
var jobs: Dictionary = {}
var _dirty := true
var _timer := 0.
var _interval := 0.
var _fire_time := 0.
var _last_year := year
var _breeze := 0.
var _fruit_clock := 0.
var _fire_center := Vector2.ZERO
var _fire_size := 0.
var _burning := false
var _seed := RandomNumberGenerator.new()
var ground: Callable
var snow_at: Callable


func _ready() -> void:
	_seed.seed = 417
	if Engine.is_editor_hint():
		if not editor_focus.is_finite():
			set_process(false)
			return
		auto_shed = false
		collider_radius = 0.
	else:
		effects = Debris.new()
		add_child(effects)
		effects.floor_at = floor_at
	library.elevation = impostor_elevation
	library.weather_step(0., year, wind, rain, snow, [], Vector4.ZERO)


func _exit_tree() -> void:
	for job in jobs.values():
		WorkerThreadPool.wait_for_task_completion(job.id)
	jobs.clear()


func floor_at(p: Vector3) -> float:
	return ground.call(p) if ground.is_valid() else 0.


## Installs authored transforms verbatim. The same path drives editor previews.
func load_map(data: Dictionary, include_grove := true) -> void:
	species = data.species
	for item: Dictionary in data.stations:
		if item.get("grove", false) and not include_grove:
			continue
		var a: Array = item.q
		var basis := Basis(Quaternion(a[0], a[1], a[2], a[3]).normalized()).scaled_local(
			Lib.vec(item.scale)
		)
		var pose := Transform3D(basis, Lib.vec(item.p))
		plant(item.id, item.key, pose, int(item.variant), item)


func plant(
	id: String, kind: String, pose: Transform3D, variant := 0, opts: Dictionary = {}
) -> Dictionary:
	if not species.has(kind) or stations.has(id):
		return {}
	var s: Dictionary = opts.duplicate(true)
	s.merge(
		{
			"id": id,
			"key": kind,
			"pose": pose,
			"variant": variant,
			"pool": kind + "#" + str(variant),
			"progress": 0,
			"picked": [],
			"felled": -1.,
			"char": 0.,
			"heat": 0.,
			"shake": 0.,
			"snow_load": 0.,
			"lean": Vector2.RIGHT
		},
		true
	)
	s.merge({"look": 0, "condition": 0, "amount": 3, "resource": "wood", "hits": 3, "cut": .7})
	var dimensions := pose.basis.get_scale().abs()
	s.scale_factor = dimensions[dimensions.max_axis_index()]
	s.initial_condition = s.condition
	s.illness = float(s.condition) * .5
	s.target = s.illness
	s.glide = 0.
	s.under = (
		kind in ["forest_fern", "woodland_shrub", "alpine_juniper", "fern", "shrub", "juniper"]
		or s.get("bush", false)
	)
	records.append(s)
	stations[id] = s
	roots.append(pose.origin)
	_dirty = true
	return s


func scatter(
	area: Rect2,
	keys: Array,
	spacing: float,
	source_seed: int,
	weights: Array = [],
	density: Callable = Callable(),
	grove := 18.
) -> int:
	if keys.is_empty():
		return 0
	var r := library.kernel.generate(
		{
			"op": "scatter",
			"center": [area.get_center().x, area.get_center().y],
			"size": [area.size.x, area.size.y],
			"spacing": spacing,
			"weights": weights if not weights.is_empty() else keys.map(func(_k): return 1),
			"grove": grove,
			"seed": source_seed
		}
	)
	if r.has("error"):
		return 0
	if _dirty:
		index.reset(roots)
	var n := 0
	for i in int(r.count):
		var k := i * 6
		var data: PackedFloat32Array = r.points
		var pos := Vector3(data[k], 0., data[k + 1])
		if not index.nearby(pos, spacing).is_empty():
			continue
		if density.is_valid() and float(r.ids[i] & 65535) / 65536. >= float(density.call(pos)):
			continue
		var kind: String = keys[int(data[k + 4]) % keys.size()]
		if not species.has(kind):
			continue
		var v: int = (r.variants[i] & 0xffffffff) % maxi(1, int(species[kind].get("variants", 4)))
		var scale_value := data[k + 3] * units_per_metre
		pos.y = floor_at(pos)
		var pose := Transform3D(
			Basis(Vector3.UP, data[k + 2]).scaled(Vector3.ONE * scale_value), pos
		)
		if not plant("scatter-%d-%d" % [source_seed, r.ids[i]], kind, pose, v).is_empty():
			n += 1
	return n


func _options(s: Dictionary, op: String) -> Dictionary:
	var q: Dictionary = species[s.key].duplicate()
	q.variant = s.variant
	q.op = op
	return q


func _queue(s: Dictionary) -> void:
	if pools.has(s.pool) or jobs.has(s.pool) or jobs.size() >= 5:
		return
	jobs[s.pool] = library.submit(_options(s, "pool"))


func _publish() -> void:
	var budget := 3
	for key: String in jobs.keys():
		var job: Lib.Build = jobs[key]
		if not WorkerThreadPool.is_task_completed(job.id):
			continue
		WorkerThreadPool.wait_for_task_completion(job.id)
		jobs.erase(key)
		var model := library.finish(job.result, true)
		if model.is_empty():
			continue
		pools[key] = model
		generated.emit(key)
		_timer = 0.
		budget -= 1
		if budget <= 0:
			break


func _process(dt: float) -> void:
	if _dirty:
		index.reset(roots)
		_dirty = false
		_timer = 0.
	_publish()
	var camera := get_viewport().get_camera_3d()
	if Engine.is_editor_hint():
		camera = Engine.get_singleton("EditorInterface").get_editor_viewport_3d(0).get_camera_3d()
	if not camera:
		return
	var focus := editor_focus if editor_focus.is_finite() else camera.global_position
	var target := Vector4.ZERO
	if is_instance_valid(viewer):
		var p := viewer.global_position
		target = Vector4(p.x, p.y, p.z, see_radius * units_per_metre)
	var push: Array = []
	for node in pushers:
		if is_instance_valid(node):
			var p := node.global_position
			push.append(
				Vector4(p.x, p.y, p.z, float(node.get_meta("radius", .85)) * units_per_metre)
			)
	library.weather_step(dt, year, wind, rain, snow, push, target, fade)
	if year < _last_year - .5:
		for s in records:
			if not s.picked.is_empty():
				s.picked.clear()
				if s.felled < 0.:
					_individual(s)
	_last_year = year
	_update_fire(dt)
	_timer -= dt
	_interval += dt
	if _timer <= 0.:
		_timer = .13
		_stream(camera, focus, _interval)
		_interval = 0.
	_falling(dt)
	if auto_shed:
		_shedding(focus, dt)


func _stream(camera: Camera3D, focus: Vector3, dt: float) -> void:
	var groups: Dictionary = {}
	var span := batch_size * units_per_metre
	var season := Lib.seasons(year)
	var dormant := season.g >= 1. and season.a <= 0.
	var projection := Lib.lod_factor(camera) if adaptive_lod else 0.
	var close: Dictionary = {}
	var alive: Dictionary = {}
	active_ids = index.nearby(focus, view_radius * units_per_metre)
	for i in active_ids:
		var s := records[i]
		var distance := roots[i].distance_to(focus) / units_per_metre
		if distance > view_radius:
			continue
		if not pools.has(s.pool):
			_queue(s)
			continue
		var model: Dictionary = pools[s.pool]
		s.shake = maxf(0., s.shake - dt * 1.5)
		s.illness = move_toward(s.illness, s.target, dt / maxf(.001, s.glide))
		if snow_at.is_valid():
			var load_level: float = snow_at.call(roots[i])
			s.snow_load = lerpf(
				s.snow_load, load_level, 1. - exp(-dt / (4. if load_level > s.snow_load else 14.))
			)
		var custom := Color(
			s.look + s.illness * .5, s.snow_load, s.char + 2. * roundf(s.heat * 127.), s.shake
		)
		if s.felled >= 0. and day - s.felled >= 3.:
			s.felled = -1.
			s.progress = 0
			s.picked.clear()
			s.char = 0.
			_individual(s)
			tree_mature.emit(s.id)
		if s.felled >= 0. or s.progress > 0 or not s.picked.is_empty() or s.has("colors"):
			if not actors.has(s.id):
				_individual(s)
			if actors.has(s.id):
				alive[s.id] = true
				var a: Dictionary = actors[s.id]
				for material: ShaderMaterial in a.model.materials.values():
					material.set_shader_parameter(
						"individual", Vector4(custom.r, custom.g, custom.b, custom.a)
					)
				a.node.cast_shadow = 1 if distance < shadow_radius else 0
				if s.felled >= 0. and day - s.felled >= 1.:
					_sprout(s, a, day - s.felled - 1.)
		else:
			var d := (
				camera.size / units_per_metre
				if camera.projection == Camera3D.PROJECTION_ORTHOGONAL
				else distance
			)
			if projection > 0.:
				var extent: float = model.extent * s.scale_factor / units_per_metre
				d /= clampf(extent * projection, .4, 1.)
			var level := (
				int(d >= lod_distances.x)
				+ int(d >= lod_distances.y)
				+ int(lod_distances.z > 0. and d >= lod_distances.z)
			)
			level = mini(level, model.meshes.size() - 1)
			# A complementary screen-door mask avoids sorting transparent crowns.
			var blend := -1.
			var low := level
			if lod_blend > 0. and s.shake <= 0.:
				for boundary in mini(3, model.meshes.size() - 1):
					var threshold := lod_distances[boundary]
					if threshold > 0. and absf(d - threshold) < threshold * lod_blend:
						low = boundary
						blend = smoothstep(1. - lod_blend, 1. + lod_blend, d / threshold)
						break
			for pass_index in 2 if blend >= 0. else 1:
				level = low + pass_index
				if blend >= 0.:
					custom.a = -1. - 2. * pass_index - blend
				var shadow := distance < shadow_radius and (level < 3 or impostor_shadows)
				var key: String = s.pool + "@" + str(level) + str(int(shadow))
				# Godot culls a whole MultiMesh per view and shadow cascade.
				if level < 2 and span > 0.:
					key += ":%d:%d" % [floori(roots[i].x / span), floori(roots[i].z / span)]
				if not groups.has(key):
					var bare: bool = dormant and level < model.bare_meshes.size()
					var mesh: Mesh = model.bare_meshes[level] if bare else model.meshes[level]
					groups[key] = [mesh, shadow, [], []]
				groups[key][2].append(s.pose)
				groups[key][3].append(custom)
		if distance < collider_radius and not s.under:
			close[s.id] = true
			if not bodies.has(s.id):
				_collider(s, model)
	for id in bodies.keys():
		if not close.has(id):
			_remove_body(id)
	for id in actors.keys():
		if not alive.has(id):
			_remove_actor(id)
	for key in batches.keys():
		if not groups.has(key):
			batches[key].queue_free()
			batches.erase(key)
	for key in groups:
		var group: Array = groups[key]
		if not batches.has(key):
			var node := MultiMeshInstance3D.new()
			node.multimesh = MultiMesh.new()
			node.multimesh.transform_format = MultiMesh.TRANSFORM_3D
			node.multimesh.use_custom_data = true
			node.multimesh.mesh = group[0]
			node.cast_shadow = 1 if group[1] else 0
			add_child(node)
			node.global_transform = Transform3D.IDENTITY
			batches[key] = node
		var mm: MultiMesh = batches[key].multimesh
		if mm.mesh != group[0]:
			mm.mesh = group[0]
		var count: int = group[2].size()
		if mm.instance_count < count:
			mm.instance_count = count
		mm.visible_instance_count = count
		for j in count:
			mm.set_instance_transform(j, group[2][j])
			mm.set_instance_custom_data(j, group[3][j])


func _remove_body(id: String) -> void:
	if bodies.has(id):
		bodies[id].queue_free()
		bodies.erase(id)


static func capsule(body: PhysicsBody3D, a: Vector3, b: Vector3, r: float) -> void:
	if a.distance_to(b) < .001 or r <= 0:
		return
	var shape := CapsuleShape3D.new()
	shape.radius = r
	shape.height = a.distance_to(b) + r * 2.
	var hit := CollisionShape3D.new()
	hit.shape = shape
	hit.position = (a + b) * .5
	hit.quaternion = Quaternion(Vector3.UP, (b - a).normalized())
	body.add_child(hit)


func _collider(s: Dictionary, model: Dictionary) -> void:
	var body := StaticBody3D.new()
	body.set_meta("flora_id", s.id)
	var c: PackedFloat32Array = model.capsules
	var cut: float = s.cut / maxf(.001, s.pose.basis.y.length())
	for j in int(model.trunk):
		var k := j * 7
		var a := Vector3(c[k], c[k + 1], c[k + 2])
		var b := Vector3(c[k + 3], c[k + 4], c[k + 5])
		var r := c[k + 6]
		if s.felled >= 0.:
			if a.y >= cut:
				continue
			b.y = minf(b.y, cut)
			r = minf(r, cut * .5)
		capsule(body, a, b, r)
	add_child(body)
	body.global_transform = s.pose
	bodies[s.id] = body


func _remove_actor(id: String) -> void:
	if actors.has(id):
		actors[id].node.queue_free()
		actors.erase(id)


func _piece(s: Dictionary, op: String) -> Dictionary:
	var q := _options(s, op)
	q.cut = s.cut / maxf(.001, s.pose.basis.y.length())
	q.depth = .7 * float(s.progress) / maxi(1, s.hits)
	q.toward = [s.lean.x, s.lean.y]
	return library.build(q)


func _individual(s: Dictionary) -> void:
	_remove_actor(s.id)
	_timer = 0.
	if s.felled < 0. and s.progress == 0 and s.picked.is_empty() and not s.has("colors"):
		return
	var m := _piece(s, "stump" if s.felled >= 0. else ("notch" if s.progress > 0 else "tree"))
	if m.is_empty() or m.meshes.is_empty():
		return
	var node := MeshInstance3D.new()
	node.mesh = m.meshes[0]
	if m.materials.has(1):
		Lib.set_picked(m.materials[1], s.picked)
	if s.has("colors"):
		for mat: ShaderMaterial in m.materials.values():
			for key in s.colors:
				mat.set_shader_parameter(key, s.colors[key])
	add_child(node)
	node.global_transform = s.pose
	actors[s.id] = {"node": node, "model": m}


func _sprout(s: Dictionary, a: Dictionary, progress: float) -> void:
	var stage := floori(progress * 12.)
	if a.get("stage", -1) == stage:
		return
	a.stage = stage
	var q := _options(s, "tree")
	q.age = pools[s.pool].mature * (.06 + progress * .47)
	var m := library.build(q)
	if m.meshes.is_empty():
		return
	if not a.has("sprout"):
		a.sprout = MeshInstance3D.new()
		a.node.add_child(a.sprout)
	a.sprout.mesh = m.meshes[0]


func recolor(id: String, colors: Dictionary) -> void:
	var s: Dictionary = stations[id]
	if colors.is_empty():
		s.erase("colors")
	else:
		s.colors = colors
	_individual(s)


func condition(id: String, level: int, seconds := 2.) -> void:
	var s: Dictionary = stations[id]
	s.condition = clampi(level, 0, 2)
	s.target = s.condition * .5
	s.glide = seconds


func shake(id: String, strength := 1., leaves := 8) -> void:
	if not stations.has(id):
		return
	var s: Dictionary = stations[id]
	s.shake = strength
	if s.felled < 0. and pools.has(s.pool):
		effects.shed(s, pools[s.pool], leaves, year, wind)
	_timer = 0.


func gust(origin: Vector2, power := 1.2, speed := 18., width := 12.) -> void:
	library.gust = Vector4(origin.x, origin.y, width, power)
	library.gust_speed = speed
	var n := 0
	for i in index.nearby(Vector3(origin.x, 0, origin.y), 60.):
		if n >= 6:
			break
		if records[i].felled < 0.:
			shake(records[i].id, .45, 10)
			n += 1


func ripe(id: String) -> Array:
	var s: Dictionary = stations[id]
	var list := []
	var season := Lib.seasons(year)
	if not pools.has(s.pool) or season.a > 0. or s.felled >= 0. or s.char > .6:
		return list
	for fruit: Array in pools[s.pool].fruit_points:
		if not s.picked.has(int(fruit[0])) and float(fruit[3]) * .67 >= season.g:
			list.append(fruit)
	return list


func pick(id: String, at: Vector3, max_distance: float, drop := false) -> bool:
	var s: Dictionary = stations[id]
	var closest := []
	var point := Vector3.ZERO
	for fruit: Array in ripe(id):
		var p: Vector3 = s.pose * Lib.vec(fruit[1])
		var d := p.distance_to(at)
		if d <= max_distance:
			max_distance = d
			closest = fruit
			point = p
	if closest.is_empty():
		return false
	s.picked.append(int(closest[0]))
	_individual(s)
	if drop:
		effects.drop(s, pools[s.pool], closest, point)
		fruit_fell.emit(id, point)
	else:
		harvest.emit(id, "fruit", 1)
	return true


func collect(at: Vector3, radius := 2.) -> bool:
	var id := effects.collect(at, radius)
	if id.is_empty():
		return false
	harvest.emit(id, "fruit", 1)
	return true


func _shedding(focus: Vector3, dt: float) -> void:
	_breeze += dt
	_fruit_clock += dt
	var season := Lib.seasons(year)
	if _breeze > 3.5:
		_breeze = 0.
		if season.r > .15 and season.g < 1.:
			var limit := 3
			for i in index.nearby(focus, 36.):
				var s := records[i]
				if (
					limit > 0
					and s.felled < 0
					and pools.has(s.pool)
					and pools[s.pool].autumn != null
				):
					effects.shed(s, pools[s.pool], 3, year, wind)
					limit -= 1
	if _fruit_clock > 12.:
		_fruit_clock = 0.
		for i in index.nearby(focus, 44.):
			if _seed.randf() < .28 and pick(records[i].id, roots[i], 40., true):
				break


func ignite(point: Vector3, radius := 2.) -> void:
	if _fire_size <= 0. or Vector2(point.x, point.z).distance_to(_fire_center) > _fire_size * .48:
		for s in records:
			s.heat = 0.
		_fire_center = Vector2(point.x, point.z)
		_fire_size = 128. * units_per_metre
		fire.configure(_fire_center, _fire_size, 128)
		fire.refuel(roots, units_per_metre)
	fire.ignite(point, radius)
	_burning = true


func extinguish(point: Vector3, radius := 3.) -> void:
	fire.extinguish(point, radius)


func _update_fire(dt: float) -> void:
	if not _burning:
		return
	_fire_time += dt
	if _fire_time < .1:
		return
	_fire_time -= .1
	_burning = fire.step(wind, units_per_metre)
	for i in index.nearby(Vector3(_fire_center.x, 0, _fire_center.y), _fire_size * .72):
		var s := records[i]
		var sample := fire.sample(roots[i])
		if s.char < .95 and sample.x >= .95:
			tree_burnt.emit(s.id)
		s.char = maxf(s.char, sample.x)
		s.heat = sample.y


func chop(id: String, direction: Vector2) -> bool:
	if not stations.has(id):
		return false
	var s: Dictionary = stations[id]
	if s.under or s.felled >= 0. or not pools.has(s.pool):
		return false
	if direction.is_zero_approx():
		direction = Vector2.RIGHT
	var local: Vector3 = s.pose.basis.inverse() * Vector3(direction.x, 0., direction.y)
	s.lean = Vector2(local.x, local.z).normalized()
	s.progress += 1
	shake(id, 1., 14)
	if s.progress >= s.hits:
		s.felled = day
		_make_log(s, direction.normalized())
		_remove_body(id)
		harvest.emit(id, s.resource, s.amount)
	_individual(s)
	return true


func _make_log(s: Dictionary, direction: Vector2, low := -1., high := -1.) -> Dictionary:
	var size_y: float = s.pose.basis.y.length()
	var cut: float = s.cut / size_y if low < 0. else low
	var top: float = pools[s.pool].height if high < 0. else high
	var q := _options(s, "fallen" if high < 0. else "log")
	q.cut = cut
	q.top = top
	var m := library.build(q)
	if m.meshes.is_empty():
		return {}
	if m.materials.has(1):
		Lib.set_picked(m.materials[1], s.picked)
	for mat: ShaderMaterial in m.materials.values():
		mat.set_shader_parameter("lying", true)
	var body := RigidBody3D.new()
	body.freeze = true
	var length := maxf(.1, (top - cut) * size_y)
	var radius := maxf(.025, m.radius * size_y * .8)
	body.mass = clampf(600. * PI * radius * radius * length, 1., 800.)
	var center: float = (cut + top) * .5
	var mesh := MeshInstance3D.new()
	mesh.mesh = m.meshes[0]
	mesh.transform = Transform3D(
		Basis.from_scale(s.pose.basis.get_scale()), Vector3.DOWN * center * size_y
	)
	body.add_child(mesh)
	var half := maxf(.01, length * .5 - radius)
	capsule(body, Vector3.DOWN * half, Vector3.UP * half, radius)
	body.set_meta("timber", s.id)
	body.contact_monitor = true
	body.max_contacts_reported = 4
	body.continuous_cd = true
	add_child(body)
	var anchor: Vector3 = s.pose * Vector3(0, cut, 0)
	var pose := Transform3D(s.pose.basis.orthonormalized(), s.pose * Vector3(0, center, 0))
	body.global_transform = pose
	var state := {
		"id": s.id,
		"body": body,
		"angle": 0.,
		"speed": .24,
		"direction": direction,
		"pivot": anchor,
		"start": pose,
		"low": cut,
		"high": top,
		"segment": high >= 0.,
		"landed": false,
		"free": false,
		"length": length,
		"radius": radius,
		"hits": 0
	}
	logs.append(state)
	return state


func _falling(dt: float) -> void:
	for log_item in logs:
		if log_item.landed:
			continue
		var b: RigidBody3D = log_item.body
		if not log_item.free:
			var axis := Vector3(log_item.direction.y, 0., -log_item.direction.x)
			log_item.speed += (
				dt * 14.715 / maxf(.3, log_item.length) * maxf(.12, sin(log_item.angle))
			)
			log_item.angle += dt * log_item.speed
			var rot := Basis(axis, log_item.angle)
			b.global_transform = Transform3D(
				rot * log_item.start.basis,
				log_item.pivot + rot * (log_item.start.origin - log_item.pivot)
			)
			if log_item.angle > .74:
				log_item.free = true
				b.freeze = false
				b.angular_velocity = axis * log_item.speed
				b.linear_velocity = b.angular_velocity.cross(b.global_position - log_item.pivot)
		else:
			var end: Vector3 = b.global_position + b.global_basis.y * (log_item.length * .45)
			if b.get_contact_count() > 0 or end.y <= floor_at(end) + log_item.radius:
				log_item.landed = true
				tree_landed.emit(log_item.id, end)
				for i in index.nearby(end, 9.):
					shake(records[i].id, .46, 5)


func buck(idx: int, segment_length := 2.) -> int:
	if idx < 0 or idx >= logs.size() or segment_length < .3:
		return 0
	var log_item := logs[idx]
	if not log_item.landed:
		return 0
	var s: Dictionary = stations[log_item.id]
	var whole: RigidBody3D = log_item.body
	var pieces := clampi(ceili(log_item.length / segment_length), 1, 32)
	var delta: float = (log_item.high - log_item.low) / pieces
	var count := 0
	for j in pieces:
		var piece := _make_log(
			s, log_item.direction, log_item.low + delta * j, log_item.low + delta * (j + 1)
		)
		if piece.is_empty():
			continue
		var offset: Vector3 = whole.global_basis.y * log_item.length * ((j + .5) / pieces - .5)
		piece.body.global_transform = Transform3D(
			whole.global_basis, whole.global_position + offset
		)
		piece.free = true
		piece.landed = true
		piece.body.freeze = false
		piece.body.angular_velocity = whole.angular_velocity
		piece.body.linear_velocity = whole.linear_velocity + whole.angular_velocity.cross(offset)
		count += 1
	if count > 0:
		whole.queue_free()
		logs.remove_at(idx)
		tree_bucked.emit(s.id, count)
	return count


func extract(idx: int) -> bool:
	if idx < 0 or idx >= logs.size() or not logs[idx].landed:
		return false
	var piece := logs[idx]
	piece.hits += 1
	if piece.hits < clampi(ceili(piece.length * piece.radius * 1.5), 1, 6):
		return false
	var s: Dictionary = stations[piece.id]
	harvest.emit(
		s.id,
		s.resource,
		maxi(1, roundi(float(s.amount) * (piece.high - piece.low) / pools[s.pool].height))
	)
	piece.body.queue_free()
	logs.remove_at(idx)
	return true


const SAVED_FIELDS = [
	"progress",
	"felled",
	"char",
	"heat",
	"lean",
	"picked",
	"condition",
	"illness",
	"target",
	"glide",
	"colors"
]


func save_state(path: String) -> Error:
	var changes := {}
	for s in records:
		if (
			s.progress > 0
			or s.char > 0.
			or s.condition != s.initial_condition
			or s.glide > 0.
			or s.has("colors")
			or not s.picked.is_empty()
		):
			var row := {}
			for key in SAVED_FIELDS:
				if s.has(key):
					row[key] = s[key]
			changes[s.id] = row
	var timber := []
	for state in logs:
		var row := state.duplicate()
		var b: RigidBody3D = row.body
		row.erase("body")
		row.pose = b.global_transform
		row.velocity = b.linear_velocity
		row.spin = b.angular_velocity
		timber.append(row)
	var save_file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if not save_file:
		return FileAccess.get_open_error()
	save_file.store_var(
		{
			"schema": 1,
			"changes": changes,
			"day": day,
			"year": year,
			"logs": timber,
			"fire": fire.snapshot(),
			"fire_origin": _fire_center,
			"fire_size": _fire_size,
			"burning": _burning
		},
		false
	)
	save_file.flush()
	var err := save_file.get_error()
	save_file.close()
	if err != OK:
		return err
	return DirAccess.rename_absolute(path + ".tmp", path)


func load_state(path: String) -> bool:
	var f := FileAccess.open(path, FileAccess.READ)
	if not f or f.get_length() > 64000000:
		return false
	var data: Variant = f.get_var(false)
	if (
		not data is Dictionary
		or data.get("schema") != 1
		or not data.get("changes") is Dictionary
		or not data.get("logs") is Array
	):
		return false
	if not data.has_all(["day", "year", "fire_size", "fire_origin", "burning", "fire"]):
		return false
	for row in data.changes.values():
		if not row is Dictionary:
			return false
		for key in row:
			if not key in SAVED_FIELDS:
				return false
	for row in data.logs:
		if (
			not row is Dictionary
			or row.has("body")
			or not row.has_all(["direction", "low", "high", "segment", "free", "velocity", "spin"])
			or not stations.has(row.get("id"))
			or not row.get("pose") is Transform3D
		):
			return false
	for item in effects.fruit:
		item.node.queue_free()
	effects.fruit.clear()
	effects.leaves.clear()
	for piece in logs:
		piece.body.queue_free()
	logs.clear()
	for key in actors.keys():
		_remove_actor(key)
	for key in bodies.keys():
		_remove_body(key)
	for s in records:
		s.progress = 0
		s.felled = -1.
		s.char = 0.
		s.heat = 0.
		s.picked = []
		s.erase("colors")
		s.condition = s.get("initial_condition", 0)
		s.target = s.condition * .5
		s.illness = s.target
		s.glide = 0.
		if data.changes.has(s.id):
			s.merge(data.changes[s.id], true)
	day = data.day
	year = data.year
	_last_year = year
	_fire_size = data.fire_size
	_fire_center = data.fire_origin
	_burning = data.burning
	if _fire_size > 0.:
		fire.configure(_fire_center, _fire_size, 128)
		fire.refuel(roots, units_per_metre)
		fire.restore(data.fire)
	for row in data.logs:
		var s: Dictionary = stations[row.id]
		if not pools.has(s.pool):
			pools[s.pool] = library.build(_options(s, "pool"), true)
		var piece := _make_log(s, row.direction, row.low, row.high if row.segment else -1.)
		if piece.is_empty():
			continue
		piece.merge(row, true)
		var body: RigidBody3D = piece.body
		body.global_transform = row.pose
		body.freeze = not row.free
		body.linear_velocity = row.velocity
		body.angular_velocity = row.spin
	_timer = 0.
	return true
