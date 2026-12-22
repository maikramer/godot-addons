extends SceneTree
var failures := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failures += 1


func _init() -> void:
	var k := FloraKernel.new()
	var c := k.generate({"op": "catalog"})
	check(c.presets.size() == 22 and c.fields.size() >= 99, "catalog")
	for seed_value in [2147483647, -1987654321]:
		check(
			k.generate({"op": "params", "preset": "oak", "seed": seed_value}).seed == seed_value,
			"exact seed"
		)
	for shape in ["Nut", "Cone", "Round"]:
		var fruit := k.generate({"op": "fruit", "shape": shape})
		check(fruit.surfaces[0][0].size() > 10 and fruit.aspect > 0., shape)
	var index := FloraSpatialIndex.new()
	var roots := PackedVector3Array()
	for i in 100000:
		roots.append(Vector3(i % 500 - 250, 27., int(i / 500.) - 100))
	index.reset(roots)
	check(index.nearby(Vector3.ZERO, 1.).size() == 5, "100000 stems")
	for preset: String in c.presets:
		var params := k.generate({"preset": preset, "op": "params"})
		for f in ["ron", "yaml"]:
			var read := k.generate({"op": "params", "format": f, "source": params[f]})
			check(read.get("fields") == params.fields, preset + " " + f)
		var a := k.generate({"op": "pool", "preset": preset})
		check(
			not a.has("error") and a.surfaces[0] != null and a.surfaces[8] != null,
			preset + " levels"
		)
		var b := k.generate({"op": "tree", "preset": preset})
		check(a.surfaces[0][0] == b.surfaces[0][0], preset + " determinism")
		if a.gpu:
			var g := k.generate({"op": "gpu", "preset": preset, "age": a.mature * .5})
			check(
				(
					g.has("state")
					and g.state.size() % 4096 == 0
					and g.surfaces[0][Mesh.ARRAY_CUSTOM1].size() == g.surfaces[0][0].size() * 4
				),
				preset + " gpu"
			)
		for op in ["stump", "log", "fallen", "notch"]:
			var cut := k.generate(
				{
					"op": op,
					"preset": preset,
					"cut": a.height * .22,
					"toward": [1, 0],
					"top": a.height * .8
				}
			)
			check(not cut.has("error"), preset + " " + op)
	var source := "../../VaelGo/data/flora.json"
	if FileAccess.file_exists(source):
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(source))
		for key: String in data.species:
			var q: Dictionary = data.species[key]
			q.op = "pool"
			for i in int(q.variants):
				q.variant = i
				var type := k.generate(q)
				if type.has("error"):
					check(false, key + " " + type.error)
					break
				if i == 0:
					print(
						key,
						" ",
						type.seed,
						" ",
						type.height,
						" ",
						type.surfaces[0][Mesh.ARRAY_INDEX].size() / 3,
						" wood triangles, fruits ",
						type.fruit_points.size()
					)
	var f := FloraFireGrid.new()
	f.configure(Vector2.ZERO, 32, 32)
	f.refuel(PackedVector3Array([Vector3.ZERO, Vector3.RIGHT * 3]), 1.)
	f.ignite(Vector3.ZERO, 2.)
	for i in 40:
		f.step(Vector2.RIGHT, 1.)
	var burned := f.sample(Vector3.ZERO)
	var snap := f.snapshot()
	f.configure(Vector2.ZERO, 32, 32)
	check(burned.x > 0 and f.restore(snap) and f.sample(Vector3.ZERO) == burned, "fire")
	print("Catalog failures ", failures)
	quit(int(failures > 0))
