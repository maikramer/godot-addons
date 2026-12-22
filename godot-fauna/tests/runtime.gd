extends SceneTree
const World := preload("res://addons/godot_fauna/world.gd")
var bad := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL ", label)
		bad += 1

func _init() -> void:
	var world := World.new()
	for species in ["rabbit","bird","deer","boar","human"]:
		var info := world.load_brain("res://kernel/assets/%s.noetic.ron" % species)
		print(species, " => ", info.get("species"))
		check(info.has("species"), species)
	if bad:
		quit(1)
		return
	var rabbit := world.spawn("rabbit", Vector3(2,40,0), {"seed":123})
	var child := world.spawn("rabbit", Vector2(2,1), {"parents":[rabbit]})
	var human := world.spawn("human", Vector2(10,1))
	world.request({"op":"player_act","id":human,"act":"Helped"})
	check(world.state(human).detail.player.trust > 0, "reputation")
	check(world.state(child).detail.age_h == 0, "birth")
	world.features([["Burrow",[-8,0],1.0],["Food",[4,0],1.0],["Water",[6,0],1.0],["Home",[10,0],2.0]])
	var fled := false
	for i in 120:
		var rows := world.step(1.0/60, {"bodies":[[rabbit,[2,0],i==65,false]],"players":[[[2.5,0],6]],"wind":[-1,0]})
		if rows.is_empty():
			quit(1)
			return
		fled = fled or rows[0].activity == "react"
	check(fled and world.state(rabbit).fear > 0, "fear")
	var saved := world.save_learning(child)
	var age: float = world.state(child).detail.age_h
	world.remove(child)
	var restored := world.spawn("rabbit", Vector2.ZERO, {"saved":saved})
	check(age > 0 and is_equal_approx(world.state(restored).detail.age_h,age), "saved learning")
	world.damage(rabbit, 500.0)
	check(world.state(rabbit).doing == "Dead", "death")
	check(world.kernel.dispatch({"op":"load","text":"bad"}).has("error"), "RON failure")
	check(world.request({"op":"extensions"}).conditions.size()==8, "conditions")
	print("runtime failures: ",bad)
	quit(bad)
