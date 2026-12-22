@tool
extends "res://addons/world_tools/world_plugin.gd"

const Fence = preload("fence.gd")
const STYLES := [
	"pasture_rail",
	"paddock_3rail",
	"plank_board",
	"picket",
	"palisade",
	"wattle",
	"lattice",
	"crossbuck",
	"rope",
	"gate"
]
const HEIGHTS := [1.22, 1.28, 1.35, 1.05, 1.95, 1.02, 1.48, 1.32, .98, 1.65]
const SPACING := [3., 2.6, 3., 3., 2.5, 2.2, 2.1, 3., 2.5, 3.]
const COLLISIONS := ["segment", "posts", "none"]
var points: Array[Vector3] = []
var height: SpinBox
var spacing: SpinBox
var angle: SpinBox
var closed: CheckButton
var snap: CheckButton
var collider: OptionButton
var wood: OptionButton
var materials := [""]
var info: Label
var apply: Button
var finish: Button
var back: Button
var source_scene: Button
var target: Fence
var gizmo := Guides.new()


class Guides:
	extends EditorNode3DGizmoPlugin

	func _get_gizmo_name() -> String:
		return "Cercas"

	func _has_gizmo(node: Node3D) -> bool:
		return node is Fence

	func _redraw(g: EditorNode3DGizmo) -> void:
		g.clear()
		var fence := g.get_node_3d() as Fence
		if not fence.curve or not fence.active or not fence.is_inside_tree():
			return
		if not EditorInterface.get_selection().get_selected_nodes().has(fence):
			return
		var edges := PackedVector3Array()
		var h := (
			Vector3.UP
			* float(fence.overrides.get("height", HEIGHTS[maxi(0, STYLES.find(fence.style))]))
		)
		for p in fence.posts:
			edges.append_array([p, p + h])
		for i in fence.curve.point_count:
			var next := (i + 1) % fence.curve.point_count
			if next or fence.closed:
				edges.append_array(
					[
						fence.curve.get_point_position(i) + h,
						fence.curve.get_point_position(next) + h
					]
				)
		if edges.size():
			g.add_lines(edges, get_material("guide", g))


func _enter_tree() -> void:
	setup("Cercas", "GodotFence", "Path3D", Color("f5b584"))
	gizmo.create_material("guide", accent, false, true)
	add_node_3d_gizmo_plugin(gizmo)
	section("Modelo", "GodotFence")
	tiles(
		[
			"Pasto",
			"Curral",
			"Tábuas",
			"Jardim",
			"Paliçada",
			"Vime",
			"Treliça",
			"Cruzeta",
			"Corda",
			"Portão"
		],
		STYLES
	)
	brush("Traçar no 3D")
	info = label("")
	var row := HBoxContainer.new()
	panel.add_child(row)
	back = action("Voltar", "Undo", _pop, row)
	finish = action("Criar", "Add", _finish, row)
	closed = check("Fechar perímetro")
	closed.toggled.connect(func(_on): _status())
	snap = check("Grade de 0,5 m")
	section("Construção", "Tools")
	height = number("Altura", .2, 16, .05, 1.22)
	spacing = number("Vão", .3, 32, .05, 3.)
	angle = number("Abrir °", 0., 150., 1., 0.)
	collider = choices("Colisão", ["Por vão", "Nos postes", "Sem colisão"])
	wood = choices("Madeira", ["Do modelo"])
	wood.add_theme_constant_override("icon_max_width", 24)
	for dir in DirAccess.get_directories_at(Fence.Materials.ROOT):
		if dir.begins_with("wood_"):
			materials.append(dir)
			var albedo := load(Fence.Materials.ROOT + dir + "/albedo.webp") as Texture2D
			wood.add_icon_item(albedo, dir.trim_prefix("wood_").capitalize())
			wood.get_popup().set_item_icon_max_width(wood.item_count - 1, 24)
	apply = action("Aplicar à seleção", "Save", _apply)
	action("Inverter caminho", "Reverse", _reverse)
	source_scene = action("Abrir cercas da cena", "PackedScene", _open_scene)
	label(
		"Clique nos vértices · Enter cria · Backspace volta · Esc cancela. Ajuste a curva com as alças de Path3D."
	)
	EditorInterface.get_selection().selection_changed.connect(_selection)
	scene_changed.connect(func(_root): _selection.call_deferred())
	choose(0)
	_selection.call_deferred()


