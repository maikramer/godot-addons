@tool
extends "res://addons/world_tools/world_plugin.gd"
const Controller = preload("res://addons/godot_elements/elements.gd")
const PROFILES := ["Temperate", "Alpine", "Desert", "Tropical", "Tundra"]
const WEATHER := [
	"Automático",
	"Céu limpo",
	"Poucas nuvens",
	"Encoberto",
	"Névoa",
	"Garoa",
	"Chuva",
	"Trovoada",
	"Neve",
	"Nevasca",
	"Tempestade de areia"
]
var year: SpinBox
var month: OptionButton
var day: SpinBox
var profile: OptionButton
var clock: Label
var timeline: Control
var play: Button
var settings := {}
var apply: Button
var compass: CheckButton
var toggle: CheckButton
var hour: HSlider
var kind: OptionButton
var status: Label
var target: Controller
var initial: Dictionary = {}
var timer := 0.
var block := false


func _enter_tree() -> void:
	setup("Elements", "GodotElements", "WorldEnvironment", Color("90cdff"))
	section("Luz e tempo", "GodotElements")
	toggle = check("Prévia do céu")
	var row := HBoxContainer.new()
	panel.add_child(row)
	clock = Label.new()
	clock.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	clock.add_theme_font_size_override("font_size", 22)
	row.add_child(clock)
	play = action("Ciclo", "Play", func(): toggle.button_pressed = true, row)
	play.toggle_mode = true
	timeline = Control.new()
	timeline.custom_minimum_size.y = 36.
	panel.add_child(timeline)
	timeline.draw.connect(_draw_day)
	timeline.gui_input.connect(_seek)
	hour = HSlider.new()
	hour.max_value = 23.999
	hour.step = .001
	panel.add_child(hour)
	var quick := HBoxContainer.new()
	panel.add_child(quick)
	for i in [6, 12, 18, 22]:
		(
			action("%dh" % i, "GodotElements" if i < 19 else "moon", _time_at.bind(i), quick)
			. add_theme_constant_override("h_separation", 1)
		)
	kind = choices("Tempo", WEATHER)
	for i in kind.item_count:
		kind.set_item_icon(
			i,
			icon(
				[
					"Reload",
					"GodotElements",
					"cloud",
					"cloud",
					"mist",
					"rain",
					"rain",
					"storm",
					"snow",
					"snow",
					"mist"
				][i]
			)
		)
	compass = check("Bússola no 3D", true)
	status = label("")
	apply = action("Aplicar à cena", "Save", _commit)
	action("Restaurar da cena", "Reload", _restore)
	section("Clima e localização", "WorldEnvironment")
	profile = choices("Perfil", ["Temperado", "Alpino", "Deserto", "Tropical", "Tundra"])
	year = number("Ano", 1, 9999, 1, 2026)
	month = choices(
		"",
		[
			"Janeiro",
			"Fevereiro",
			"Março",
			"Abril",
			"Maio",
			"Junho",
			"Julho",
			"Agosto",
			"Setembro",
			"Outubro",
			"Novembro",
			"Dezembro"
		]
	)
	day = number("Dia", 1, 31, 1, 1)
	year.value_changed.connect(_calendar)
	month.item_selected.connect(_calendar)
	day.value_changed.connect(_update)
	_setting("latitude", "Latitude", -90., 90., .001)
	_setting("longitude", "Longitude", -180., 180., .001)
	_setting("utc_offset", "UTC", -14., 14., .25)
	_setting("time_scale", "Ritmo", 0., 3600., 1.)
	section("Iluminação", "Light3D")
	_setting("sky_diffuse", "Difusa", 0., 1., .01)
	_setting("moon_minimum", "Lua °", 0., 85., 1.)
	_setting("moon_scale", "Escala", .5, 6., .1)
	_setting("floor_ev", "EV mín.", 0., 20., .1)
	toggle.toggled.connect(_switch)
	hour.value_changed.connect(_update)
	kind.item_selected.connect(_update)
	profile.item_selected.connect(_update)
	compass.toggled.connect(func(_on): update_overlays())
	scene_changed.connect(_scene)
	_scene.call_deferred(EditorInterface.get_edited_scene_root())
	if "--elements-editor-test" in OS.get_cmdline_user_args():
		_verify.call_deferred()


