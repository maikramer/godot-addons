extends Node3D
@onready var basin: Node = $Bacia
@onready var cam: Camera3D = $Camera
@onready var sky: Node = $Elements
var status := Label.new()
var help := Label.new()
var level := 0.
var brush := 0
var target := Vector3.ZERO
var radius := 48.
var yaw := .52
var pitch := .71
var tick := 0.
const SAVE_PATH := "user://elements_bacia_v1.save"
const WEATHER := [
	"Automático",
	"Céu limpo",
	"Parcialmente nublado",
	"Nublado",
	"Neblina",
	"Garoa",
	"Chuva",
	"Temporal",
	"Neve",
	"Nevasca",
	"Tempestade de areia"
]


func _ready() -> void:
	if not basin.running:
		return
	level = basin.water_level
	basin.set_paths(
		[
			{
				"points":
				[[-67, 0, 27], [-32, 0, 17], [-3, 0, 24], [14, 0, 19], [36, 0, 26], [50, 0, 62]],
				"half_width_m": 1.7,
				"rut_depth_m": .09,
				"kind": "Gravel"
			}
		]
	)
	basin.scatter()
	var overlay := CanvasLayer.new()
	add_child(overlay)
	for label in [status, help]:
		label.add_theme_constant_override("outline_size", 6)
		label.add_theme_color_override("font_outline_color", Color(0, 0, 0, .63))
		label.add_theme_color_override("font_color", Color("fff4d8"))
		overlay.add_child(label)
	status.position = Vector2(28, 22)
	status.add_theme_font_size_override("font_size", 20)
	help.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	help.position = Vector2(28, get_viewport().get_visible_rect().size.y - 68)
	help.text = "1–5   Pincel     Clique   Aplicar     F   Fonte     R   Rocha na água     P   Pegada     E   Erosão     ← →   Clima\nBotão direito   Orbitar     Roda   Zoom     WASD   Mover     F5/F9   Salvar/Restaurar     H   Painel     F2   Vale"
	target = Vector3(-10., level, 5.)
	_camera()


func _camera() -> void:
	cam.position = (
		target + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * radius
	)
	cam.look_at(target)


func _process(dt: float) -> void:
	if not basin.running:
		return
	var v := Vector2(
		float(Input.is_key_pressed(KEY_D)) - float(Input.is_key_pressed(KEY_A)),
		float(Input.is_key_pressed(KEY_S)) - float(Input.is_key_pressed(KEY_W))
	)
	if v.length_squared() > 0.:
		target += Vector3(v.x, 0, v.y).rotated(Vector3.UP, yaw) * dt * minf(20., radius)
		_camera()
	tick += dt
	if tick < .2:
		return
	tick = 0.
	var point: Variant = _pointer()
	if point == null:
		return
	var q: Dictionary = basin.field.query(Vector2(point.x, point.z))
	if q.is_empty():
		return
	status.text = (
		"Bacia   /   %s    ·    %s    ·    %.2f m de água    ·    %.1f cm de neve    ·    %.1f m/s"
		% [
			["Elevar", "Rebaixar", "Suavizar", "Nivelar", "Ruído"][brush],
			WEATHER[sky.PRESETS.find(sky.state.weather)],
			q.water_depth,
			q.snow_depth * 100.,
			basin.motion.wind_at(point + Vector3.UP * 10.).length()
		]
	)


func _pointer() -> Variant:
	var cursor := get_viewport().get_mouse_position()
	return basin.field.raycast(cam.project_ray_origin(cursor), cam.project_ray_normal(cursor), 300.)


func _unhandled_input(event: InputEvent) -> void:
	if not basin.running:
		return
	if event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		yaw -= event.relative.x * .005
		pitch = clampf(pitch + event.relative.y * .005, .08, 1.48)
		_camera()
	var key := 0
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			radius = maxf(3., radius / 1.12)
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			radius = minf(145., radius * 1.12)
		_camera()
		if event.button_index == MOUSE_BUTTON_LEFT:
			key = KEY_SPACE
	elif event is InputEventKey and event.pressed and not event.echo:
		key = event.keycode
	else:
		return
	var f = basin.field
	match key:
		KEY_F2:
			get_tree().change_scene_to_file("res://demo/vale.tscn")
		KEY_H:
			help.visible = not help.visible
			status.visible = help.visible
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5:
			brush = key - KEY_1
		KEY_E:
			f.erosion = not f.erosion
			f.thermal = f.erosion
		KEY_LEFT, KEY_RIGHT:
			sky.force_weather(
				sky.PRESETS[posmod(
					sky.PRESETS.find(sky.weather) + (1 if key == KEY_RIGHT else -1),
					sky.PRESETS.size()
				)]
			)
		KEY_F5:
			var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
			if file:
				file.store_var({"terrain": f.snapshot(), "sky": sky.snapshot()})
				file.close()
		KEY_F9:
			if not FileAccess.file_exists(SAVE_PATH):
				return
			var file := FileAccess.open(SAVE_PATH, FileAccess.READ)
			var save: Variant = file.get_var(false) if file else null
			if (
				save is Dictionary
				and save.get("terrain") is Dictionary
				and save.get("sky") is Dictionary
			):
				if f.restore(save.terrain) and sky.restore(save.sky):
					basin.set_paths(f.routes)
					basin.scatter()
		KEY_F, KEY_R, KEY_SPACE, KEY_P:
			var p: Variant = _pointer()
			if p == null:
				return
			basin.focus = p
			var q: Dictionary = f.query(Vector2(p.x, p.z))
			if q.is_empty():
				return
			if key == KEY_SPACE:
				f.sculpt(Vector2(p.x, p.z), 5., f.BRUSHES[brush], .84, level)
				basin.scatter()
			elif key == KEY_P:
				basin.motion.imprint(p, Vector2(.26, .16), yaw, 2300.)
			elif key == KEY_F:
				if f.sources.size() < 64:
					f.sources.append([p.x, p.z, 1.5, -.25 if event.shift_pressed else .25])
			else:
				p.y += q.water_depth
				basin.motion.displace(p, Vector3.ONE * .92, Quaternion.IDENTITY, p.y + 1.8, p.y)
