extends MeshInstance3D

var lines := ImmediateMesh.new()


func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	mesh = lines
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.vertex_color_use_as_albedo = true
	mat.no_depth_test = true
	material_override = mat
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func v(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


func line(a: Vector3, b: Vector3, c: Color) -> void:
	lines.surface_set_color(c)
	lines.surface_add_vertex(a)
	lines.surface_add_vertex(b)


func ring(center: Vector3, normal: Vector3, r: float, c: Color) -> void:
	var axis := Vector3.UP if absf(normal.y) < 0.9 else Vector3.RIGHT
	var x := normal.cross(axis).normalized() * r
	for i in 24:
		line(
			center + x.rotated(normal, i * TAU / 24),
			center + x.rotated(normal, (i + 1) * TAU / 24),
			c
		)


func draw_frame(frame: Dictionary) -> void:
	if frame.ticks == 0:
		return
	var d: Dictionary = frame.detail
	var up := v(d.up)
	var com := v(frame.com)
	var floor_point: Vector3 = com + up * (frame.ground - com.dot(up))
	lines.clear_surfaces()
	lines.surface_begin(Mesh.PRIMITIVE_LINES)
	for p in d.parts:
		var color := Color.TOMATO if p.contact else Color.SKY_BLUE
		line(v(p.origin), v(p.end), color)
		ring(v(p.origin), up, 0.025, color)
		if p.impulse > 4.0:
			line(v(p.point), v(p.point) + v(p.normal) * minf(0.65, p.impulse * 0.012), Color.RED)
	line(com, floor_point, Color.WHITE)
	line(floor_point, floor_point + v(d.normal) * 0.28, Color.GREEN)
	line(com, com + v(d.momentum) * 0.02, Color.CYAN)
	ring(com, up, 0.05, Color.WHITE)
	ring(
		v(d.capture),
		up,
		0.04,
		Color.RED if frame.capture_margin and frame.capture_margin > 0.0 else Color.GREEN
	)
	ring(v(d.capture), up, d.radius, Color.CYAN)
	if d.support:
		ring(v(d.cop), up, 0.035, Color.ORANGE)
		for i in d.support.size():
			line(v(d.support[i - 1]), v(d.support[i]), Color.YELLOW)
	if d.wall:
		ring(v(d.wall[0]), v(d.wall[1]), 0.14, Color.MAGENTA)
		line(v(d.wall[0]), v(d.wall[0]) + v(d.wall[1]) * 0.35, Color.MAGENTA)
	for f in d.forces:
		line(v(f[0]), v(f[0]) + v(f[1]) * 0.0012, Color.YELLOW)
	if frame.gaze:
		line(v(d.parts[3].origin), v(frame.gaze), Color.CYAN)
	lines.surface_end()
