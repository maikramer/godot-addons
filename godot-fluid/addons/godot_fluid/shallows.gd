extends MeshInstance3D
class_name ShallowWater3D

## A square shallow-water patch. Vertex UV carries velocity, UV2 depth and Froude.
@export_range(5., 60.) var frequency := 24.
@export var paused := false
var grid := ShallowGrid.new()
var active := false
var _time := 0.


func initialize(
	side: int,
	cell_size: float,
	bed: PackedFloat32Array,
	initial: PackedVector3Array,
	fixed_edges: bool
) -> bool:
	if initial.size() != side * side:
		return false
	var depth := PackedFloat32Array()
	depth.resize(initial.size())
	for i in initial.size():
		depth[i] = initial[i].x
	active = grid.configure(side, cell_size, bed, depth) and grid.set_reservoir(initial)
	if active and not fixed_edges:
		grid.set_reservoir(PackedVector3Array())
	if not material_override:
		var material := ShaderMaterial.new()
		material.shader = preload("res://addons/godot_fluid/liquid.gdshader")
		material_override = material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return active


func _process(delta: float) -> void:
	if paused or not active:
		return
	var dt := 1. / frequency
	_time = minf(_time + delta, dt * 2)
	if _time < dt:
		return
	_time -= dt
	grid.step(dt)
	var arrays := grid.surface()
	if arrays.is_empty():
		mesh = null
		return
	var output := ArrayMesh.new()
	output.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh = output
