extends Node3D
const Rig := preload("res://addons/godot_puppet/test_rig.gd")
const Puppet := preload("res://addons/godot_puppet/puppet.gd")
const Part := Puppet.Part
const BLUE := Color("1b3349")
const JADE := Color("52dfc4")
const SHELL := Color("f0e3c9")
const ORANGE := Color("fe7035")

var sk: Skeleton3D
var puppet: Puppet
var camera := Camera3D.new()
var state := Label.new()
var result := Label.new()
var yaw := -0.48
var pitch := 0.18
var distance := 4.25
var target := Vector3(0, 0.94, 0)
var debug := false
var materials := {}


func _ready() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("1a3044")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("cbdfff")
	env.environment.ambient_light_energy = 0.58
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, -45, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 28
	sun.light_energy = 1.25
	sun.light_color = Color("ffecca")
	add_child(sun)
	add_child(camera)
	camera.fov = 36
	_platform(Vector3(0, -0.25, 0), Vector3(28, 0.5, 28), Color("486378"))
	for i in range(-13, 14):
		var tint := Color("7394a4") if i % 5 == 0 else Color("56768a")
		_box(self, Vector3(i, 0.001, 0), Vector3(0.008, 0.001, 28), tint)
		_box(self, Vector3(0, 0.001, i), Vector3(28, 0.001, 0.008), tint)
	for i in 64:
		var angle := i * TAU / 64
		var mark := _box(
			self,
			Vector3(sin(angle), 0.003, cos(angle)) * 0.85,
			Vector3(0.018, 0.002, 0.12 if i % 4 == 0 else 0.038),
			JADE
		)
		mark.rotation.y = angle
	_platform(Vector3(0, 1.15, 1.55), Vector3(6, 2.3, 0.32), Color("2e495f"))
	for i in range(1, 23):
		for x in [-2.0, 2.0]:
			_box(
				self,
				Vector3(x, i * 0.1, 1.387),
				Vector3(0.22 if i % 5 == 0 else 0.085, 0.012, 0.005),
				Color("829eab")
			)
	_box(self, Vector3(0, 0.1, 1.38), Vector3(6, 0.049, 0.01), ORANGE)
	_box(self, Vector3(0, 2.23, 1.38), Vector3(6, 0.012, 0.01), JADE)
	_platform(Vector3(3.5, 0.14, 0), Vector3(3, 0.3, 3), Color("6a8692")).rotation.z = 0.20
	_hud()
	reset()


func _mesh(parent: Node3D, pos: Vector3, mesh: Mesh, color: Color) -> MeshInstance3D:
	if not materials.has(color):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.roughness = 0.71
		materials[color] = mat
	var m := MeshInstance3D.new()
	m.mesh = mesh
	m.material_override = materials[color]
	m.position = pos
	parent.add_child(m)
	return m


