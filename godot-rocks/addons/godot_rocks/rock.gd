@tool
class_name Rock3D
extends Node3D
## A procedural formation in metres. Its generated children are transient.
## Author a seed in the Inspector or call generate_mesh() to bake an ArrayMesh.

const Outcrop := preload("outcrop.gd")
const Lode := preload("lode.gd")
const Inclusions := preload("inclusions.gd")
const Talus := preload("talus.gd")
const Formation := preload("formation.gd")

@export_enum("Boulder", "Slab", "Mesa", "AlpineSpur", "TidalShelf", "Deposit", "Pebble")
var profile := "Boulder":
	set(value):
		profile = value
		_schedule()
@export var rock_seed := 1:
	set(value):
		rock_seed = value
		_schedule()
@export var solid := true:
	set(value):
		solid = value
		_schedule()
@export_enum("none", "aquamarine", "amethyst", "topaz", "iron_ore")
var mineral := "none":
	set(value):
		mineral = value
		_schedule()
## Scatter around the foot of a deposit or boulder on a horizontal surface.
@export var fragments := false:
	set(value):
		fragments = value
		_schedule()
## Wetness, moss and snow cover, each in [0, 1].
@export var climate := Vector3(0.0, 0.36, 0.0):
	set(value):
		climate = value.clampf(0.0, 1.0)
		if is_instance_valid(_stone):
			_finish.set_shader_parameter("quarry_climate", climate)

var _pending := false
var _generated: Node3D
var _stone: MeshInstance3D
var _finish: ShaderMaterial


func _ready() -> void:
	_rebuild()


func _schedule() -> void:
	if is_node_ready() and not _pending:
		_pending = true
		_rebuild.call_deferred()


func generate_mesh() -> ArrayMesh:
	var finish := ShaderMaterial.new()
	finish.shader = preload("procedural.gdshader")
	finish.set_shader_parameter("tint", Outcrop.TINT[profile])
	finish.set_shader_parameter("quarry_climate", climate)
	finish.set_shader_parameter("habitat", Formation.HABITAT.get(profile, 1.0))
	finish.set_shader_parameter("dry_roughness", 0.88 if profile == "TidalShelf" else 0.96)
	return Outcrop.new().generate(profile, rock_seed, finish)


func _rebuild() -> void:
	_pending = false
	if not is_inside_tree():
		return
	if is_instance_valid(_generated):
		_generated.free()
	_generated = Node3D.new()
	_generated.name = "Formation"
	add_child(_generated, false, Node.INTERNAL_MODE_BACK)
	_stone = MeshInstance3D.new()
	_stone.name = "Stone"
	_stone.mesh = generate_mesh()
	_finish = _stone.mesh.surface_get_material(0)
	_generated.add_child(_stone)
	if solid:
		var body := StaticBody3D.new()
		body.name = "Body"
		var shape := CollisionShape3D.new()
		shape.shape = _stone.mesh.create_trimesh_shape()
		body.add_child(shape)
		_generated.add_child(body)
	if Lode.PIGMENT.has(mineral) and profile != "Pebble":
		set_damage(0.0)
		Inclusions.attach(_stone, mineral)
	if fragments and profile in ["Boulder", "Deposit"]:
		_generated.add_child(Talus.scatter(_generated, _flat_ground))


func _flat_ground(_x: float, _z: float) -> Dictionary:
	return {"ground": global_position.y}


## Strike is in mesh coordinates. Omit it to clear the local fracture.
func set_damage(fraction: float, strike := Vector3.INF) -> void:
	if Lode.PIGMENT.has(mineral) and profile != "Pebble" and is_instance_valid(_stone):
		Lode.apply(_stone, str(rock_seed), mineral, fraction, strike)
