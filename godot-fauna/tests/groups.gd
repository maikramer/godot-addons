extends SceneTree
const World := preload("res://addons/godot_fauna/world.gd")
var failures := 0


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", message)


func _init() -> void:
	var sim := World.new()
	var deer := sim.load_brain("res://kernel/assets/deer.noetic.ron")
	for i in 4:
		var options := {"group":7, "seat":i}
		if i == 2:
			options.parents = [1]
		sim.spawn("deer", Vector2(i, 0), options)
	var rows := sim.step(0.05)
	check(rows[1].role == "Sentinel" and rows[2].role == "Young", "roles")
	sim.damage(3, deer.max_health * 0.25, Vector2(4, 0))
	sim.step(0.05)
	check(sim.state(1).fear > 40, "juvenile distress")
	sim.remove(1)
	rows = sim.step(0.05)
	check(rows[1].alpha == 2, "succession")
	sim.request({"op":"reset"})
	sim.load_brain("res://kernel/assets/human.noetic.ron")
	for i in 3:
		sim.spawn("human", Vector2(i, 0), {"scheduled":true})
	var election := {"op":"leader", "members":[[1,0],[2,1.5],[3,0]]}
	check(sim.request(election).id == 2, "initial leader")
	sim.request({"op":"social", "id":1, "other":3, "act":"Fed"})
	check(sim.request(election).id == 3, "trust over role")
	for i in 6:
		for id in [1, 2]:
			sim.request({"op":"social", "id":id, "other":3-id, "act":"Fed"})
	sim.step(0.1)
	var factions: Array = sim.request({"op":"factions"}).list
	check(factions.size() == 1 and factions[0].members == [1,2], "mutual trust")
	var saved := sim.save_learning(1)
	sim.request({"op":"sandbox", "scenario":{"ids":[1,2],"distance":2.0,"seconds":2.0,"together":true}})
	check(saved == sim.save_learning(1), "sandbox isolation")
	sim.remove(2)
	sim.step(0.1)
	check(sim.request({"op":"factions"}).list.is_empty(), "disband")
	print("group failures: ", failures)
	quit(failures)
