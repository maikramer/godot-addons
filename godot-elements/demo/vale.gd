extends Node3D
## Standalone observation point. The mountain bowl faces the sunset on June 29.
@onready var sky: Node = $Elements
@onready var camera: Camera3D = $Camera
var info := Label.new()
var controls := Label.new()
var noise := FastNoiseLite.new()
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	noise.seed = 28
	noise.frequency = .006
	rng.seed = 21
	var view := Node3D.new()
	add_child(view)
	var sun: Vector3 = sky.vec(sky.state.sky.sun)
	sun.y = 0.
	view.basis = Basis.looking_at(sun)
	camera.basis = view.basis.rotated(view.basis.x, .086)
	_landscape(view)
	var canvas := CanvasLayer.new()
	add_child(canvas)
	for label in [info, controls]:
		canvas.add_child(label)
		label.add_theme_constant_override("outline_size", 5)
		label.add_theme_color_override("font_outline_color", Color(0, 0, 0, .55))
		label.add_theme_color_override("font_color", Color("fff5dd"))
	info.position = Vector2(34, 28)
	info.add_theme_font_size_override("font_size", 21)
	controls.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	controls.position = Vector2(34, get_viewport().get_visible_rect().size.y - 56)
	controls.text = "1–4   Hora do dia       ←  →   Clima       Botão direito   Olhar       L   Raio       Espaço   Relógio       H   Painel       F2   Bacia"
	sky.updated.connect(_update)
	_update(sky.state)


func _update(d: Dictionary) -> void:
	info.text = (
		"%02d:%02d    ·    %s    ·    %.1f °C    ·    %.1f m/s"
		% [d.hour, fmod(d.hour, 1.) * 60., d.weather, d.temperature_c, d.wind_speed_ms]
	)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		camera.rotation.y -= event.relative.x * .004
		camera.rotation.x = clampf(camera.rotation.x - event.relative.y * .004, -.7, 1.53)
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_F2:
			get_tree().change_scene_to_file("res://demo/bacia.tscn")
		KEY_SPACE:
			sky.time_scale = 72. if sky.time_scale == 0. else 0.
		KEY_1, KEY_2, KEY_3, KEY_4:
			sky.hours = [7.5, 12., 19.64, 0.][event.keycode - KEY_1]
			sky.advance(0.)
			var target: Vector3 = sky.vec(
				sky.state.sky.moon if event.keycode == KEY_4 else sky.state.sky.sun
			)
			target.y = clampf(target.y, .09, .25)
			camera.position.y = 64. if event.keycode == KEY_4 else 5.
			camera.look_at(camera.global_position + target)
		KEY_RIGHT, KEY_LEFT:
			var step := 1 if event.keycode == KEY_RIGHT else -1
			sky.force_weather(
				sky.PRESETS[posmod(sky.PRESETS.find(sky.weather) + step, sky.PRESETS.size())]
			)
		KEY_L:
			var target := camera.global_position - camera.global_basis.z * 235.
			target.y = 0.
			sky.strike(target, rng.randi())
		KEY_H:
			controls.visible = not controls.visible
			info.visible = controls.visible


func _height(x: float, z: float) -> float:
	var r := Vector2(x, z + 46.).length()
	var edge := smoothstep(67., 435., r)
	var v := noise.get_noise_2d(x, z)
	var valley := smoothstep(0., .59, absf(x) / maxf(1., r))
	var hill := edge * (20. + 77. * valley + v * 106.)
	return -3. + hill + v * 8. + smoothstep(44., 94., absf(x)) * 6. + smoothstep(-19., 20., z) * 5.


func _landscape(view: Node3D) -> void:
	var ground := SurfaceTool.new()
	ground.begin(Mesh.PRIMITIVE_TRIANGLES)
	const N = 200
	var trees: Array[Transform3D] = []
	for j in N + 1:
		for i in N + 1:
			var x := (i - N / 2) * 5.
			var z := (j - N / 2) * 5.
			var y := _height(x, z)
			var c := Color("526247").lerp(Color("554f4d"), smoothstep(12., 75., y))
			ground.set_color(c.lerp(Color("dcdde3"), smoothstep(72., 116., y)))
			ground.add_vertex(Vector3(x, y, z))
			if i < N and j < N:
				var a := j * (N + 1) + i
				for idx in [a, a + 1, a + N + 1, a + 1, a + N + 2, a + N + 1]:
					ground.add_index(idx)
			if y < .1 or y > 56. or rng.randf() > .42 or (absf(x) < 10. and absf(z) < 15.):
				continue
			x += rng.randf_range(-2., 2.)
			z += rng.randf_range(-2., 2.)
			y = _height(x, z)
			if y < .25:
				continue
			var h := rng.randf_range(3., 13.)
			var width := rng.randf_range(.28, .45)
			trees.append(
				Transform3D(
					Basis.from_scale(Vector3(width, 1., width) * h).rotated(
						Vector3.UP, rng.randf_range(0., TAU)
					),
					Vector3(x, y, z)
				)
			)
	ground.generate_normals()
	var rock := StandardMaterial3D.new()
	rock.vertex_color_use_as_albedo = true
	ground.set_material(rock)
	var mountains := MeshInstance3D.new()
	mountains.mesh = ground.commit()
	view.add_child(mountains)
	var lake := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE * 1000.
	var water := StandardMaterial3D.new()
	water.albedo_color = Color("355469")
	water.roughness = .13
	water.metallic = .35
	plane.material = water
	lake.mesh = plane
	view.add_child(lake)
	var layers := SurfaceTool.new()
	layers.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row: Vector3 in [Vector3(.29, .73, .5), Vector3(.53, .88, .38), Vector3(.71, 1., .24)]:
		for i in 7:
			var a := Vector2.from_angle(TAU * i / 7.) * row.z
			var b := Vector2.from_angle(TAU * (i + 1) / 7.) * row.z
			layers.add_vertex(Vector3(a.x, row.x - .1, a.y))
			layers.add_vertex(Vector3(b.x, row.x - .1, b.y))
			layers.add_vertex(Vector3(0., row.y, 0.))
	layers.generate_normals()
	var leaves := StandardMaterial3D.new()
	leaves.albedo_color = Color("1e403b")
	leaves.cull_mode = BaseMaterial3D.CULL_DISABLED
	layers.set_material(leaves)
	var pine := layers.commit()
	var trunk := CylinderMesh.new()
	trunk.radial_segments = 5
	trunk.rings = 0
	trunk.height = .76
	trunk.bottom_radius = .078
	trunk.top_radius = .042
	var bark := StandardMaterial3D.new()
	bark.albedo_color = Color("412a20")
	trunk.material = bark
	pine.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, trunk.surface_get_arrays(0))
	pine.surface_set_material(1, bark)
	var grove := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = pine
	mm.instance_count = trees.size()
	for i in trees.size():
		mm.set_instance_transform(i, trees[i])
	grove.multimesh = mm
	view.add_child(grove)
