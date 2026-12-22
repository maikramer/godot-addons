@tool
extends EditorPlugin
const TreeScript = preload("res://addons/godot_flora/tree.gd")
var dock: EditorDock
var target: TreeScript
var info: Label
var field: OptionButton
var amount: SpinBox
var chooser: EditorFileDialog
var schema: Array
var known := {}
var panel: VBoxContainer
var species: Dictionary = {}
const Forest = preload("res://addons/godot_flora/forest.gd")
var preview: Forest
var map_data: Dictionary
var toggle: CheckButton
var catalog: OptionButton
var variant: SpinBox
const MAP = "res://data/flora.json"


class FloraExport extends EditorExportPlugin:
	func _get_name() -> String:
		return "GodotFlora"

	func _export_begin(_features: PackedStringArray, _debug: bool, _path: String, _flags: int) -> void:
		for folder in ["res://addons/godot_flora/templates", "res://data/flora_templates"]:
			if DirAccess.dir_exists_absolute(folder):
				for file in DirAccess.get_files_at(folder):
					if file.ends_with(".flora"):
						var path: String = folder.path_join(file)
						add_file(path, FileAccess.get_file_as_bytes(path), false)


var exporter := FloraExport.new()


func _enter_tree() -> void:
	add_export_plugin(exporter)
	dock = EditorDock.new()
	dock.title = "Flora"
	dock.layout_key = "GodotFlora"
	dock.default_slot = EditorDock.DOCK_SLOT_RIGHT_BL
	panel = VBoxContainer.new()
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	dock.add_child(scroll)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(panel)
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
			catalog.add_item("Preset do inspetor")
			for key in species:
				if species[key].get("format") == "ron":
					catalog.add_item(key)
			variant = SpinBox.new()
			variant.prefix = "Variante"
			variant.min_value = 1
			variant.visible = false
			panel.add_child(variant)
			catalog.item_selected.connect(_select_species)
	button("Plantar árvore", _plant)
	field = OptionButton.new()
	field.fit_to_longest_item = false
	field.item_selected.connect(_show)
	panel.add_child(field)
	amount = SpinBox.new()
	panel.add_child(amount)
	button("Aplicar parâmetro", _set_field)
	button("Restaurar parâmetro", _reset)
	button("Exportar espécie…", _save)
	chooser = EditorFileDialog.new()
	chooser.file_mode = EditorFileDialog.FILE_MODE_SAVE_FILE
	chooser.filters = PackedStringArray(["*.tree.ron ; RON", "*.tree.yaml ; YAML"])
	chooser.file_selected.connect(_write)
	panel.add_child(chooser)
	add_dock(dock)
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
	remove_dock(dock)
	dock.queue_free()


func button(title: String, action: Callable) -> void:
	var b := Button.new()
	b.text = title
	b.pressed.connect(action)
	panel.add_child(b)


func _plant() -> void:
	var scene := EditorInterface.get_edited_scene_root()
	if not scene is Node3D:
		return
	var tree := TreeScript.new()
	tree.name = "Árvore"
	if catalog and catalog.selected > 0:
		var key := catalog.get_item_text(catalog.selected)
		var q: Dictionary = species[key].duplicate()
		q.op = "params"
		q.variant = int(variant.value) - 1
		var params := tree.library.kernel.generate(q)
		if params.has("error"):
			info.text = params.error
			tree.free()
			return
		tree.name = key + "_" + str(int(variant.value))
		tree.source_ron = params.ron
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
		if known.has(schema[i].path):
			field.add_item(schema[i].path, i)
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
