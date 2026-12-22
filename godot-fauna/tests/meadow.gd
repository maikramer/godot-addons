extends SceneTree
## Noetic's tests/rabbit_in_game.rs (TST-04) through the Godot extension.
const World := preload("res://addons/godot_fauna/world.gd")
const DT := 1.0 / 64.0

func _init() -> void:
	var world := World.new()
	world.load_brain("res://kernel/assets/rabbit.noetic.ron")
	world.features([["Food",[10,0],6],["Water",[-12,6],4],["Burrow",[0,-8],0.5]])
	var at := Vector2.ZERO
	var id := world.spawn("rabbit", at, {"seed":7, "name":"Clover"})
	var seen := {}
	for i in 720 * 64:
		var t := i * DT
		var hero := [500,500] if t < 300.0 else [25.0 * sin((t-300.0)*1.5/25.0),15]
		var rows := world.step(DT, {"seconds_per_hour":10.0, "players":[[hero,1.5]], "bodies":[[id,World.plane(at),false,false]]})
		if rows.is_empty():
			quit(1)
			return
		var row: Dictionary = rows[0]
		seen[row.anim if row.activity=="react" else row.activity] = true
		if row.target != null:
			at = at.move_toward(Vector2(row.target[0],row.target[1]),row.speed*DT)
	print("Clover: ",seen.keys())
	quit(0 if seen.has_all(["graze","drink","rest","flee"]) else 1)
