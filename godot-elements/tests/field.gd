extends SceneTree
var failed := 0


func check(ok: bool, title: String) -> void:
	print(title, " ", ok)
	if not ok:
		failed += 1


func _init() -> void:
	var f := preload("res://addons/godot_elements/field.gd").new()
	if not f.open(64):
		quit(1)
		return
	var p := Vector2(.5, .5)
	f.generate("Flat")
	f.sources = [[.5, .5, 1.1, .12]]
	f.advance(.5, {})
	f.refresh()
	print(f.query(p))
	check(f.query(p).water_depth > 0., "source")
	check(f.query(p).ground_look.puddle == 1., "puddle")
	f.sources = []
	var volume := func() -> float:
		var total := 0.
		for z in f.water:
			total += z
		return total
	var start: float = volume.call()
	f.advance(.5, {})
	f.refresh()
	check(absf(start - volume.call()) < .0001 and start > .1, "closed mass")
	f.fill_to(-2.)
	f.add_roof(Vector3(0, 2, 0), Vector3(3, .2, 3))
	f.advance(.05, {"precipitation_mm_h": 12., "temperature_c": -6.}, 1800.)
	f.refresh()
	check(f.query(p).snow_depth == 0. and f.query(Vector2(7, 3)).snow_depth > .04, "snow shelter")
	check(f.snowy_voxel(Vector3(7, .02, 3), .02, Vector3.UP).sdf < 0., "snow slab")
	check(is_equal_approx(f.snowy_voxel(Vector3(7, -4, 3), .8, Vector3.DOWN).sdf, .8), "cave")
	var m := f.land(
		"material",
		{"color": [.4, .3, .2], "normal": [0., 1., 0.], "roughness": .9, "wet": 1., "pool": 1.}
	)
	check(is_equal_approx(m.roughness, .02), "water film")
	f.advance(.05, {"precipitation_mm_h": 6., "temperature_c": 22.}, 3600.)
	f.refresh()
	check(f.query(Vector2(7, 3)).wetness > .5 and f.query(p).wetness == 0., "rain shelter")
	f.set_paths(
		[
			{
				"points": [[-12, 0, 0], [12, 0, 0]],
				"kind": "Gravel",
				"half_width_m": 1.,
				"rut_depth_m": .07
			}
		]
	)
	check(f.query(p).on_path and not f.query(Vector2(0, 4)).on_path, "path")
	var saved := f.snapshot()
	for b in f.BRUSHES:
		f.sculpt(p, 4., b, 1., 3.)
		check(is_finite(f.query(p).height), b)
	check(f.restore(saved) and f.query(p).height == 0., "restore")
	f.generate("Dunes", 231, 0., .1)
	var max_diff := 0.
	for i in range(0, 4096, 31):
		var ref := f.land(
			"generator",
			{
				"x": i % 64 + .5,
				"z": i / 64 + .5,
				"seed": 231,
				"cell": 1.,
				"feature": 30.,
				"relief": 4.
			}
		)
		max_diff = maxf(max_diff, absf(f.heights[i * 2] - ref.height))
	print("Maximum generator error ", max_diff)
	check(max_diff < .002, "CPU/GPU generator")
	f.erosion = true
	f.thermal = true
	f.advance(.2, {"wind_speed_ms": 22.})
	f.refresh()
	check(f.query(p).sediment > 0., "sand")
	var im := Image.create_empty(32, 16, false, Image.FORMAT_RF)
	im.fill(Color(.5, 0, 0))
	f.import_heightmap(im, -1., 5.)
	check(is_equal_approx(f.query(p).height, 2.), "height map")
	print("calls ", f.gpu.calls.size())
	check(not f.gpu.failed, "gpu")
	print("DISPATCH ", ",".join(f.gpu.calls.keys()))
	f.close()
	quit(int(failed > 0))
