@tool
extends "res://addons/world_tools/world_plugin.gd"
const TreeScript = preload("res://addons/godot_flora/tree.gd")
var preset: OptionButton
var gap: SpinBox
var variation: SpinBox
var branch_variation: CheckButton
var search: LineEdit
var target: TreeScript
var info: Label
var field: OptionButton
var amount: SpinBox
var chooser: EditorFileDialog
var schema: Array
var known := {}
var species: Dictionary = {}
const Forest = preload("res://addons/godot_flora/forest.gd")
var preview: Forest
var map_data: Dictionary
var toggle: CheckButton
var catalog: OptionButton
var variant: SpinBox
const MAP = "res://data/flora.json"


class FloraExport:
	extends EditorExportPlugin

	func _get_name() -> String:
		return "GodotFlora"

	func _export_begin(
		_features: PackedStringArray, _debug: bool, _path: String, _flags: int
	) -> void:
		for folder in ["res://addons/godot_flora/templates", "res://data/flora_templates"]:
			if DirAccess.dir_exists_absolute(folder):
				for file in DirAccess.get_files_at(folder):
					if file.ends_with(".flora"):
						var path: String = folder.path_join(file)
						add_file(path, FileAccess.get_file_as_bytes(path), false)


var exporter := FloraExport.new()


func _enter_tree() -> void:
	add_export_plugin(exporter)
	setup("Flora", "GodotFlora", "Tree", Color("82deb2"))
	section("Plantio", "GodotFlora")
	tiles(
		["Árvore", "Bosque", "Remover", "Amostra"], ["GodotFlora", "grove", "Clear", "ColorPick"], 2
	)
	brush("Plantar no 3D", 7.)
	gap = number("Distância", 1., 16., .5, 4.)
	variation = number("Variação", 0., .5, .05, .15)
	branch_variation = CheckButton.new()
	branch_variation.text = "Variar copas por posição"
	branch_variation.tooltip_text = "Gera uma semente por posição no bosque. Desligue para repetir a árvore escolhida."
	branch_variation.button_pressed = true
	panel.add_child(branch_variation)
	choose(0)
	var script_tree := TreeScript.new()
	for prop in script_tree.get_property_list():
		if prop.name == "preset":
			preset = choices("Espécie", Array(prop.hint_string.split(",")))
	script_tree.free()
	info = Label.new()
	info.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(info)
	if FileAccess.file_exists(MAP):
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(MAP))
		if data is Dictionary and data.get("species") is Dictionary:
			map_data = data
			if data.get("stations") is Array:
				toggle = CheckButton.new()
				toggle.text = "Prévia do mapa · 120 m"
				toggle.tooltip_text = "Usa o nó 3D selecionado ou a câmera do editor como centro. Desligue e ligue para mudar de área."
				panel.add_child(toggle)
				toggle.toggled.connect(_preview)
				scene_changed.connect(_clear_preview)
			species = data.species
			catalog = OptionButton.new()
			catalog.fit_to_longest_item = false
			panel.add_child(catalog)
			catalog.add_item("Espécie do addon")
			for key in species:
				if species[key].get("format") == "ron":
					catalog.add_item(key)
			variant = SpinBox.new()
			variant.prefix = "Variante"
			variant.min_value = 1
			variant.visible = false
			panel.add_child(variant)
			catalog.item_selected.connect(_select_species)
	action("Plantar na seleção", "Add", _plant)
	section("Árvore selecionada", "Edit")
	action("Nova semente", "Reload", _next_seed)
	search = LineEdit.new()
	search.placeholder_text = "Filtrar parâmetros…"
	search.clear_button_enabled = true
	search.text_changed.connect(func(_text): _update())
	panel.add_child(search)
	field = OptionButton.new()
	field.fit_to_longest_item = false
	field.item_selected.connect(_show)
	panel.add_child(field)
	amount = SpinBox.new()
	panel.add_child(amount)
	action("Aplicar parâmetro", "Save", _set_field)
	action("Restaurar parâmetro", "Reload", _reset)
	action("Exportar espécie…", "File", _save)
	chooser = EditorFileDialog.new()
	chooser.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE
	chooser.filters = PackedStringArray(["*.tree.ron ; RON", "*.tree.yaml ; YAML"])
	chooser.file_selected.connect(_write)
	panel.add_child(chooser)
	schema = FloraKernel.new().generate({"op": "catalog"}).fields
	EditorInterface.get_selection().selection_changed.connect(_refresh)
	_refresh()
	if "--flora-dock-test" in OS.get_cmdline_user_args():
		_test.call_deferred()


