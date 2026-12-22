@tool
extends Node3D
## One authored Noetic feature or spawning territory. Distances are metres.
@export_enum("Food","Water","Burrow","Bush","Tree","Cover","Mud","Home","Range") var kind := "Food":
	set(value):
		kind = value
		update_gizmos()
		notify_property_list_changed()
@export_range(0.1,300,0.1) var radius := 1.5:
	set(value):
		radius = value
		update_gizmos()
@export_range(0,1000) var amount := 0
@export var regrow := true
@export var species := "wolf"
@export_range(1,100) var count := 4
@export var seed_value := 1
@export var half_size := Vector2(12,12):
	set(value):
		half_size = value.abs()
		update_gizmos()


func _enter_tree() -> void:
	add_to_group("noetic_sites")


func _validate_property(property: Dictionary) -> void:
	if (property.name == "radius" and kind == "Range") or (property.name in ["amount","regrow"] and kind != "Food") or (property.name in ["count","half_size","species","seed_value"] and kind != "Range"):
		property.usage &= ~PROPERTY_USAGE_EDITOR


func record() -> Dictionary:
	var at := Vector2(global_position.x,global_position.z)
	return {"at":at,"kind":kind,"radius":radius,"amount":amount,"regrow":regrow,
		"species":species,"count":count,"seed":seed_value,"half":half_size}
