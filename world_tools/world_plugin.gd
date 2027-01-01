@tool
extends EditorPlugin
## Shared by the independent world authoring docks. Only the active dock owns input.
const Icons = preload("icons.gd")
const BRUSH_GROUP := &"_world_brush_controls"
var switcher: HBoxContainer
var dock: EditorDock
var panel: VBoxContainer
var accent: Color
var enabled: CheckButton
var radius: SpinBox
var brush_center := Vector3.INF
var drag: Array[Vector3] = []
var view: Camera3D
var mode_id := 0
var modes: Array[Button] = []
var readout: Label
var ground_node: Node


func setup(title: String, key: String, icon_name: String, color: Color) -> void:
	add_to_group(&"_world_tool_plugins")
	set_force_draw_over_forwarding_enabled()
	accent = color
	dock = EditorDock.new()
	dock.title = title
	dock.layout_key = key
	dock.default_slot = EditorDock.DOCK_SLOT_RIGHT_BL
	dock.icon_name = icon_name
	dock.dock_icon = Icons.make(key, accent)
	dock.force_show_icon = true
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dock.add_child(scroll)
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 6)
	scroll.add_child(margin)
	panel = VBoxContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_constant_override("separation", 6)
	margin.add_child(panel)
	switcher = HBoxContainer.new()
	panel.add_child(switcher)
	add_dock(dock)
	get_tree().call_group_flags(
		SceneTree.GROUP_CALL_DEFERRED | SceneTree.GROUP_CALL_UNIQUE,
		"_world_tool_plugins",
		"_refresh_switcher"
	)


func world_tool(key: String) -> EditorPlugin:
	for plugin in get_tree().get_nodes_in_group("_world_tool_plugins"):
		if is_instance_valid(plugin.dock) and plugin.dock.layout_key == key:
			return plugin
	return null


func _refresh_switcher() -> void:
	for child in switcher.get_children():
		switcher.remove_child(child)
		child.queue_free()
	for plugin in get_tree().get_nodes_in_group("_world_tool_plugins"):
		if not is_instance_valid(plugin.dock):
			continue
		var tab := Button.new()
		tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tab.icon = plugin.dock.dock_icon
		tab.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		tab.tooltip_text = plugin.dock.title
		tab.flat = plugin != self
		tab.pressed.connect(plugin.dock.make_visible)
		switcher.add_child(tab)
	switcher.visible = switcher.get_child_count() > 1


func _exit_tree() -> void:
	if is_instance_valid(enabled):
		enabled.button_pressed = false
	remove_from_group("_world_tool_plugins")
	get_tree().call_group("_world_tool_plugins", "_refresh_switcher")
	remove_dock(dock)
	dock.queue_free()


func icon(key: String) -> Texture2D:
	if Icons.PATHS.has(key):
		return Icons.make(key, accent)
	var theme := EditorInterface.get_editor_theme()
	return theme.get_icon(key if theme.has_icon(key, "EditorIcons") else "Node3D", "EditorIcons")


func section(title: String, glyph: String) -> void:
	var row := HBoxContainer.new()
	panel.add_child(row)
	var image := TextureRect.new()
	image.texture = icon(glyph)
	image.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	image.self_modulate = accent
	row.add_child(image)
	var l := Label.new()
	l.text = title
	l.add_theme_color_override("font_color", accent)
	row.add_child(l)
	var line := HSeparator.new()
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(line)


func label(title: String) -> Label:
	var l := Label.new()
	l.text = title
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(l)
	return l


func action(title: String, glyph: String, callback: Callable, host: Control = null) -> Button:
	var button := Button.new()
	button.text = title
	button.icon = icon(glyph)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(callback)
	(host if host else panel).add_child(button)
	return button


func check(title: String, value := false) -> CheckButton:
	var toggle := CheckButton.new()
	toggle.text = title
	toggle.button_pressed = value
	panel.add_child(toggle)
	return toggle


func choices(title: String, options: Array) -> OptionButton:
	if title:
		label(title)
	var choice := OptionButton.new()
	choice.fit_to_longest_item = false
	for option in options:
		choice.add_item(option)
	panel.add_child(choice)
	return choice


