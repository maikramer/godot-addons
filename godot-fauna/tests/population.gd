extends SceneTree


func _init() -> void:
	run.call_deferred()


func run() -> void:
	var site := preload("res://addons/godot_fauna/site.gd").new()
	root.add_child(site)
	site.position = Vector3(2,3,4)
	site.kind = "Range"
	site.half_size = Vector2(-2,5)
	if site.record().at!=Vector2(2,4) or site.half_size!=Vector2(2,5):
		quit(1)
		return
	var population := preload("res://addons/godot_fauna/population.gd").new()
	var dir := "user://fauna_test_%d" % OS.get_process_id()
	DirAccess.make_dir_absolute(dir)
	population.filename = dir+"/wildlife.json"
	var file := FileAccess.open(population.filename,FileAccess.WRITE)
	file.store_string(JSON.stringify({"budget":40,"species":[{"id":"rabbit","brain":"rabbit.noetic.ron","home":{"group":[1,3],"radius":22},"diet":{},"model":"rabbit"}]}))
	file.close()
	file = FileAccess.open(dir+"/rabbit.noetic.ron",FileAccess.WRITE)
	file.store_string(FileAccess.get_file_as_string("res://kernel/assets/rabbit.noetic.ron"))
	file.close()
	root.add_child(population)
	if not population.raw or population.budget.value!=40:
		printerr(population.status.text)
		quit(1)
		return
	population.budget.value = 45
	population.save_budget()
	if JSON.parse_string(FileAccess.get_file_as_string(population.filename)).budget!=45:
		quit(1)
		return
	var sim := preload("res://addons/godot_fauna/world.gd").new()
	var remote := preload("res://addons/godot_fauna/remote.gd").new()
	root.add_child(remote)
	remote.snapshot = func(): return [{"id":2,"kind":"deer","role":"Young","health":4,"fear":2,"hunger":50,"doing":"idle"}]
	if remote.start(sim,0)!=OK:
		quit(1)
		return
	population.url = "http://127.0.0.1:%d/" % remote.server.get_local_port()
	population.live.button_pressed = true
	await population.http.request_completed
	var row := population.listing.get_root().get_first_child()
	var ok := row and row.get_text(1)=="deer" and row.get_text(6)=="Young"
	population.live.button_pressed = false
	for path in [population.filename,dir+"/rabbit.noetic.ron",dir]:
		DirAccess.remove_absolute(path)
	print("population ",ok)
	quit(0 if ok else 1)
