extends Node
## Batch controller work after animation and before Godot integrates the world.
const JoltRig = preload("jolt.gd")
var kernel := PuppetKernel.new()
var actors := {}
var rigs := {}
var _gravity: Vector3


func _init() -> void:
	process_physics_priority = 1000
	_gravity = (
		ProjectSettings.get_setting("physics/3d/default_gravity_vector")
		* float(ProjectSettings.get_setting("physics/3d/default_gravity"))
	)


func detach(id: String) -> void:
	if actors.erase(id):
		kernel.dispatch({"op": "remove", "id": id})
		if rigs.has(id):
			rigs[id].clear()
			rigs.erase(id)
		if actors.is_empty():
			kernel = PuppetKernel.new()


func _exit_tree() -> void:
	for id in actors.keys():
		detach(id)


func _physics_process(delta: float) -> void:
	if actors.is_empty() or delta <= 0:
		return
	var poses := []
	var data := PackedFloat32Array()
	var batch := []
	for id in actors.keys():
		var p = actors.get(id)
		if not is_instance_valid(p) or not p.is_inside_tree():
			detach(id)
			continue
		if not p.active or not p.can_process():
			p.release()
			continue
		if not p.mounted and not p.mount(kernel):
			detach(id)
			continue
		var request: Dictionary = p.sample(poses)
		if rigs.has(id):
			rigs[id].sample(p, request, data)
		batch.append(request)
	if batch.is_empty():
		return
	var packet := {
		"op": "step",
		"delta": delta,
		"actors": batch,
		"gravity": [_gravity.x, _gravity.y, _gravity.z]
	}
	var result := kernel.dispatch(packet, poses, data)
	if result.has("error") or not result.has("actors"):
		push_error(result.get("error", "PuppetKernel unavailable"))
		for id in actors.keys():
			actors[id].release()
		return
	for id in result.actors:
		if not actors.has(id):
			continue
		var frame: Dictionary = result.actors[id]
		if frame.has("rig"):
			rigs[id] = JoltRig.new()
			rigs[id].build(actors[id], frame)
			frame.erase("rig")
		if not frame.has("error"):
			rigs[id].apply(frame)
			for key in ["actuation", "plants", "fallen"]:
				frame.erase(key)
		actors[id].receive(frame, delta)
