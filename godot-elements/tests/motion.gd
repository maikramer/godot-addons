extends SceneTree


func _init() -> void:
	var f := preload("res://addons/godot_elements/field.gd").new()
	if not f.open(64):
		quit(1)
		return
	f.generate("Flat")
	f.fill_to(1.)
	var w := {"wind_speed_ms": 8., "precipitation_mm_h": 12.}
	f.advance(.05, w, 0., Vector2(.2, .4))
	f.refresh()
	var sim := preload("res://addons/godot_elements/motion.gd").new()
	sim.setup(f)
	sim.imprint(Vector3.ZERO)
	var peak := 0.
	for i in 8:
		sim.displace(Vector3(i * .12, 1., 0.), Vector3(.65, .35, .24))
		sim.step(.033, Vector3(0, 4, 0), w)
		sim.refresh()
		peak = maxf(peak, absf(sim.wave_at(Vector2(.1, 0.))))
	var air := sim.wind_at(Vector3(0, 10, 0))
	var mark := sim.trail_depth(Vector2.ZERO)
	print(
		"wind ",
		air,
		" mark ",
		mark,
		" waves ",
		peak,
		" particles ",
		f.gpu.read("particles").slice(0, 8)
	)
	sim.step(.05, Vector3(20, 4, 10), w)
	sim.refresh()
	var ok := (
		air.length() > 1.
		and mark > .001
		and peak > .0001
		and sim.trail_depth(Vector2.ZERO) == 0.
		and not f.gpu.failed
	)
	print("Motion ", ok)
	print("DISPATCH ", ",".join(f.gpu.calls.keys()))
	f.close()
	quit(int(not ok))