func _exit_tree() -> void:
	remove_node_3d_gizmo_plugin(gizmo)
	super._exit_tree()


func choose(i: int) -> void:
	super.choose(i)
	if height:
		height.min_value = .5 if i == 9 else .2
		height.value = HEIGHTS[i]
		spacing.value = SPACING[i]
		angle.get_parent().visible = i == 9
		closed.visible = i != 9
		_status()


func _fence_scene() -> String:
	var root := EditorInterface.get_edited_scene_root()
	if root:
		for child in root.get_children():
			if (
				not child.scene_file_path.is_empty()
				and child.get_children().any(func(n): return n is Fence)
			):
				return child.scene_file_path
	return ""


func _open_scene() -> void:
	var path := _fence_scene()
	if path:
		EditorInterface.open_scene_from_path(path)


func _selection() -> void:
	source_scene.visible = not _fence_scene().is_empty()
	if is_instance_valid(target) and target.rebuilt.is_connected(_rebuilt):
		target.rebuilt.disconnect(_rebuilt)
	target = null
	var root := EditorInterface.get_edited_scene_root()
	for node in EditorInterface.get_selection().get_selected_nodes():
		if node is Fence and (node.owner == root or node == root):
			target = node
			break
	apply.disabled = not target
	if target:
		target.rebuilt.connect(_rebuilt)
		choose(maxi(0, STYLES.find(target.style)))
		height.value = target.overrides.get("height", height.value)
		spacing.value = target.overrides.get("spacing", spacing.value)
		wood.select(maxi(0, materials.find(target.overrides.get("material", ""))))
		collider.select(COLLISIONS.find(target.collider))
		angle.value = target.open_degrees
		closed.button_pressed = target.closed
		_rebuilt()
	_status()


func _rebuilt() -> void:
	target.update_gizmos()
	_status()


func _status() -> void:
	var length := 0.
	for i in range(1, points.size()):
		length += points[i - 1].distance_to(points[i])
	if closed.button_pressed and mode_id != 9 and points.size() > 2:
		length += points[0].distance_to(points[-1])
	finish.disabled = not _valid(points.size())
	back.disabled = points.is_empty()
	info.text = "%d vértices · %.2f m" % [points.size(), length]
	if points.is_empty():
		info.text = "Marque o primeiro ponto no 3D."
		if is_instance_valid(target):
			info.text = (
				target.problem
				if target.problem
				else "%s · %d postes" % [target.name, target.posts.size()]
			)


func _valid(count: int) -> bool:
	return count == 2 if mode_id == 9 else count >= (3 if closed.button_pressed else 2)


func _settings(original: Dictionary) -> Dictionary:
	var values := original.duplicate()
	for key in ["height", "spacing", "material", "kind"]:
		values.erase(key)
	if height.value != HEIGHTS[mode_id]:
		values.height = height.value
	if spacing.value != SPACING[mode_id]:
		values.spacing = spacing.value
	if wood.selected > 0:
		values.material = materials[wood.selected]
	return {
		"style": STYLES[mode_id],
		"closed": closed.button_pressed and mode_id != 9,
		"collider": COLLISIONS[collider.selected],
		"open_degrees": angle.value if mode_id == 9 else 0.,
		"overrides": values
	}


func _apply() -> void:
	if not is_instance_valid(target) or not target.curve:
		return
	if (
		mode_id == 9
		and target.curve.point_count == 2
		and target.curve.get_point_position(0).distance_to(target.curve.get_point_position(1)) > 32.
	):
		info.text = "O portão pode ter até 32 m."
		return
	if not _valid(target.curve.point_count):
		info.text = "Portões usam 2 vértices e perímetros exigem pelo menos 3."
		return
	edit(target, "Cerca · modelo", _settings(target.overrides))


