extends MeshInstance3D
class_name FluidDomain3D

## Local APIC domain. Origin is the low XYZ corner. Metres, seconds and m³/s.
## Owner code changes the solver only between worker tasks in before_step.
signal before_step(solver: FluidGrid3D, dt: float)
signal stepped(metrics: Dictionary)

@export_range(8, 80) var side := 32
@export_range(.05, 4., .05) var cell_size := .5
@export_range(1, 500000) var max_particles := 32000
@export_range(1, 64) var pressure_iterations := 10
@export_range(10., 60.) var frequency := 30.
@export var open_edges := true
@export var paused := false
@export var water_material: ShaderMaterial
var metrics := {}
var _time := 0.
var _task := -1
var _solver := FluidGrid3D.new()
var _result := []
var _boundary := PackedFloat32Array()
var _sources := {}
var _impulses := []
var _micros := 0


func _ready() -> void:
	if not _solver.configure(side, cell_size, max_particles, pressure_iterations, open_edges):
		push_error("Invalid fluid domain")
		set_process(false)
		return
	if not water_material:
		water_material = ShaderMaterial.new()
		water_material.shader = preload("res://addons/godot_fluid/liquid.gdshader")
	material_override = water_material
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func set_boundary(values: PackedFloat32Array) -> void:
	_boundary = values


func set_source(
	id: int, point: Vector3, half_size: Vector3, velocity: Vector3, cubic_metres_per_second: float
) -> void:
	_sources[id] = [point, half_size, velocity, cubic_metres_per_second]


func push_water(point: Vector3, velocity: Vector3, radius: float) -> void:
	_impulses.append([point, velocity, radius])


func _simulate(dt: float) -> void:
	var start := Time.get_ticks_usec()
	_solver.step(dt)
	_result = _solver.surface()
	_micros = Time.get_ticks_usec() - start


func _process(delta: float) -> void:
	var dt := 1. / frequency
	_time = minf(_time + delta, dt * 2)
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
		metrics = _solver.stats()
		metrics["step_ms"] = _micros / 1000.
		if not _result.is_empty():
			var surface := ArrayMesh.new()
			surface.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _result)
			mesh = surface
		else:
			mesh = null
		stepped.emit(metrics)
	if paused or _time < dt:
		return
	_time -= dt
	if not _boundary.is_empty():
		if not _solver.set_boundary(_boundary):
			push_error("Expected (side + 1)³ finite SDF samples")
		_boundary.clear()
	for id: int in _sources:
		var s: Array = _sources[id]
		if not _solver.emitter(id, s[0], s[1], s[2], s[3]):
			push_error("Invalid fluid source %d" % id)
	_sources.clear()
	for impulse: Array in _impulses:
		_solver.impulse(impulse[0], impulse[1], impulse[2])
	_impulses.clear()
	before_step.emit(_solver, dt)
	_task = WorkerThreadPool.add_task(_simulate.bind(dt), false, "Godot Fluid • APIC")


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
