extends SceneTree
## Movement, distance levels, spacing, the threaded step and the habitat survey.
const World := preload("res://addons/godot_fauna/world.gd")
const DT := 1.0 / 60.0
var bad := 0


class Ground extends RefCounted:
	func height(x: float, _z: float) -> float:
		return 5.0 if x > 60.0 else x * 0.01

	func depth(_x: float, z: float) -> float:
		return 2.0 if z > 50.0 else 0.0

	func surface(x: float, z: float) -> Dictionary:
		return {"ground": height(x, z), "depth": depth(x, z)}


class Walker extends FaunaBody:
	var thoughts := 0
	var time := 0.0
	var slept := 0
	var way := Vector3.RIGHT
	var speeds := []

	func _think(delta: float) -> void:
		thoughts += 1
		time += delta
		steer = way
		pace = 2.0

	func _animate(speed: float) -> void:
		speeds.append(speed)

	func _sleep() -> void:
		slept += 1
		relaxed = true


func check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL ", label)
		bad += 1


func walker(crowd: FaunaCrowd, at: Vector3, calm := true) -> Walker:
	var out := Walker.new()
	out.motion = FaunaMotion.new()
	out.crowd = crowd
	out.relaxed = calm
	out.model = Node3D.new()
	out.add_child(out.model)
	out.set_physics_process(false)
	root.add_child(out)
	out.set_physics_process(false)
	out.global_position = at
	return out


func _init() -> void: run.call_deferred()


func run() -> void:
	var hero := Node3D.new()
	root.add_child(hero)
	var crowd := FaunaCrowd.new()
	var asked := [0]
	crowd.refresh = func() -> void: asked[0] += 1
	crowd.focus = hero
	crowd.terrain = Ground.new()
	await physics_frame

	# A relaxed body far away thinks at its own rate, yet moves on every tick.
	var far := walker(crowd, Vector3(45, 0.45, 0))
	var steps := 0
	for i in 60:
		var before := far.global_position
		far.advance(DT)
		steps += int(far.global_position != before)
	check(far.thoughts >= 7 and far.thoughts <= 10, "far thoughts: %d" % far.thoughts)
	check(absf(far.time - 1.0) < 0.15, "no time is lost between thoughts: %.2f" % far.time)
	check(steps >= 58, "moves on every tick: %d" % steps)
	check(absf(far.global_position.y - far.global_position.x * 0.01 - 0.02) < 0.001, "follows the height field")
	check(absf(far.model.rotation.y - PI / 2) < 0.05, "faces its way")
	check(asked[0] == 1, "one refresh per tick")
	check(far.speeds.size() == far.thoughts and far.speeds[-1] > 1.8, "animation hears the speed")
	far.global_position = Vector3(59.99, 0.6, 0)
	for i in 30:
		far.advance(DT)
	check(far.global_position.x < 60.01, "a wall stops it")
	far.global_position = Vector3(45, 0.45, 49.9)
	far.way = Vector3.BACK
	for i in 30:
		far.advance(DT)
	check(far.global_position.z < 50.01, "deep water stops it")

	# Tuning belongs to the resource, not to the code.
	far.motion.far_think_hz = 60.0
	far.thoughts = 0
	for i in 30:
		far.advance(DT)
	check(far.thoughts >= 29, "think rate follows the resource")
	far.motion.sleep_distance = 20.0
	far.relaxed = false
	far.thoughts = 0
	far.advance(DT)
	far.advance(DT)
	check(far.slept == 1 and far.thoughts == 0, "sleeps once out of reach")
	far.tireless = true
	far.advance(DT)
	check(far.thoughts == 1, "tireless bodies never sleep")

	# In action it thinks on every tick. Neighbours push each other apart.
	var near := walker(crowd, Vector3(3, 0.03, 0), false)
	var other := walker(crowd, Vector3(3.5, 0.03, 0), false)
	near.way = Vector3.ZERO
	await physics_frame
	near.advance(DT)
	near.advance(DT)
	check(near.thoughts == 2, "thinks on every tick in action")
	check(near.velocity.x < 0.0, "keeps its distance")
	check(crowd.near(Vector3(3, 0, 0), 2.0).size() == 2, "neighbours")
	other.active = false
	check(crowd.near(Vector3(3, 0, 0), 2.0).size() == 1, "the dead do not count")
	near.think_rate = 30.0
	near.thoughts = 0
	for i in 60:
		near.advance(DT)
	check(near.thoughts == 30, "its own think rate: %d" % near.thoughts)
	near.think_rate = 0.0
	near.thoughts = 2
	near.outdoor = true
	crowd.sheltered = true
	near.advance(DT)
	check(near.thoughts == 2, "outdoor bodies wait for the hero to come out")
	other.free()
	check(crowd.size() == 2, "leaves the crowd")

	# The same simulation, step by step here and on a worker thread.
	var worlds := [World.new(), World.new()]
	var ids := []
	for world in worlds:
		world.load_brain("res://kernel/assets/rabbit.noetic.ron")
		world.features([["Food", [6, 0], 2], ["Water", [0, 8], 2], ["Burrow", [-8, 0], 1]])
		ids.append(world.spawn("rabbit", Vector2.ZERO, {"seed": 11}))
	var at := Vector2.ZERO
	var same := true
	for i in 600:
		var frame := {"bodies": [[ids[0], World.plane(at), false, false]], "players": [[[20.0 - i * 0.03, 0.0], 3.0]]}
		var here: Array = worlds[0].step(0.05, frame)
		worlds[1].begin(0.05, frame)
		var there: Array = worlds[1].finish()
		same = same and here == there
		if here[0].target != null:
			at = at.move_toward(Vector2(here[0].target[0], here[0].target[1]), here[0].speed * 0.05)
	check(same, "threaded steps match")
	check(worlds[1].finish().is_empty(), "nothing left to collect")
	worlds[1].begin(0.05, {})
	worlds[1].damage(ids[1], 5.0)
	check(is_equal_approx(worlds[1].finish()[0].health, worlds[1].state(ids[1]).health), "damage during a step")
	worlds[1].begin(0.05, {})
	worlds.clear()  # Freed with a step under way.

	var habitat := FaunaHabitat.new()
	habitat.clearing = 0.0
	var sites := habitat.survey(crowd.terrain, Vector2(0, 40))
	habitat.begin(crowd.terrain, Vector2(0, 40))
	check(habitat.is_pending() and habitat.take() == sites and not habitat.is_pending(), "threaded survey matches")
	var kinds := {}
	for site: Array in sites:
		kinds[site[0]] = kinds.get(site[0], 0) + 1
		if site[0] == "Water":
			check(site[1][1] <= 50.0 and site[1][1] > 49.0, "water sits at the shore")
	check(kinds.get("Water", 0) > 5 and kinds.get("Food", 0) > 50, "sites: %s" % kinds)
	habitat.food_chance = 0.0
	check(habitat.survey(crowd.terrain, Vector2.ZERO).all(func(site): return site[0] != "Food"), "chances are settings")
	print("body failures: ", bad)
	for node in [far, near, hero]:
		node.free()
	quit(1 if bad else 0)