func number(title: String, low: float, high: float, step: float, initial: float) -> SpinBox:
	var row := HBoxContainer.new()
	panel.add_child(row)
	var spin := SpinBox.new()
	spin.min_value = low
	spin.max_value = high
	spin.step = step
	spin.value = initial
	spin.tooltip_text = title
	var slider := HSlider.new()
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.custom_minimum_size.x = 40
	slider.tooltip_text = title
	var l := Label.new()
	l.text = title
	row.add_child(l)
	row.add_child(slider)
	row.add_child(spin)
	spin.share(slider)
	return spin


func tiles(options: Array, glyphs: Array, columns := 2) -> void:
	var grid := GridContainer.new()
	grid.columns = columns
	panel.add_child(grid)
	var group := ButtonGroup.new()
	for i in options.size():
		var item := action(options[i], glyphs[i], choose.bind(i), grid)
		item.add_theme_color_override("icon_pressed_color", Color.WHITE)
		item.toggle_mode = true
		item.button_group = group
		item.tooltip_text = options[i]
		item.custom_minimum_size.y = 30 * EditorInterface.get_editor_scale()
		item.clip_text = true
		modes.append(item)
	choose(0)


func choose(index: int) -> void:
	mode_id = index
	for i in modes.size():
		modes[i].set_pressed_no_signal(i == index)
	for i in modes.size():
		modes[i].self_modulate = accent if i == index else Color.WHITE
	cancel_drag()


func brush(title: String, initial_radius: float = 0.) -> void:
	enabled = check(title)
	enabled.add_to_group(BRUSH_GROUP)
	enabled.toggled.connect(_toggle)
	dock.visibility_changed.connect(
		func():
			if not dock.is_visible_in_tree():
				enabled.button_pressed = false
	)
	scene_changed.connect(func(_scene): enabled.button_pressed = false)
	set_input_event_forwarding_always_enabled()
	if initial_radius > 0.:
		radius = number("Raio (m)", 1, 48, .25, initial_radius)
		radius.value_changed.connect(func(_value): update_overlays())
	readout = label("")
	readout.visible = false


func _toggle(on: bool) -> void:
	if on:
		for other in get_tree().get_nodes_in_group(BRUSH_GROUP):
			if other != enabled:
				other.button_pressed = false
		EditorInterface.set_main_screen_editor("3D")
		var root := EditorInterface.get_edited_scene_root()
		ground_node = root.get_node_or_null("Terrain") if root else null
	cancel_drag()


func cancel_drag() -> void:
	drag.clear()
	brush_center = Vector3.INF
	if readout:
		readout.visible = false
	update_overlays()


# Fill gaps between mouse events without bridging a jump to a distant surface.
func stamps(max_gap := 64.) -> Array[Vector3]:
	var result: Array[Vector3] = [drag[0]]
	for i in range(1, drag.size()):
		var distance := drag[i].distance_to(drag[i - 1])
		var steps := ceili(distance / maxf(.5, radius.value * .5)) if distance <= max_gap else 1
		for j in range(1, steps + 1):
			result.append(drag[i - 1].lerp(drag[i], float(j) / steps))
	return result


func ready_to_paint() -> bool:
	return EditorInterface.get_edited_scene_root() is Node3D


func surface(origin: Vector3, direction: Vector3) -> Vector3:
	if is_instance_valid(ground_node) and "field" in ground_node:
		var field: Object = ground_node.get("field")
		if not field:
			return Vector3.INF
		return field.call("raycast", origin, direction, 5000.).get("position", Vector3.INF)
	var p: Variant = Plane(Vector3.UP, 0.).intersects_ray(origin, direction)
	return p if p != null else Vector3.INF