func _reverse() -> void:
	if not is_instance_valid(target) or not target.curve:
		info.text = "Selecione uma Fence3D editável."
		return
	var curve := target.curve.duplicate() as Curve3D
	var count := curve.point_count
	for i in count:
		var j := count - i - 1
		curve.set_point_position(i, target.curve.get_point_position(j))
		curve.set_point_in(i, target.curve.get_point_out(j))
		curve.set_point_out(i, target.curve.get_point_in(j))
		curve.set_point_tilt(i, target.curve.get_point_tilt(j))
	edit(target, "Cerca · inverter", {"curve": curve})


func _toggle(on: bool) -> void:
	super._toggle(on)
	points.clear()
	_status()


func _pop() -> void:
	points.pop_back()
	_status()
	update_overlays()


func _forward_3d_gui_input(camera: Camera3D, event: InputEvent) -> int:
	if enabled.button_pressed and event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_BACKSPACE:
			_pop()
			return AFTER_GUI_INPUT_STOP
		if event.keycode in [KEY_ENTER, KEY_KP_ENTER]:
			_finish()
			return AFTER_GUI_INPUT_STOP
	return super._forward_3d_gui_input(camera, event)


func surface(origin: Vector3, direction: Vector3) -> Vector3:
	var point := super.surface(origin, direction)
	if snap.button_pressed and point.is_finite():
		point = point.snapped(Vector3(.5, 0., .5))
		point = super.surface(point + Vector3.UP * 5., Vector3.DOWN)
	return point


func commit_drag() -> void:
	if mode_id == 9 and points.size() >= 2:
		return
	for p in points:
		if Vector2(p.x, p.z).distance_to(Vector2(drag[0].x, drag[0].z)) < .1:
			return
	if not points.is_empty() and mode_id == 9 and points[0].distance_to(drag[0]) > 32.:
		info.text = "O portão pode ter até 32 m."
		return
	points.append(drag[0])
	_status()


func _finish() -> void:
	var root := EditorInterface.get_edited_scene_root() as Node3D
	if not root or not _valid(points.size()):
		return
	var parent := root
	for layer in get_tree().get_nodes_in_group("fence_editor_layers"):
		if layer is Node3D and layer.owner == root:
			parent = layer
			break
	var fence := Fence.new()
	fence.name = "Portão" if mode_id == 9 else "Cerca"
	fence.curve = Curve3D.new()
	fence.transform = (
		parent.global_transform.affine_inverse() * Transform3D(Basis.IDENTITY, points[0])
	)
	fence.follow = "terrain" if parent != root else "points"
	for p in points:
		fence.curve.add_point(p - points[0])
	var settings := _settings({})
	for key in settings:
		fence.set(key, settings[key])
	var undo := get_undo_redo()
	undo.create_action("Cerca · criar", UndoRedo.MERGE_DISABLE, root)
	undo.add_do_method(parent, "add_child", fence, true)
	undo.add_do_property(fence, "owner", root)
	undo.add_do_reference(fence)
	undo.add_undo_method(parent, "remove_child", fence)
	undo.commit_action()
	enabled.button_pressed = false
	EditorInterface.get_selection().clear()
	EditorInterface.get_selection().add_node(fence)


func draw_tool(canvas: Control) -> void:
	var path: Array[Vector3] = points.duplicate()
	if mode_id != 9 or points.size() < 2:
		path.append(brush_center)
	if closed.button_pressed and mode_id != 9 and path.size() > 2:
		path.append(path[0])
	var offset := Vector3.UP * height.value
	for i in path.size():
		line(canvas, path[i], path[i] + offset, Color.WHITE)
		if i == 0:
			continue
		var a := path[i - 1]
		var b := path[i]
		line(canvas, a, b, accent)
		line(canvas, a + offset, b + offset, accent)
		var spans := clampi(ceili(Vector2(a.x - b.x, a.z - b.z).length() / spacing.value), 1, 512)
		if mode_id != 9:
			for j in range(1, spans):
				var p := a.lerp(b, float(j) / spans)
				line(canvas, p, p + offset, accent)
