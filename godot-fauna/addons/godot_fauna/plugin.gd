@tool
extends EditorPlugin

var panel: VBoxContainer
var files: EditorFileDialog
var tab: Button
var gizmos := preload("res://addons/godot_fauna/gizmo.gd").new()
var exporter := preload("res://addons/godot_fauna/export.gd").new()


func _enter_tree() -> void:
	add_node_3d_gizmo_plugin(gizmos)
	add_export_plugin(exporter)
	panel = preload("res://addons/godot_fauna/panel.gd").new()
	tab = add_control_to_bottom_panel(panel, "Fauna")
	files = EditorFileDialog.new()
	files.file_mode = EditorFileDialog.FILE_MODE_OPEN_FILE
	files.access = EditorFileDialog.ACCESS_RESOURCES
	files.add_filter("*.ron", "Noetic")
	files.file_selected.connect(panel.open_file)
	panel.add_child(files)
	panel.create_site.connect(create_site)
	panel.browse.connect(func() -> void: files.popup_centered_ratio(0.65))


func _exit_tree() -> void:
	remove_node_3d_gizmo_plugin(gizmos)
	remove_export_plugin(exporter)
	remove_control_from_bottom_panel(panel)
	panel.queue_free()


func create_site(kind: String) -> void:
	var scene := EditorInterface.get_edited_scene_root()
	if not scene is Node3D:
		panel.status.text = "Abra uma cena 3D para colocar uma marca."
		return
	var spot := preload("res://addons/godot_fauna/site.gd").new()
	spot.name = "Wild" + kind
	spot.kind = kind
	var pos := EditorInterface.get_editor_viewport_3d(0).get_camera_3d()
	var targets := EditorInterface.get_selection().get_selected_nodes()
	if targets and targets[0] is Node3D:
		spot.position = scene.to_local(targets[0].global_position)
	elif pos:
		spot.position = scene.to_local(pos.global_position-pos.global_basis.z*8)
	var undo := get_undo_redo()
	undo.create_action("Adicionar " + spot.name)
	undo.add_do_method(scene,"add_child",spot,true)
	undo.add_do_property(spot,"owner",scene)
	undo.add_do_reference(spot)
	undo.add_undo_method(scene,"remove_child",spot)
	undo.commit_action()
	EditorInterface.get_selection().clear()
	EditorInterface.get_selection().add_node(spot)