func _clear_preview(_scene: Node) -> void:
	if toggle:
		toggle.button_pressed = false
	_preview(false)


func _preview(on: bool) -> void:
	if is_instance_valid(preview):
		preview.queue_free()
	preview = null
	var scene := EditorInterface.get_edited_scene_root()
	if not on or not scene is Node3D:
		return
	var camera := EditorInterface.get_editor_viewport_3d(0).get_camera_3d()
	var center := camera.global_position
	for node in EditorInterface.get_selection().get_selected_nodes():
		if node is Node3D:
			center = node.global_position
	preview = Forest.new()
	preview.view_radius = 120.
	preview.editor_focus = center
	preview.library.atlas_size = 0
	preview.load_map(map_data)
	scene.add_child(preview, false, Node.INTERNAL_MODE_BACK)


func _select_species(i: int) -> void:
	preset.visible = i == 0
	variant.visible = i > 0
	if i > 0:
		variant.max_value = species[catalog.get_item_text(i)].variants
		variant.value = 1


func _test() -> void:
	for i in 1800:
		if EditorInterface.get_edited_scene_root() is Node3D:
			break
		await get_tree().process_frame
	if catalog:
		catalog.select(1)
		_select_species(1)
		variant.value = 2
	_plant()
	_refresh()
	if not is_instance_valid(target) or field.item_count == 0:
		push_error("Falha ao plantar")
		get_tree().quit(1)
		return
	var tree := target
	var history := get_undo_redo().get_history_undo_redo(
		get_undo_redo().get_object_history_id(tree)
	)
	var ok := not tree.result.is_empty() and (catalog == null or tree.source_ron != "")
	var previous := int(tree.describe().seed)
	_next_seed()
	ok = ok and tree.override_seed and tree.describe().seed != previous
	history.undo()
	ok = ok and not tree.override_seed and tree.describe().seed == previous
	amount.value = amount.min_value + (amount.max_value - amount.min_value) * .25
	_set_field()
	ok = ok and tree.fields.size() == 1
	_write("user://flora_dock_validation.tree.ron")
	ok = ok and FileAccess.file_exists("user://flora_dock_validation.tree.ron")
	DirAccess.remove_absolute("user://flora_dock_validation.tree.ron")
	history.undo()
	ok = ok and tree.fields.is_empty()
	history.undo()
	ok = ok and not tree.is_inside_tree()
	if toggle:
		_preview(true)
		preview.editor_focus = preview.roots[0]
		for i in 500:
			if not preview.batches.is_empty():
				break
			await get_tree().process_frame
		ok = (
			ok
			and not preview.batches.is_empty()
			and preview.owner == null
			and preview.bodies.is_empty()
		)
		print("Editor preview batches ", preview.batches.size())
		_preview(false)
		await get_tree().process_frame
	print("Flora dock validated ", ok)
	get_tree().quit(int(not ok))


func _exit_tree() -> void:
	remove_export_plugin(exporter)
	_preview(false)
	EditorInterface.get_selection().selection_changed.disconnect(_refresh)
	super._exit_tree()


func choose(i: int) -> void:
	super.choose(i)
	if gap:
		radius.get_parent().visible = i != 0
		gap.get_parent().visible = i == 1
		variation.get_parent().visible = i == 1
		branch_variation.visible = i == 1
		radius.value = [1., 7., 4., 3.][i]
		enabled.text = ["Plantar no 3D", "Pintar bosque", "Remover no 3D", "Selecionar no 3D"][i]


func planting_tree() -> TreeScript:
	var tree := TreeScript.new()
	tree.name = "Árvore"
	tree.preset = preset.get_item_text(preset.selected)
	if catalog and catalog.selected > 0:
		var key := catalog.get_item_text(catalog.selected)
		var q: Dictionary = species[key].duplicate()
		q.op = "params"
		q.variant = int(variant.value) - 1
		var params := tree.library.kernel.generate(q)
		if params.has("error"):
			info.text = params.error
			tree.free()
			return null
		tree.name = key + "_" + str(int(variant.value))
		tree.source_ron = params.ron
	return tree


func _plant() -> void:
	var scene := EditorInterface.get_edited_scene_root()
	if not scene is Node3D:
		return
	var tree := planting_tree()
	if not tree:
		return
	var selection := EditorInterface.get_selection()
	for node in selection.get_selected_nodes():
		if node is Node3D:
			tree.position = scene.to_local(node.global_position)
	var undo := get_undo_redo()
	undo.create_action("Plantar árvore", UndoRedo.MERGE_DISABLE, scene)
	undo.add_do_method(scene, "add_child", tree, true)
	undo.add_do_property(tree, "owner", scene)
	undo.add_do_reference(tree)
	undo.add_undo_method(scene, "remove_child", tree)
	undo.commit_action()
	selection.clear()
	selection.add_node(tree)