func _box(parent: Node3D, pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return _mesh(parent, pos, mesh, color)


func _platform(pos: Vector3, size: Vector3, color: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	body.add_child(shape)
	body.position = pos
	add_child(body)
	_box(body, Vector3.ZERO, size, color)
	return body


func _shell(parent: Node3D, pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var ball := SphereMesh.new()
	ball.radius = 0.5
	ball.height = 1.0
	var m := _mesh(parent, pos, ball, color)
	m.scale = size
	return m


func _mannequin() -> void:
	for i in sk.get_bone_count():
		var socket := BoneAttachment3D.new()
		sk.add_child(socket)
		socket.bone_idx = i
		var bone := sk.get_bone_name(i)
		match bone:
			"pelvis":
				_shell(socket, Vector3.ZERO, Vector3(0.37, 0.22, 0.235), BLUE)
				_shell(socket, Vector3.UP * 0.05, Vector3(0.34, 0.085, 0.22), ORANGE)
			"spine_01", "spine_02":
				_shell(socket, Vector3.UP * 0.044, Vector3(0.285, 0.235, 0.21), BLUE)
			"spine_03":
				_shell(socket, Vector3.ZERO, Vector3(0.427, 0.35, 0.26), SHELL)
				_shell(socket, Vector3(0, 0.035, -0.128), Vector3(0.083, 0.083, 0.028), BLUE)
				_shell(socket, Vector3(0, 0.035, -0.14), Vector3(0.045, 0.045, 0.015), JADE)
			"neck_01":
				_shell(socket, Vector3.ZERO, Vector3(0.135, 0.22, 0.135), BLUE)
			"Head":
				_shell(socket, Vector3.UP * 0.076, Vector3(0.215, 0.273, 0.237), SHELL)
				_shell(socket, Vector3(0, 0.07, -0.065), Vector3(0.224, 0.105, 0.156), BLUE)
				for x in [-0.044, 0.044]:
					_shell(socket, Vector3(x, 0.07, -0.136), Vector3(0.022, 0.034, 0.014), JADE)
			"foot_l", "foot_r":
				_shell(socket, Vector3(0, -0.003, -0.057), Vector3(0.148, 0.143, 0.284), BLUE)
				_box(socket, Vector3(0, -0.061, -0.055), Vector3(0.119, 0.033, 0.225), ORANGE)
			"hand_l", "hand_r":
				_shell(socket, Vector3.DOWN * 0.046, Vector3(0.10, 0.185, 0.113), BLUE)
			"thigh_l", "thigh_r", "calf_l", "calf_r", "upperarm_l", "upperarm_r", "lowerarm_l", "lowerarm_r":
				var leg := i >= 14
				var end := sk.get_bone_rest(i + 1).origin
				var width := 0.142 if leg else 0.111
				_shell(socket, Vector3.ZERO, Vector3.ONE * width, BLUE)
				var shell := _shell(
					socket,
					end * 0.48,
					Vector3(width * 1.13, end.length() * 0.96, width * 1.13),
					ORANGE if "upperarm" in bone else SHELL
				)
				shell.quaternion = Quaternion(Vector3.DOWN, end.normalized())


func reset(height := 0.0) -> void:
	if sk:
		sk.free()
	sk = Rig.make()
	sk.position.y = height
	add_child(sk)
	_mannequin()
	puppet = Puppet.new()
	puppet.debug_draw = debug
	puppet.detailed_state = false
	puppet.failed.connect(func(reason): result.text = reason)
	puppet.body_impact.connect(
		func(part, _point, _normal, force, _speed):
			result.text = "%s   /   %.1f N·s" % [Part.keys()[part], force]
	)
	sk.add_child(puppet)
	result.text = ""
	if height > 0:
		puppet.fall()


func _hud() -> void:
	var hud := CanvasLayer.new()
	add_child(hud)
	var panel := PanelContainer.new()
	hud.add_child(panel)
	panel.position = Vector2(28, 28)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color("0c1a28ed")
	bg.set_content_margin_all(22)
	bg.set_corner_radius_all(8)
	panel.add_theme_stylebox_override("panel", bg)
	var stack := VBoxContainer.new()
	panel.add_child(stack)
	var title := Label.new()
	title.text = "PUPPET   /   3D"
	title.add_theme_color_override("font_color", JADE)
	title.add_theme_font_size_override("font_size", 18)
	stack.add_child(title)
	state.add_theme_font_size_override("font_size", 23)
	stack.add_child(state)
	var help := Label.new()
	help.text = "\n1 – 4     Empurrar\n5            Contra a parede\nB            Esbarrão\nH C U L  Cabeça, peito, barriga, perna\nT / J       Rasteira / queda\nK / R      Morrer / levantar\nG            Diagnóstico\nEspaço   Repor\n\nClique    Golpe localizado\nDireito   Rodar a câmara\nRoda      Aproximar\n"
	help.add_theme_font_size_override("font_size", 15)
	help.add_theme_color_override("font_color", Color("d3e4eb"))
	stack.add_child(help)
	result.add_theme_color_override("font_color", ORANGE)
	stack.add_child(result)


func _process(delta: float) -> void:
	if puppet.info.get("ticks", 0) > 0:
		target = target.lerp(puppet.center(), 1 - exp(-5 * delta))
		state.text = "%s   ·   %d apoios" % [puppet.mode, puppet.info.feet_down]
	camera.position = (
		target + Vector3(sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch)) * distance
	)
	camera.look_at(target)
	camera.h_offset = -0.45


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		yaw -= event.relative.x * 0.008
		pitch = clampf(pitch + event.relative.y * 0.005, 0.04, 1.4)
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				distance = maxf(1.5, distance - 0.3)
			MOUSE_BUTTON_WHEEL_DOWN:
				distance = minf(12.0, distance + 0.3)
			MOUSE_BUTTON_LEFT:
				if not puppet.info.has("detail"):
					return
				var start := camera.project_ray_origin(event.position)
				var dir := camera.project_ray_normal(event.position)
				var hit := puppet.intersect_ray(start, start + dir * 50)
				if hit.has("part"):
					puppet.hit(hit.part, dir * 17, hit.point)
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_1:
				puppet.push(Vector3.RIGHT * 28)
			KEY_2:
				puppet.push(Vector3.LEFT * 45)
			KEY_3:
				puppet.push(Vector3.FORWARD * 70)
			KEY_4:
				puppet.push(Vector3.RIGHT * 145)
			KEY_5:
				puppet.push(Vector3.BACK * 115)
			KEY_B:
				puppet.bump(
					Part.UPPER_ARM_L, Vector3.RIGHT * 12, sk.position + Vector3(-1, 1.4, -1)
				)
			KEY_H:
				puppet.hit(Part.HEAD, Vector3.BACK * 16)
			KEY_C:
				puppet.hit(Part.SPINE_UPPER, Vector3.BACK * 22)
			KEY_U:
				puppet.hit(Part.SPINE_LOWER, Vector3.BACK * 22)
			KEY_L:
				puppet.hit(Part.CALF_R, Vector3.LEFT * 28)
			KEY_T:
				puppet.trip(Puppet.BodySide.RIGHT, Vector3.FORWARD * 36)
			KEY_J:
				reset(4.0)
			KEY_K:
				puppet.kill()
			KEY_R:
				puppet.revive()
			KEY_G:
				debug = not debug
				puppet.debug_draw = debug
			KEY_SPACE:
				reset()
