extends Node3D
const Domain = preload("res://addons/godot_fluid/domain.gd")
var water := Domain.new()
var gate: MeshInstance3D
var active := true
var blocked := true
var stats := Label.new()
var blocks: Array[AABB] = []


func box(base: Vector3, size: Vector3, tint: String, solid := true) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	var shape := BoxMesh.new()
	shape.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(tint)
	mat.roughness = .82
	shape.material = mat
	instance.mesh = shape
	instance.position = base + size * .5
	add_child(instance)
	if solid:
		blocks.append(AABB(base, size))
	return instance


func setup_boundary() -> void:
	var samples := PackedFloat32Array()
	var s := water.side + 1
	samples.resize(s * s * s)
	for z in s:
		for y in s:
			for x in s:
				var p := Vector3(x, y, z) * water.cell_size
				var d := 20.
				for i in blocks.size():
					if i == blocks.size() - 1 and not blocked:
						continue
					var block := blocks[i]
					var q := (p - block.get_center()).abs() - block.size * .5
					d = minf(d, maxf(q.x, maxf(q.y, q.z)))
				samples[(z * s + y) * s + x] = d
	water.set_boundary(samples)


func label_at(node: Label, where: Vector2, size: int, text: String, color: String) -> void:
	node.position = where
	node.add_theme_font_size_override("font_size", size)
	node.add_theme_color_override("font_color", Color(color))
	node.text = text
	add_child(node)


func _ready() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("17212b")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("c6dded")
	env.environment.ambient_light_energy = .64
	env.environment.ssao_enabled = true
	env.environment.ssao_radius = 1.5
	add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-51, 32, 0)
	key.light_color = Color("ffe1bb")
	key.light_energy = 1.3
	key.shadow_enabled = true
	add_child(key)
	var camera := Camera3D.new()
	add_child(camera)
	camera.position = Vector3(20, 16, 27)
	camera.look_at(Vector3(7.7, 3.2, 8))
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 17.6
	camera.h_offset = -1.35
	camera.v_offset = .45
	box(Vector3(-.25, -.25, 3.75), Vector3(16.5, .35, 8.5), "263943", false)
	box(Vector3(0, 0, 4), Vector3(16, 1, 8), "667877")
	box(Vector3(0, 1, 4), Vector3(4, 5, 8), "958775")
	box(Vector3(4, 1, 4), Vector3(2, 2, 8), "b3a692")
	box(Vector3(0, 6, 4), Vector3(4, .5, 1.5), "d5c5ac")
	box(Vector3(0, 6, 10.5), Vector3(4, .5, 1.5), "d5c5ac")
	for z in [4., 11.5]:
		box(Vector3(4, 3, z), Vector3(2, .5, .5), "d5c5ac")
		box(Vector3(6, 1, z), Vector3(10, .65, .5), "d5c5ac")
	for x in range(16):
		for z in [4.1, 11.66]:
			var y := 6.505 if x < 4 else (3.505 if x < 6 else 1.655)
			box(Vector3(x + .42, y, z), Vector3(.04, .02, .28), "604b36", false)
	gate = box(Vector3(9., 1., 6.), Vector3(.75, 2.5, 4.), "c56b38")
	water.side = 40
	water.cell_size = .4
	water.frequency = 30
	water.max_particles = 20000
	add_child(water)
	setup_boundary()
	update_source()
	label_at(
		Label.new(), Vector2(44, 28), 15, "GODOT FLUID     /     01     •     APIC  3D", "f1ae71"
	)
	label_at(Label.new(), Vector2(42, 53), 34, "Canal de ensaio", "e8f1ef")
	label_at(stats, Vector2(44, 110), 18, "", "a6c9cb")
	label_at(
		Label.new(),
		Vector2(44, 739),
		17,
		"Espaço    Vazão          G    Comporta          P    Pausa          R    Reiniciar",
		"e8f1ef"
	)


func update_source() -> void:
	water.set_source(
		0,
		Vector3(1.35, 6.55, 8),
		Vector3(.35, .36, 2.25),
		Vector3(3.4, 0, 0),
		10. if active else 0.
	)


func _process(_delta: float) -> void:
	if not water.metrics.is_empty():
		stats.text = (
			"%.1f m³     •     %d partículas\n%.1f ms por passo\n%s     /     %s"
			% [
				water.metrics.volume,
				water.metrics.count,
				water.metrics.step_ms,
				"10 m³/s" if active else "Entrada fechada",
				"Comporta baixa" if blocked else "Comporta aberta"
			]
		)


func _unhandled_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_SPACE:
			active = not active
			update_source()
		KEY_G:
			blocked = not blocked
			gate.visible = blocked
			setup_boundary()
		KEY_P:
			water.paused = not water.paused
		KEY_R:
			get_tree().reload_current_scene()
