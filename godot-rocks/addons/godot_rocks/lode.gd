@tool
extends RefCounted
## A single tilted seam per mineable stone, independent of cell order and loot rolls.

const PIGMENT := {
	"aquamarine": Color("35cad1"),
	"amethyst": Color("b67aea"),
	"topaz": Color("ffbd45"),
	"iron_ore": Color("e17532"),
}


static func apply(surface: MeshInstance3D, key: String, mineral: String, damage := 0.0,
		hit := Vector3.INF, crystal: Node3D = null) -> void:
	var tint: Color = PIGMENT[mineral].srgb_to_linear()
	var rng := RandomNumberGenerator.new()
	rng.seed = key.hash()
	var angle := rng.randf() * TAU
	var dip := rng.randf_range(0.32, 0.84)
	var axis := Vector3(cos(angle) * dip, 1.0, sin(angle) * dip).normalized()
	var bounds := surface.get_aabb()
	var center := bounds.get_center()
	center.y = bounds.end.y * rng.randf_range(0.42, 0.68)
	if crystal:
		center = surface.transform.affine_inverse() * crystal.position
	var plane := Vector4(axis.x, axis.y, axis.z, axis.dot(center))
	var colour := Vector4(tint.r, tint.g, tint.b, clampf(damage, 0.0, 1.0))
	surface.set_instance_shader_parameter("bedding", plane)
	surface.set_instance_shader_parameter("lode", colour)
	var strike := Vector4(hit.x, hit.y, hit.z, 1.0) if hit.is_finite() else Vector4.ZERO
	surface.set_instance_shader_parameter("strike", strike)
	var pockets := surface.get_node_or_null("Inclusions") as MultiMeshInstance3D
	if pockets:
		pockets.set_instance_shader_parameter("exposure", colour.w)
		pockets.set_instance_shader_parameter("strike", strike)
