@tool
class_name Fence3D
extends Path3D
## Straight spans between Curve3D control points. Generated children are never saved.

signal rebuilt
const Materials = preload("materials.gd")
@export_enum("pasture_rail", "paddock_3rail", "plank_board", "picket", "palisade", "wattle", "lattice", "crossbuck", "rope", "gate")
var style := "pasture_rail":
	set(value):
		style = value
		refresh()
@export var closed := false:
	set(value):
		closed = value
		refresh()
@export_enum("terrain", "points") var follow := "terrain":
	set(value):
		follow = value
		refresh()
@export_enum("segment", "posts", "none") var collider := "segment":
	set(value):
		collider = value
		refresh()
@export_range(0, 150, 0.5, "degrees") var open_degrees := 0.0:
	set(value):
		open_degrees = clampf(value, 0, 150)
		if is_instance_valid(leaf):
			leaf.rotation.y = -deg_to_rad(open_degrees)
## Optional FenceSpec fields. Omitted values inherit the preset.
@export var overrides := {}:
	set(value):
		overrides = value
		refresh()
@export_flags_3d_physics var collision_layer := 1:
	set(value):
		collision_layer = value
		refresh()
@export var auto_build := true:
	set(value):
		auto_build = value
		active = value

@export var simulate_ropes := true:
	set(value):
		simulate_ropes = value
		refresh()

var active := true:
	set(value):
		active = value
		if active:
			refresh()
		else:
			clear_geometry()
var ground := Callable()
var posts := PackedVector3Array()
var leaf: Node3D
var generated: Node3D
var problem := ""
var pending := false
var motion: Tween


func _ready() -> void:
	if not curve:
		curve = Curve3D.new()
		curve.add_point(Vector3.ZERO)
		curve.add_point(Vector3(3, 0, 0))
	curve_changed.connect(refresh)
	set_notify_transform(true)
	refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and follow == "terrain" and ground.is_valid():
		refresh()


func refresh() -> void:
	if is_inside_tree() and active and not pending:
		pending = true
		rebuild.call_deferred()


func clear_geometry() -> void:
	if is_instance_valid(generated):
		generated.free()
	generated = null
	leaf = null
	posts.clear()


func rebuild() -> void:
	pending = false
	if not is_inside_tree() or not active:
		return
	clear_geometry()
	problem = ""
	if not curve or curve.point_count < 2:
		problem = "Adicione pelo menos dois pontos ao caminho."
	elif not global_basis.get_scale().is_equal_approx(Vector3.ONE * global_basis.get_scale().x) or global_basis.y.normalized().dot(Vector3.UP) < 0.9999:
		problem = "Use escala uniforme e rotação somente no eixo Y."
	else:
		generate()
	update_configuration_warnings()
	rebuilt.emit()


func _get_configuration_warnings() -> PackedStringArray:
	return [problem] if problem else []


func build_data(world: Transform3D) -> Dictionary:
	var line := PackedStringArray()
	for i in curve.point_count:
		var p := curve.get_point_position(i)
		line.append("%.7f %.7f %.7f" % [p.x, p.y, p.z])
	var config := overrides.duplicate()
	config.merge({"style": style, "points": ";".join(line), "closed": closed,
		"follow": follow, "collider": collider}, true)
	var at := world.origin
	var request := {"config": config, "name": str(name), "origin": [at.x, at.y, at.z],
		"scale": world.basis.x.length(), "yaw": atan2(-world.basis.x.z, world.basis.x.x)}
	return FenceKernel.new().build(request, ground)


func generate() -> void:
	var data := build_data(global_transform)
	if data.has("error"):
		problem = data.error
		return
	for p: Array in data.posts:
		posts.append(vector(p))
	generated = Node3D.new()
	add_child(generated, false, INTERNAL_MODE_BACK)
	add_mesh(generated, data.fixed, data.fixed_slots, data.materials)
	if simulate_ropes and not Engine.is_editor_hint() and not data.ropes.is_empty():
		var solver := preload("rope.gd").new()
		solver.setup(data.ropes, data.fixed, data.fixed_slots.find(1))
		generated.add_child(solver)
	if data.pivot != null:
		leaf = Node3D.new()
		leaf.position = vector(data.pivot)
		generated.add_child(leaf)
		add_mesh(leaf, data.moving, data.moving_slots, data.materials)
		leaf.rotation.y = -deg_to_rad(open_degrees)
	if data.boxes.is_empty():
		return
	var body := StaticBody3D.new()
	body.collision_layer = collision_layer
	generated.add_child(body)
	for i in data.boxes.size():
		var box: Array = data.boxes[i]
		var moving: bool = leaf != null and collider == "segment" and i == data.boxes.size()-1
		if moving:
			body = AnimatableBody3D.new()
			body.sync_to_physics = false
			body.collision_layer = collision_layer
			leaf.add_child(body)
		var shape := BoxShape3D.new()
		shape.size = vector(box[2])
		var hit := CollisionShape3D.new()
		hit.shape = shape
		hit.position = vector(box[0]) - (leaf.position if moving else Vector3.ZERO)
		hit.rotation.y = box[1]
		body.add_child(hit)


func add_mesh(parent: Node3D, mesh: ArrayMesh, slots: Array, sets: Array) -> void:
	for i in slots.size():
		mesh.surface_set_material(i, Materials.get_set(sets[int(slots[i])]))
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.extra_cull_margin = 0.3
	visual.position = -parent.position
	parent.add_child(visual)


func swing(angle: float, seconds := 0.55) -> void:
	if motion and motion.is_valid():
		motion.kill()
	if seconds <= 0 or not leaf:
		open_degrees = angle
		return
	motion = create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	motion.tween_property(self, "open_degrees", clampf(angle, 0, 150), seconds).set_trans(Tween.TRANS_SINE)


static func vector(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])
