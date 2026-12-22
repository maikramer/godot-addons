@tool
extends EditorPlugin
const Controller = preload("res://addons/godot_elements/elements.gd")
var dock: EditorDock
var toggle: CheckButton
var hour: HSlider
var kind: OptionButton
var status: Label
var target: Controller
var initial: Dictionary = {}
var timer := 0.
var block := false


func _enter_tree() -> void:
	dock = EditorDock.new()
	dock.title = "Elements"
	dock.layout_key = "GodotElements"
	dock.default_slot = EditorDock.DOCK_SLOT_RIGHT_BL
	var box := VBoxContainer.new()
	dock.add_child(box)
	toggle = CheckButton.new()
	toggle.text = "Prévia do céu"
	box.add_child(toggle)
	hour = HSlider.new()
	hour.max_value = 23.98
	hour.step = .01
	box.add_child(hour)
	kind = OptionButton.new()
	for preset: String in Controller.PRESETS:
		kind.add_item(preset)
	box.add_child(kind)
	status = Label.new()
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.custom_minimum_size.y = 120.
	box.add_child(status)
	var apply := Button.new()
	apply.text = "Aplicar hora e clima"
	box.add_child(apply)
	add_dock(dock)
	toggle.toggled.connect(_switch)
	hour.value_changed.connect(_update)
	kind.item_selected.connect(_update)
	apply.pressed.connect(_commit)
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
			target = root.find_child("Elements", true, false) as Controller
	var available := is_instance_valid(target)
	toggle.disabled = not available
	status.text = (
		"Ative a prévia para experimentar a hora e o clima."
		if available
		else "Abra uma cena com um nó Elements."
	)
	if available:
		block = true
		hour.value = target.start_hour
		kind.select(Controller.PRESETS.find(target.weather))
		block = false


func _switch(on: bool) -> void:
	if not is_instance_valid(target):
		return
	if on:
		initial = {"weather": target.weather, "start_hour": target.start_hour}
		target.activate()
		_update(0.)
	else:
		target.deactivate()
		for key in initial:
			target.set(key, initial[key])
		initial.clear()
		status.text = "Prévia desligada"


func _update(_value: float) -> void:
	if block or not is_instance_valid(target) or not toggle.button_pressed:
		return
	target.start_hour = hour.value
	target.hours = hour.value
	target.force_weather(kind.get_item_text(kind.selected))
	_read()


func _read() -> void:
	if target.state.is_empty():
		return
	var d := target.state
	status.text = (
		"%02d:%02d   ·   %s\nSol %.1f°   ·   Lua %.0f%%\n%.1f °C   ·   %.1f m/s\n%.1f mm/h   ·   EV %.2f"
		% [
			int(d.hour),
			int(fmod(d.hour, 1.) * 60.),
			d.weather,
			d.sky.altitude,
			100. * d.sky.illuminated,
			d.temperature_c,
			d.wind_speed_ms,
			d.precipitation_mm_h,
			target.ev
		]
	)


func _process(dt: float) -> void:
	timer += dt
	if timer > .4 and is_instance_valid(target) and toggle.button_pressed:
		timer = 0.
		_read()


func _commit() -> void:
	if not is_instance_valid(target):
		return
	toggle.button_pressed = false
	var undo := get_undo_redo()
	undo.create_action("Elements · hora e clima", UndoRedo.MERGE_DISABLE, target)
	undo.add_do_property(target, "start_hour", hour.value)
	undo.add_do_property(target, "weather", kind.get_item_text(kind.selected))
	undo.add_undo_property(target, "start_hour", target.start_hour)
	undo.add_undo_property(target, "weather", target.weather)
	undo.commit_action()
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
	remove_dock(dock)
	dock.queue_free()


func _apply_changes() -> void:
	if is_instance_valid(toggle):
		toggle.button_pressed = false
