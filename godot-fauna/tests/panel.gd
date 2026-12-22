extends SceneTree
func _init() -> void:
	run.call_deferred()

func run() -> void:
	var panel := preload("res://addons/godot_fauna/panel.gd").new()
	root.add_child(panel)
	panel.open_file("res://kernel/assets/rabbit.noetic.ron")
	if not panel.tree.get_root() or panel.tree.get_root().get_child_count()!=2:
		quit(1)
		return
	panel.experiment()
	if panel.tree.get_root().get_child_count()!=3:
		quit(1)
		return
	panel.explore()
	var graph := panel.graph
	var before := panel.source.text
	var hide := "n%d" % graph.names.find("hide")
	graph.link("n0",hide,true)
	if panel.source.text == before or not panel.source.text.begins_with("//") or graph.branch.first.size() != 3:
		printerr("graph edit failed ",panel.hint.text)
		quit(1)
		return
	graph.link("n0",hide,false)
	if graph.branch.first.size() != 2:
		quit(1)
		return
	var freeze := "n%d" % graph.names.find("freeze")
	graph.link(freeze, hide, true)
	if graph.branch.reactions.freeze.next.size() != 3:
		quit(1)
		return
	panel.source.undo()
	if panel.validate_buffer().brain.threat.reactions.freeze.next.size() != 2:
		quit(1)
		return
	var meadow := panel.habitat
	panel.tabs.current_tab = 1
	meadow.selected = 2
	meadow.place(Vector2(6,-2))
	meadow.selected = 0
	meadow.place(Vector2(0,1))
	for i in 60:
		meadow.advance()
	if meadow.individuals.size() != 3 or meadow.sites[1][1] != [6.0,-2.0] or meadow.individuals[1].fear <= 0:
		printerr("map test failed ",meadow.individuals)
		quit(1)
		return
	await process_frame
	await process_frame
	panel.lab.hide()
	for file in OS.get_cmdline_user_args():
		panel.open_file(file)
		if not panel.tree.get_root():
			printerr(panel.status.text)
			quit(1)
			return
		panel.explore()
		meadow.advance()
		panel.lab.hide()
		print("OK ",file.get_file())
	panel.source.text = "invalid"
	if not panel.validate_buffer().is_empty():
		quit(1)
		return
	print("panel OK")
	quit()
