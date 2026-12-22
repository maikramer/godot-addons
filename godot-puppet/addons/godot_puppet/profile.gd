@tool
class_name PuppetProfile
extends Resource
## Physical tuning. Shared resources are read when a puppet is mounted.

@export_group("Body")
@export_range(0.1, 500.0, 0.1, "or_greater") var total_mass := 70.0
@export var strength := 1.0
@export var damping_ratio := 1.0
@export var pin_frequency := 6.0
@export var foot_mass_scale := 4.0
@export var friction := 0.9
@export var self_collision := false
@export_flags_3d_physics var collision_memberships := 1 << 30
@export_flags_3d_physics var collision_filters := 0xffffffff
@export_group("Balance")
@export var auto_balance := true
@export var balance_assist := 0.0
@export var upright_assist := 0.15
@export var max_steps := 4
@export var wall_brace := true
@export var blend_time := 0.25
@export_group("Reactions")
@export var react_to_hits := true
## Never escalate a local hit or a bump to full-body control.
@export var partial_only := false
@export var partial_hit_impulse := 25.0
@export var reaction_delay := 0.065
@export var reach_for_wound := true
@export var muscle_activation_time := 0.045
@export var passive_joint_damping := 0.22
@export var impact_event_threshold := 10.0
@export_group("Recovery")
@export var physical_getup := true
@export var writhe_when_down := false
## Negative disables automatic recovery.
@export var getup_delay := 1.5
@export var getup_duration := 1.2
@export var move_root_on_getup := true
@export var dying_collapse_time := 0.30


func settings() -> Dictionary:
	var result := {}
	for field in get_property_list():
		if field.usage & PROPERTY_USAGE_SCRIPT_VARIABLE and field.usage & PROPERTY_USAGE_STORAGE:
			result[field.name] = get(field.name)
	return result
