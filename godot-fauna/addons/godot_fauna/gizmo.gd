@tool
extends EditorNode3DGizmoPlugin
const Site := preload("res://addons/godot_fauna/site.gd")


func _init() -> void:
	create_material("range",Color.CORAL)
	create_material("water",Color.SKY_BLUE)
	create_material("site",Color.YELLOW_GREEN)


func _has_gizmo(node: Node3D) -> bool:
	return node is Site


func _get_gizmo_name() -> String:
	return "Fauna"


func _redraw(gizmo: EditorNode3DGizmo) -> void:
	gizmo.clear()
	var site: Site = gizmo.get_node_3d()
	var points := PackedVector3Array()
	var mat := "water" if site.kind == "Water" else "site"
	if site.kind == "Range":
		mat = "range"
		var corners := [Vector2(-1,-1),Vector2(1,-1),Vector2.ONE,Vector2(-1,1)]
		for i in 4:
			for index in [i,(i+1)%4]:
				var corner: Vector2 = corners[index]*site.half_size
				points.append(Vector3(corner.x,0,corner.y))
	else:
		for i in 48:
			for index in [i,i+1]:
				points.append(Vector3.RIGHT.rotated(Vector3.UP,TAU*index/48.0)*site.radius)
	# Features are world-aligned even under scaled and rotated parents.
	for i in points.size():
		points[i] = site.global_basis.inverse()*points[i]
	gizmo.add_lines(points,get_material(mat,gizmo))
	gizmo.add_collision_segments(points)
