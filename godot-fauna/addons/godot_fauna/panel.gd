@tool
extends VBoxContainer
## Validate and test the in-memory buffer. Saving keeps author comments intact.
signal browse
signal create_site(kind: String)
var source := CodeEdit.new()
var status := Label.new()
var tree := Tree.new()
var distance := SpinBox.new()
var path := ""
var original := ""
var native := FaunaKernel.new()
var lab := Window.new()
var tabs := TabContainer.new()
var graph := preload("res://addons/godot_fauna/reactions.gd").new()
var habitat := preload("res://addons/godot_fauna/habitat.gd").new()
var hint := Label.new()
var confirm := ConfirmationDialog.new()


func button(row: HBoxContainer, caption: String, action: Callable) -> void:
	var item := Button.new()
	item.text = caption
	item.pressed.connect(action)
	row.add_child(item)


func _ready() -> void:
	custom_minimum_size.y = 320
	var row := HBoxContainer.new()
	add_child(row)
	button(row, "Abrir…", choose)
	button(row, "Validar", validate_buffer)
	button(row, "Gravar", save_file)
	button(row, "Grafo e mapa 2D", explore)
	distance.min_value = 0.5
	distance.max_value = 150
	distance.value = 3.0
	distance.step = 0.5
	distance.suffix = "m"
	row.add_child(distance)
	button(row, "Testar aproximação", experiment)
	var tools := HBoxContainer.new()
	add_child(tools)
	var types := OptionButton.new()
	for kind in ["Food","Water","Burrow","Bush","Tree","Cover","Mud","Home","Range"]:
		types.add_item(kind)
	tools.add_child(types)
	button(tools, "Criar marca 3D",func(): create_site.emit(types.get_item_text(types.selected)))
	var population := preload("res://addons/godot_fauna/population.gd").new()
	population.visible = false
	add_child(population)
	button(tools, "População",func():
		population.load_table()
		population.popup_centered_clamped(Vector2i(930,540),0.9))
	button(tools, "Editor Noetic", launch_editor)
	var split := HSplitContainer.new()
	add_child(split)
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	source.gutters_draw_line_numbers = true
	source.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(source)
	tree.custom_minimum_size.x = 380
	tree.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.add_child(tree)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(status)
	status.text = "Abra um ficheiro .noetic.ron para editar a espécie."
	add_child(confirm)
	confirm.dialog_text = "Descartar as alterações por gravar?"
	confirm.confirmed.connect(browse.emit)
	setup_lab()


func choose() -> void:
	if source.text != original:
		confirm.popup_centered()
	else:
		browse.emit()


func open_file(file: String) -> void:
	if not file.ends_with(".noetic.ron"):
		status.text = "Escolha um cérebro .noetic.ron."
		return
	path = file
	original = FileAccess.get_file_as_string(path)
	source.text = original
	source.clear_undo_history()
	validate_buffer()


func branch(parent: TreeItem, title: String) -> TreeItem:
	var item := tree.create_item(parent)
	item.set_text(0, title)
	return item


func edges(parent: TreeItem, links: Array) -> void:
	for pair: Array in links:
		branch(parent, "→ %s   %d%%" % [pair[0], pair[1]])


func validate_buffer() -> Dictionary:
	var info := native.dispatch({"op":"load","text":source.text,"validate_only":true})
	tree.clear()
	if info.has("error"):
		status.text = info.error
		return {}
	var root := branch(null, "%s   ·   %d PV   ·   %s" % [info.species, info.max_health, info.shelter])
	var threat: Dictionary = info.brain.threat
	var reactions := branch(root, "Reações")
	edges(branch(reactions, "Primeira reação"), threat.first)
	for id: String in threat.reactions:
		var reaction: Dictionary = threat.reactions[id]
		edges(branch(reactions, id + "   ·   " + str(reaction["do"])), reaction.get("next", []))
	var choices := branch(root, "Atividades")
	for id: String in info.activities:
		var act: Dictionary = info.activities[id]
		var group := branch(choices, "%s   ·   %s × %.2f" % [id, act.need, act.weight])
		for step: Dictionary in act.steps:
			branch(group, "%s   %.1f–%.1f s" % [str(step["do"]), step.secs[0], step.secs[1]])
		group.collapsed = true
	status.text = path + "   ·   " + ("Válido" if not info.warnings else str(info.warnings))
	return info


