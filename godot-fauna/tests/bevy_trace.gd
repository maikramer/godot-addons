extends SceneTree
## Replay the same measured transform and stimulus in the installed GDExtension.
const World := preload("res://addons/godot_fauna/world.gd")


func _init() -> void:
	var groups := "groups" in OS.get_cmdline_user_args()
	var members := 3 if groups else 1
	var file := FileAccess.open("res://.build/bevy-%s.jsonl" % ("groups" if groups else "trace"),FileAccess.READ)
	if not file:
		printerr("Generate the Bevy trace with tools/parity.sh")
		quit(1)
		return
	var sim: RefCounted
	var ids := []
	var bad := {}
	var count := 0
	while file.get_position()<file.get_length():
		var samples: Variant = JSON.parse_string(file.get_line())
		if not samples is Array or samples.size()!=members:
			printerr("Invalid reference frame ",count)
			quit(1)
			return
		# Bevy assigns its own ids when it first sees the entities.
		# Preserve that decision order and the seed of each original spawn.
		var sample: Dictionary = samples[0]
		if sample.tick==0:
			sim = World.new()
			var directory := "res://kernel/assets/"
			if "/" in sample.species:
				directory = ProjectSettings.globalize_path("res://").path_join("../../VaelGo/data/content/")
			var brain: Dictionary = sim.load_brain(directory+"%s.noetic.ron" % sample.species)
			sim.features([["Food",[10,0],6],["Water",[-12,6],4],["Burrow",[0,-8],0.5]])
			if not brain.has("species"):
				quit(1)
				return
			ids.resize(members)
			for order in members:
				for slot in members:
					if samples[slot].id==order:
						ids[slot] = sim.spawn(brain.species,Vector2(slot*1.5,0),{"seed":7+slot})
		var speed: float = {"Still":0.0,"Walk":1.5,"Run":5.0}[sample.motion]
		var frame := {"players":[[sample.player,speed]],"bodies":[]}
		for slot in members:
			var src: Dictionary = samples[slot]
			frame.bodies.append([ids[slot],[src.x,src.z],false,false])
		var agents: Array = sim.step(1.0/64.0,frame)
		if agents.size()!=members:
			quit(1)
			return
		for slot in members:
			sample = samples[slot]
			var actual: Dictionary = agents[int(sample.id)]
			var mismatch := ""
			for key in ["activity","health","hunger","fear","speed","target","thirst","fatigue","gait","gaze","goal","threat"]:
				var a: Variant = actual[key]
				var b: Variant = sample[key]
				if a is Array and b is Array:
					if Vector2(a[0],a[1]).distance_to(Vector2(b[0],b[1]))<0.00001:
						continue
				elif a is float and b is float and absf(a-b)<0.00001:
					continue
				elif a==b:
					continue
				mismatch = key
				break
			if mismatch:
				if not bad.has(sample.species):
					printerr("%s tick %d id %d · %s Godot %s vs Bevy %s" % [sample.species,sample.tick,sample.id,mismatch,actual[mismatch],sample[mismatch]])
				bad[sample.species] = int(bad.get(sample.species,0))+1
			count += 1
	print("Bevy → Godot: ",count," ticks, mismatches ",bad)
	quit(0 if count==65536*members and bad.is_empty() else 1)