func _scene(root: Node) -> void:
	toggle.button_pressed = false
	target = null
	if is_instance_valid(root):
		if root is Controller:
			target = root
		else:
			target = selection_for(Controller) as Controller
			if not target:
				target = root.find_child("Elements", true, false) as Controller
	var available := is_instance_valid(target)
	toggle.disabled = not available
	play.disabled = not available
	apply.disabled = not available
	status.text = (
		"Ative a prévia para experimentar a hora e o clima."
		if available
		else "Abra uma cena com um nó Elements."
	)
	if available:
		block = true
		hour.value = target.start_hour
		kind.select(Controller.PRESETS.find(target.weather))
		profile.select(PROFILES.find(target.profile))
		year.value = target.date.x
		month.select(target.date.y - 1)
		_calendar(0.)
		day.value = target.date.z
		for key in settings:
			settings[key].value = target.get(key)
		_clock()
		block = false


func _switch(on: bool) -> void:
	if not is_instance_valid(target):
		return
	if on:
		for key in _values():
			initial[key] = target.get(key)
		target.activate()
		if not target._active:
			toggle.button_pressed = false
			status.text = "Configure Environment e Sun no inspetor."
			return
		_update(0.)
	else:
		play.button_pressed = false
		target.deactivate()
		update_overlays()
		for key in initial:
			target.set(key, initial[key])
		initial.clear()
		status.text = "Prévia desligada"


func _update(_value: float) -> void:
	_clock()
	if block or not is_instance_valid(target) or not toggle.button_pressed:
		return
	target.date = Vector3i(int(year.value), month.selected + 1, int(day.value))
	target.profile = PROFILES[profile.selected]
	for key in settings:
		target.set(key, settings[key].value)
	target.start_hour = hour.value
	target.hours = hour.value
	target.force_weather(Controller.PRESETS[kind.selected])
	update_overlays()
	_read()


func _read() -> void:
	if target.state.is_empty():
		return
	var d := target.state
	var weather_id := Controller.PRESETS.find(d.weather)
	status.text = (
		"%02d:%02d   ·   %s\nSol %.1f°   ·   Lua %.0f%%\n%.1f °C   ·   %.1f m/s\n%.1f mm/h   ·   EV %.2f"
		% [
			int(d.hour),
			int(fmod(d.hour, 1.) * 60.),
			WEATHER[weather_id] if weather_id >= 0 else d.weather,
			d.sky.altitude,
			100. * d.sky.illuminated,
			d.temperature_c,
			d.wind_speed_ms,
			d.precipitation_mm_h,
			target.ev
		]
	)


func _process(dt: float) -> void:
	if play.button_pressed and toggle.button_pressed:
		hour.value = fposmod(hour.value + dt * 1.5, 24.)
	timer += dt
	if timer > .4 and is_instance_valid(target) and toggle.button_pressed:
		timer = 0.
		_read()


func _commit() -> void:
	if not is_instance_valid(target):
		return
	toggle.button_pressed = false
	edit(target, "Elements · céu e clima", _values())
	status.text = "Alteração aplicada à cena. Ctrl+Z desfaz."


func _verify() -> void:
	for i in 900:
		if is_instance_valid(target):
			break
		await get_tree().process_frame
	if not is_instance_valid(target):
		get_tree().quit(1)
		return
	var start := target.start_hour
	var state := target.weather
	var observer := target.get_node(target.environment_path) as WorldEnvironment
	var original := observer.environment
	toggle.button_pressed = true
	hour.value = 22.42
	kind.select(6)
	_update(0.)
	var ok: bool = target.state.weather == "Rain" and is_equal_approx(target.state.hour, 22.42)
	_commit()
	ok = ok and observer.environment == original and target.weather == "Rain"
	var undo := get_undo_redo()
	undo.get_history_undo_redo(undo.get_object_history_id(target)).undo()
	ok = ok and target.weather == state and target.start_hour == start
	print("Elements editor ", ok)
	get_tree().quit(int(not ok))