func _refresh() -> void:
	if is_instance_valid(target) and target.generated.is_connected(_update):
		target.generated.disconnect(_update)
	target = null
	for node in EditorInterface.get_selection().get_selected_nodes():
		if node is TreeScript:
			target = node
			break
	if target:
		target.generated.connect(_update)
	_update()


func _update() -> void:
	var index := field.get_selected_id()
	field.clear()
	if not is_instance_valid(target):
		info.text = "Selecione uma FloraTree3D ou plante na posição do nó 3D selecionado."
		return
	var r := target.describe()
	if r.has("error"):
		info.text = r.error
		return
	known = r.fields
	info.text = (
		"Semente %d    ·    %.2f m\nMaturidade %.2f    ·    %d parâmetros"
		% ([r.seed, r.height, r.mature, known.size()])
	)
	for i in schema.size():
		if (
			known.has(schema[i].path)
			and (search.text.is_empty() or String(schema[i].path).containsn(search.text))
		):
			field.add_item(schema[i].path, i)
	if not field.item_count:
		return
	field.select(maxi(0, field.get_item_index(index)) if index >= 0 else 0)
	_show(field.selected)


func _show(i: int) -> void:
	if i < 0:
		return
	var s: Dictionary = schema[field.get_item_id(i)]
	amount.min_value = s.min
	amount.max_value = s.max
	amount.step = 1. if s.kind in ["Count", "Integer", "U32"] else .001
	amount.suffix = s.unit
	amount.value = known[s.path]


func _next_seed() -> void:
	if not is_instance_valid(target):
		return
	var params := target.describe()
	if params.has("error"):
		info.text = params.error
		return
	var undo := get_undo_redo()
	undo.create_action("Flora · nova semente", UndoRedo.MERGE_DISABLE, target)
	undo.add_do_property(target, "seed_value", wrapi(int(params.seed) + 1, -2147483648, 2147483648))
	undo.add_do_property(target, "override_seed", true)
	undo.add_undo_property(target, "seed_value", target.seed_value)
	undo.add_undo_property(target, "override_seed", target.override_seed)
	undo.commit_action()


func _set_field() -> void:
	_edit_field(false)


func _reset() -> void:
	_edit_field(true)


func _edit_field(reset: bool) -> void:
	if not is_instance_valid(target) or field.selected < 0:
		return
	var path := field.get_item_text(field.selected)
	var values := target.fields.duplicate()
	if reset:
		values.erase(path)
	else:
		values[path] = amount.value
	var q := target.options()
	q.set = values
	var result := target.library.kernel.generate(q)
	if result.has("error"):
		info.text = result.error
		return
	var undo := get_undo_redo()
	undo.create_action("Flora · " + path, UndoRedo.MERGE_DISABLE, target)
	undo.add_do_property(target, "fields", values)
	undo.add_undo_property(target, "fields", target.fields)
	undo.commit_action()


func _save() -> void:
	if is_instance_valid(target):
		chooser.current_file = target.preset + ".tree.ron"
		chooser.popup_centered_ratio(.6)


func _write(path: String) -> void:
	if is_instance_valid(target):
		info.text = error_string(target.save_species(path))


func draw_path(canvas: Control) -> void:
	if mode_id in [1, 2]:
		super.draw_path(canvas)


func draw_tool(canvas: Control) -> void:
	if mode_id >= 2:
		return
	line(canvas, brush_center, brush_center + Vector3.UP * 3., Color.WHITE)
	ring(canvas, brush_center + Vector3.UP * 2., 1., Vector3.BACK, accent)
	if mode_id == 1:
		ring(canvas, brush_center, gap.value * .5, Vector3.BACK, Color.WHITE)


