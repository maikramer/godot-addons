extends Node
class_name FluidBuoyancy3D

## Attach to a RigidBody3D. Set the submerged volume and a set of local probes.
@export var domain: FluidDomain3D
@export var volume_m3 := .125
@export var water_density := 1000.
@export var drag := 4.
@export var probes := PackedVector3Array([Vector3.ZERO])
@onready var body := get_parent() as RigidBody3D


func _ready() -> void:
	if domain and body:
		domain.before_step.connect(_sample)


func _sample(solver: FluidGrid3D, dt: float) -> void:
	for local in probes:
		var world := body.to_global(local)
		var point := domain.to_local(world)
		var info := solver.sample(point)
		if info.fraction <= 0:
			continue
		var displaced: float = info.fraction * volume_m3 / probes.size()
		var offset := world - body.global_position
		var velocity := body.linear_velocity + body.angular_velocity.cross(offset)
		var relative: Vector3 = domain.global_basis * info.velocity - velocity
		var impulse: Vector3 = (
			(Vector3.UP * 9.81 + drag * relative) * water_density * displaced * dt
		)
		body.apply_impulse(impulse, offset)
		solver.impulse(
			point,
			(
				domain.global_basis.inverse()
				* (-impulse)
				/ maxf(1., water_density * pow(domain.cell_size, 3) * 8.)
			),
			domain.cell_size * 2.
		)