func _forward_3d_gui_input(camera: Camera3D, event: InputEvent) -> int:
	if not enabled or not enabled.button_pressed:
		return AFTER_GUI_INPUT_PASS
	if event is InputEventKey and event.pressed:
		if event.keycode == KEY_ESCAPE:
			if drag.is_empty():
				enabled.button_pressed = false
			else:
				cancel_drag()
			return AFTER_GUI_INPUT_STOP
		if radius and event.keycode in [KEY_BRACKETLEFT, KEY_BRACKETRIGHT]:
			radius.value += (
				(-1 if event.keycode == KEY_BRACKETLEFT else 1) * maxf(.25, radius.value * .1)
			)
			return AFTER_GUI_INPUT_STOP
	if not ready_to_paint():
		if not drag.is_empty():
			cancel_drag()
		return AFTER_GUI_INPUT_PASS
	if not event is InputEventMouse:
		return AFTER_GUI_INPUT_PASS
	if (
		event.alt_pressed
		or event.button_mask & (MOUSE_BUTTON_MASK_RIGHT | MOUSE_BUTTON_MASK_MIDDLE)
	):
		cancel_drag()
		return AFTER_GUI_INPUT_PASS
	if event is InputEventMouseButton and event.button_index != MOUSE_BUTTON_LEFT:
		return AFTER_GUI_INPUT_PASS
	view = camera
	brush_center = surface(
		camera.project_ray_origin(event.position), camera.project_ray_normal(event.position)
	)
	readout.visible = brush_center.is_finite()
	if readout.visible:
		readout.text = "X %.1f   Y %.1f   Z %.1f" % [brush_center.x, brush_center.y, brush_center.z]
	update_overlays()
	if event is InputEventMouseButton:
		if event.pressed and brush_center.is_finite():
			drag = [brush_center]
		elif not event.pressed and not drag.is_empty():
			if brush_center.is_finite() and brush_center.distance_to(drag[-1]) > .05:
				drag.append(brush_center)
			commit_drag()
			drag.clear()
		else:
			return AFTER_GUI_INPUT_PASS
		return AFTER_GUI_INPUT_STOP
	if not drag.is_empty() and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
		drag.clear()
	if drag.is_empty():
		return AFTER_GUI_INPUT_PASS
	if brush_center.is_finite():
		var spacing := minf(radius.value * .3, 5.) if radius else .2
		if drag[-1].distance_to(brush_center) >= spacing:
			drag.append(brush_center)
	return AFTER_GUI_INPUT_STOP


func commit_drag() -> void:
	pass


func line(canvas: Control, a: Vector3, b: Vector3, color: Color) -> void:
	if view.is_position_behind(a) or view.is_position_behind(b):
		return
	var p := view.unproject_position(a)
	var q := view.unproject_position(b)
	canvas.draw_line(p, q, Color(0, 0, 0, .58), 4., true)
	canvas.draw_line(p, q, color, 2., true)


func ring(canvas: Control, center: Vector3, size: float, axis: Vector3, color: Color) -> void:
	var prev := center + Vector3.RIGHT * size
	for i in range(1, 49):
		var t := TAU * i / 48.
		var p := center + (Vector3.RIGHT * cos(t) + axis * sin(t)) * size
		line(canvas, prev, p, color)
		prev = p


func _forward_3d_force_draw_over_viewport(canvas: Control) -> void:
	if (
		not enabled
		or not enabled.button_pressed
		or not is_instance_valid(view)
		or not brush_center.is_finite()
	):
		return
	if view.is_position_behind(brush_center):
		return
	if radius:
		ring(canvas, brush_center, radius.value, Vector3.BACK, accent)
		draw_path(canvas)
	var p := view.unproject_position(brush_center)
	canvas.draw_circle(p, 5., Color(0, 0, 0, .7))
	canvas.draw_circle(p, 3., accent)
	draw_tool(canvas)


func draw_path(canvas: Control) -> void:
	for i in range(1, drag.size()):
		line(canvas, drag[i - 1], drag[i], accent)


func draw_tool(_canvas: Control) -> void:
	pass


func edit(node: Node, title: String, changes: Dictionary) -> void:
	var undo := get_undo_redo()
	undo.create_action(title, UndoRedo.MERGE_DISABLE, node)
	for key: String in changes:
		undo.add_do_property(node, key, changes[key])
		undo.add_undo_property(node, key, node.get(key))
	undo.commit_action()


func selection_for(script: Script) -> Node:
	var root := EditorInterface.get_edited_scene_root()
	if not root:
		return null
	for node in EditorInterface.get_selection().get_selected_nodes():
		if is_instance_of(node, script) and (node == root or node.owner == root):
			return node
	if is_instance_of(root, script):
		return root
	for node in root.get_children():
		if is_instance_of(node, script) and node.owner == root:
			return node
	return null
