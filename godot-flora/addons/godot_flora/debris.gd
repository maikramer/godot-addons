extends Node3D

var shapes: Dictionary = {}
var floor_at: Callable
var limit := 1024
var leaves: Array[Dictionary] = []
var fruit: Array[Dictionary] = []
var draw: MultiMeshInstance3D
var rng := RandomNumberGenerator.new()
const Lib = preload("res://addons/godot_flora/library.gd")


func _ready() -> void:
	rng.seed = 657
	draw = MultiMeshInstance3D.new()
	var m := MultiMesh.new()
	m.transform_format = MultiMesh.TRANSFORM_3D
	m.use_colors = true
	var leaf := QuadMesh.new()
	leaf.size = Vector2(.095, .19)
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	leaf.material = mat
	m.mesh = leaf
	m.instance_count = limit
	m.visible_instance_count = 0
	draw.multimesh = m
	add_child(draw)
	draw.global_transform = Transform3D.IDENTITY


func shed(s: Dictionary, tree: Dictionary, count: int, year: float, wind: Vector2) -> void:
	if not tree.has("leaves") or tree.leaves.is_empty():
		return
	var hue := Lib.rgb(tree.leaf)
	if tree.autumn != null:
		hue = hue.lerp(Lib.rgb(tree.autumn), Lib.seasons(year).r)
	if tree.bloom != null:
		hue = hue.lerp(Lib.rgb(tree.bloom), Lib.seasons(year).a)
	for i in mini(limit - leaves.size(), count):
		var pos: Vector3 = s.pose * tree.leaves[rng.randi_range(0, tree.leaves.size() - 1)]
		var speed := Vector3(
			wind.x + rng.randf_range(-.5, .5),
			-rng.randf_range(.55, 1.3),
			wind.y + rng.randf_range(-.5, .5)
		)
		leaves.append(
			{
				"p": pos,
				"v": speed,
				"age": 0.,
				"floor": floor_at.call(pos),
				"color": hue,
				"spin": rng.randf() * 6.28
			}
		)


func drop(s: Dictionary, tree: Dictionary, item: Array, point: Vector3) -> void:
	var node := MeshInstance3D.new()
	if not shapes.has(tree.fruit_shape):
		var data := FloraKernel.new().generate({"op": "fruit", "shape": tree.fruit_shape})
		var mesh := ArrayMesh.new()
		var arrays: Array = data.surfaces[0]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		shapes[tree.fruit_shape] = [mesh, data.aspect]
	var shape: Array = shapes[tree.fruit_shape]
	var radius := maxf(.02, float(item[2]) * s.pose.basis.get_scale().x)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Lib.rgb(tree.fruit)
	node.mesh = shape[0]
	node.material_override = mat
	node.scale = Vector3(radius, radius * shape[1], radius)
	add_child(node)
	node.global_position = point
	fruit.append(
		{
			"id": s.id,
			"node": node,
			"v": Vector3(.53, .15, -.35),
			"rest": 0.,
			"r": node.scale.y,
			"shape": tree.fruit_shape
		}
	)


func collect(at: Vector3, radius: float) -> String:
	for i in fruit.size():
		var v := fruit[i]
		if v.node.global_position.distance_to(at) <= radius:
			fruit.remove_at(i)
			v.node.queue_free()
			return v.id
	return ""


func _process(dt: float) -> void:
	for i in range(leaves.size() - 1, -1, -1):
		var v := leaves[i]
		v.age += dt
		if v.age > 25.:
			leaves.remove_at(i)
			continue
		if v.p.y > v.floor + .028:
			v.spin += dt * 3.
			v.p += dt * (v.v + Vector3(.5 * cos(v.spin), 0., .52 * sin(v.spin)))
			if int(v.age * 5.) != int((v.age - dt) * 5.):
				v.floor = floor_at.call(v.p)
		else:
			v.p.y = v.floor + .028
	for i in leaves.size():
		var v := leaves[i]
		var rot := Basis.from_euler(
			Vector3(PI * .5, v.spin, 0.) if v.p.y <= v.floor + .029 else Vector3(v.spin, v.spin, .5)
		)
		draw.multimesh.set_instance_transform(i, Transform3D(rot, v.p))
		draw.multimesh.set_instance_color(i, v.color)
	draw.multimesh.visible_instance_count = leaves.size()
	for i in range(fruit.size() - 1, -1, -1):
		var v := fruit[i]
		if v.rest > 0.:
			v.rest += dt
			if v.rest >= 60.:
				v.node.queue_free()
				fruit.remove_at(i)
			continue
		v.v.y -= 9.81 * dt
		var p: Vector3 = v.node.global_position + v.v * dt
		var floor_y: float = floor_at.call(p) + v.r
		if p.y <= floor_y:
			p.y = floor_y
			v.v *= Vector3(.55, -.36, .55)
			if v.v.y < .35:
				v.rest = .01
		v.node.global_position = p