func commit_drag() -> void:
	var root := EditorInterface.get_edited_scene_root() as Node3D
	var path := stamps()
	var planted: Array[Node] = []
	var occupied: Array[Vector2] = []
	for child in root.get_children():
		if child is TreeScript and child.owner == root:
			occupied.append(Vector2(child.global_position.x, child.global_position.z))
			if child.scene_file_path.is_empty() and child.get_child_count() == 0:
				planted.append(child)
	if mode_id == 3:
		var nearest: Node3D
		var distance := radius.value
		for tree: Node3D in planted:
			var d := tree.global_position.distance_to(drag[0])
			if d <= distance:
				distance = d
				nearest = tree
		if nearest:
			var selection := EditorInterface.get_selection()
			selection.clear()
			selection.add_node(nearest)
			enabled.button_pressed = false
		else:
			info.text = "Aproxime o pincel da base de uma árvore editável."
		return
	var undo := get_undo_redo()
	if mode_id == 2:
		var erase: Array[Node] = []
		for tree: Node3D in planted:
			for point in path:
				if tree.global_position.distance_to(point) <= radius.value:
					erase.append(tree)
					break
		if erase.is_empty():
			info.text = "Nenhuma árvore editável aqui. A prévia do mapa é protegida."
			return
		undo.create_action("Flora · remover", UndoRedo.MERGE_DISABLE, root)
		for tree in erase:
			undo.add_do_method(root, "remove_child", tree)
			undo.add_undo_method(root, "add_child", tree)
			undo.add_undo_property(tree, "owner", root)
			undo.add_undo_method(root, "move_child", tree, tree.get_index())
			undo.add_undo_reference(tree)
		undo.commit_action()
		return
	var positions: Array[Vector3] = [drag[0]]
	if mode_id == 1:
		positions = grove_positions(path, radius.value, gap.value, occupied, surface)
	if positions.is_empty():
		info.text = "Sem espaço livre. Reduza a distância entre árvores."
		return
	var prototype := planting_tree()
	if not prototype:
		return
	undo.create_action("Flora · plantar", UndoRedo.MERGE_DISABLE, root)
	queue_trees(
		undo, root, prototype, positions, variation.value if mode_id == 1 else -1.,
		mode_id == 1 and branch_variation.button_pressed
	)
	undo.commit_action()
	info.text = "%d árvores · máximo 32 por traço" % positions.size()


# Index by world cell so changing the stroke length does not reshuffle existing candidates.
static func grove_positions(
	path: Array[Vector3],
	reach: float,
	step: float,
	occupied: Array[Vector2],
	cast: Callable,
	allowed := Callable(),
	seed_value := 0
) -> Array[Vector3]:
	var positions: Array[Vector3] = []
	var rng := RandomNumberGenerator.new()
	var extent := ceili(reach / step) + 1
	var visited := {}
	for center in path:
		var origin := Vector2(center.x, center.z)
		for x in range(-extent, extent + 1):
			for z in range(-extent, extent + 1):
				var cell := Vector2i((origin / step).round()) + Vector2i(x, z)
				if visited.has(cell):
					continue
				rng.seed = hash([cell, seed_value])
				var at := (
					Vector2(cell) * step + Vector2(rng.randf() - .5, rng.randf() - .5) * step * .55
				)
				if at.distance_to(origin) > reach:
					continue
				visited[cell] = true
				if occupied.any(func(p): return at.distance_to(p) < step):
					continue
				var hit: Vector3 = cast.call(Vector3(at.x, center.y + 16., at.y), Vector3.DOWN)
				if not hit.is_finite() or (allowed.is_valid() and not allowed.call(hit)):
					continue
				occupied.append(at)
				positions.append(hit)
				if positions.size() == 32:
					return positions
	return positions


static func queue_trees(
	undo: EditorUndoRedoManager,
	root: Node3D,
	prototype: TreeScript,
	positions: Array[Vector3],
	spread: float,
	vary_crowns := false
) -> void:
	var rng := RandomNumberGenerator.new()
	var base_seed := int(prototype.describe().get("seed", 0)) if vary_crowns else 0
	for i in positions.size():
		var tree := prototype if i == 0 else TreeScript.new()
		tree.name = prototype.name
		tree.preset = prototype.preset
		tree.source_ron = prototype.source_ron
		tree.position = root.to_local(positions[i])
		if vary_crowns:
			# Terrain edits and the order of strokes must not reshuffle the grove.
			var cell := Vector2i(roundi(positions[i].x * 100.), roundi(positions[i].z * 100.))
			tree.override_seed = true
			tree.seed_value = wrapi(hash([base_seed, cell]), -2147483648, 2147483648)
		tree.follow_landscape = true
		if spread >= 0.:
			rng.seed = hash(positions[i])
			tree.rotation.y = rng.randf() * TAU
			tree.scale = Vector3.ONE * (1. + rng.randf_range(-spread, spread))
		undo.add_do_method(root, "add_child", tree, true)
		undo.add_do_property(tree, "owner", root)
		undo.add_do_reference(tree)
		undo.add_undo_method(root, "remove_child", tree)