func save_file() -> void:
	if path.is_empty() or validate_buffer().is_empty():
		return
	if FileAccess.get_file_as_string(path) != original:
		status.text = "O ficheiro mudou no disco. Reabra-o antes de gravar."
		return
	var out := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if not out or not out.store_string(source.text):
		status.text = "Falha ao escrever " + path
		return
	out.close()
	if DirAccess.rename_absolute(path + ".tmp", path) != OK:
		status.text = "Falha ao substituir " + path
		return
	original = source.text
	source.tag_saved_version()
	status.text = "Gravado em " + path


func experiment() -> void:
	var info := validate_buffer()
	if info.is_empty():
		return
	var sim := FaunaKernel.new()
	sim.dispatch({"op":"load","text":source.text})
	sim.dispatch({"op":"features","sites":[[info.shelter,[-7,0],1],["Food",[5,4],2],["Water",[2,7],1]]})
	var ids := []
	for i in 3:
		ids.append(int(sim.dispatch({"op":"spawn","species":info.species,"pos":[0,0],"options":{"seed":i+1}}).id))
	var report := sim.dispatch({"op":"sandbox","scenario":{"ids":ids,"seconds":10,"distance":distance.value,"speed":5}})
	tree.clear()
	var root := branch(null, "Jogador a correr a %.1f m" % distance.value)
	for result: Dictionary in report.results:
		var animal := branch(root, "Indivíduo %d   ·   %s" % [result.id, "reagiu" if result.reacted else "sem reação"])
		for segment: Dictionary in result.segments:
			branch(animal, "%s   %.2f s" % [segment.doing, segment.seconds])
	status.text = "Ensaio isolado de 10 segundos com três personalidades."


func setup_lab() -> void:
	lab.visible = false
	lab.transient = true
	lab.exclusive = true
	lab.title = "Fauna"
	add_child(lab)
	lab.close_requested.connect(lab.hide)
	lab.add_child(tabs)
	tabs.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var paper := VBoxContainer.new()
	paper.name = "Reações"
	tabs.add_child(paper)
	paper.add_child(hint)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	graph.size_flags_vertical = Control.SIZE_EXPAND_FILL
	paper.add_child(graph)
	graph.notice.connect(func(message: String): hint.text = message)
	graph.changed.connect(apply_links)
	var map := VBoxContainer.new()
	map.name = "Mapa 2D"
	tabs.add_child(map)
	var bar := HBoxContainer.new()
	map.add_child(bar)
	var brush := OptionButton.new()
	for title in ["Jogador", "Alimento", "Água", "Abrigo"]:
		brush.add_item(title)
	brush.item_selected.connect(func(index: int): habitat.selected = index)
	bar.add_child(brush)
	var pause := CheckButton.new()
	pause.text = "Pausa"
	pause.toggled.connect(func(value: bool): habitat.paused = value)
	bar.add_child(pause)
	var weather := CheckButton.new()
	weather.text = "Tempestade"
	weather.toggled.connect(func(value: bool): habitat.storm = value)
	bar.add_child(weather)
	button(bar, "Recomeçar", func(): habitat.reset(source.text))
	var message := Label.new()
	message.text = "Clique para posicionar. Botão direito retira o jogador. Cada quadrado mede 5 m."
	map.add_child(message)
	habitat.size_flags_vertical = Control.SIZE_EXPAND_FILL
	habitat.clip_contents = true
	map.add_child(habitat)


func explore() -> void:
	var info := validate_buffer()
	if info.is_empty():
		return
	lab.title = "Fauna   ·   " + info.species
	hint.text = "Arraste a partir da saída para ligar e da entrada para desligar. Os pesos são redistribuídos. Grave no painel Fauna."
	graph.load_graph(source.text, info.brain.threat)
	habitat.reset(source.text)
	lab.popup_centered_clamped(Vector2i(940,620),0.9)


func apply_links(buffer: String) -> void:
	source.select_all()
	source.insert_text_at_caret(buffer)
	var info := validate_buffer()
	if not info.is_empty():
		habitat.reset(source.text)
		hint.text = "Grafo atualizado. Feche a janela para rever ou gravar o texto. Ctrl+Z no texto desfaz a edição."


func launch_editor() -> void:
	var root := ProjectSettings.globalize_path("res://")
	# From a game beside godot-addons, or from this package itself.
	var launcher := root.path_join("../godot-addons/godot-fauna/tools/editor.sh").simplify_path()
	if not FileAccess.file_exists(launcher):
		launcher = root.path_join("tools/editor.sh")
	if not FileAccess.file_exists(launcher):
		status.text = "Mantenha godot-addons junto deste projeto para abrir o editor Noetic."
		return
	var pid := OS.create_process(launcher,[root])
	status.text = "A iniciar o editor Noetic…" if pid > 0 else "Não foi possível iniciar o editor Noetic."
