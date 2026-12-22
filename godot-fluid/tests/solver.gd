extends SceneTree

var errors := 0


func check(ok: bool, what: String) -> void:
	if not ok:
		push_error(what)
		errors += 1


func _init() -> void:
	var solver := FluidGrid3D.new()
	check(solver.configure(24, .4, 12000, 10, false), "setup")
	var boundary := PackedFloat32Array()
	for z in 25:
		for y in 25:
			for x in 25:
				boundary.append(y * .4 - 1.)
	check(solver.set_boundary(boundary), "SDF")
	check(solver.emitter(0, Vector3(4, 7, 4), Vector3(.6, .3, .6), Vector3(2, 0, 0), 2.), "source")
	for i in 15:
		solver.step(1. / 30)
	solver.emitter(0, Vector3(4, 7, 4), Vector3.ZERO, Vector3.ZERO, 0)
	var count: int = solver.stats().count
	check(count >= 124 and count <= 126, "inlet volume")
	for i in 60:
		solver.step(1. / 30)
	var avg := Vector3.ZERO
	for p in solver.positions():
		check(p.is_finite() and p.y >= .999, "bed collision")
		avg += p / count
	print("3D ", solver.stats(), " centroid ", avg)
	check(avg.y < 2.5 and avg.x > 4.5, "fall + transport")
	check(solver.stats().count == count, "closed volume")
	check(not solver.surface().is_empty(), "surface")
	check(solver.configure(16, .5, 5000, 8, true), "open domain")
	solver.emitter(0, Vector3(4, 5, 4), Vector3(.8, .3, .8), Vector3(0, -2, 0), 3.)
	for i in 50:
		solver.step(1. / 30)
	var info := solver.stats()
	check(
		info.escaped > 0 and absf(info.volume + info.escaped - info.injected) < .001,
		"open mass balance"
	)
	var grid := ShallowGrid.new()
	var bed := PackedFloat32Array()
	var depth := PackedFloat32Array()
	for z in 32:
		for x in 32:
			bed.append(2. if x == 16 else x * .01)
			depth.append(1. - bed[-1] if x < 16 else 0.)
	check(grid.configure(32, .5, bed, depth), "SWE setup")
	var initial := grid.volume()
	for i in 40:
		grid.step(1. / 30)
	check(absf(grid.sample(5, 2).y) < .0001 and grid.sample(18, 12).x == 0, "rest lake and wall")
	for z in range(12, 20):
		bed[z * 32 + 16] = .1
	grid.set_bed(bed)
	for i in 90:
		grid.step(1. / 30)
	print("SWE ", initial, " → ", grid.volume(), " downstream ", grid.sample(21, 16))
	check(
		absf(grid.volume() - initial) < .003 and grid.sample(21, 16).x > .01,
		"breach and mass conservation"
	)
	check(not grid.surface().is_empty(), "SWE mesh")
	print("Solver failures: ", errors)
	quit(int(errors > 0))