func _exit_tree() -> void:
	toggle.button_pressed = false
	super._exit_tree()


func _apply_changes() -> void:
	if is_instance_valid(toggle):
		toggle.button_pressed = false


func _calendar(_value: float) -> void:
	var y := int(year.value)
	var leap := y % 400 == 0 or (y % 4 == 0 and y % 100 != 0)
	day.max_value = [31, 29 if leap else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month.selected]
	_update(0.)


func _setting(key: String, title: String, low: float, high: float, step: float) -> void:
	var spin := number(title, low, high, step, low)
	spin.value_changed.connect(_update)
	settings[key] = spin


func _values() -> Dictionary:
	var changes := {
		"date": Vector3i(int(year.value), month.selected + 1, int(day.value)),
		"start_hour": hour.value,
		"weather": Controller.PRESETS[kind.selected],
		"profile": PROFILES[profile.selected]
	}
	for key in settings:
		changes[key] = settings[key].value
	return changes


func _restore() -> void:
	_scene(EditorInterface.get_edited_scene_root())


func _clock() -> void:
	var minutes := mini(1439, roundi(hour.value * 60.))
	clock.text = "%02d:%02d" % [minutes / 60, minutes % 60]
	timeline.queue_redraw()


func _time_at(h: int) -> void:
	hour.value = h


func _seek(event: InputEvent) -> void:
	if event is InputEventMouse and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		hour.value = event.position.x * 24. / timeline.size.x


func _draw_day() -> void:
	var colors := [
		Color("202546"),
		Color("494572"),
		Color("faa772"),
		Color("88ccea"),
		Color("b2e4ff"),
		Color("88ccea"),
		Color("f38c60"),
		Color("564672"),
		Color("202546")
	]
	var width := timeline.size.x
	for i in 96:
		var t := i / 12.
		var c: Color = colors[int(t)].lerp(colors[int(t) + 1], fmod(t, 1.))
		timeline.draw_rect(Rect2(i * width / 96., 0., width / 96. + 1., 36.), c)
	var x := width * hour.value / 24.
	timeline.draw_line(Vector2(x, 0), Vector2(x, 36), Color.WHITE, 2.)
	timeline.draw_circle(Vector2(x, 18.), 6., Color("203050"))
	timeline.draw_circle(Vector2(x, 18.), 4., Color.WHITE)


func _forward_3d_force_draw_over_viewport(canvas: Control) -> void:
	if (
		not toggle.button_pressed
		or not compass.button_pressed
		or not is_instance_valid(target)
		or target.state.is_empty()
	):
		return
	var camera := EditorInterface.get_editor_viewport_3d(0).get_camera_3d()
	if not camera:
		return
	var center := Vector2(78., 116.)
	canvas.draw_circle(center, 50., Color(0.04, 0.08, 0.12, .78))
	canvas.draw_arc(center, 46., 0., TAU, 48, accent, 1.5, true)
	var north := Vector2.UP.rotated(camera.global_rotation.y)
	canvas.draw_string(
		ThemeDB.fallback_font,
		center + north * 36. + Vector2(-4, 4),
		"N",
		HORIZONTAL_ALIGNMENT_LEFT,
		-1,
		12
	)
	var sky: Dictionary = target.state.sky
	for key in ["sun", "moon", "wind"]:
		var v := target.wind.normalized() if key == "wind" else Vector2(sky[key][0], sky[key][2])
		var end := center + v.rotated(camera.global_rotation.y) * 39.
		var color := (
			Color("8ee5ba") if key == "wind" else (Color("ffd481") if key == "sun" else accent)
		)
		if key != "wind" and sky[key][1] < 0:
			color.a = .4
		canvas.draw_line(center, end, color, 2., true)
		if key == "wind":
			for sign in [-1., 1.]:
				canvas.draw_line(
					end, end + (center - end).normalized().rotated(sign * .55) * 8., color, 2., true
				)
		else:
			canvas.draw_circle(end, 5., color)
