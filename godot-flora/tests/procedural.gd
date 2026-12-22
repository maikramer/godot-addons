extends SceneTree
## Exercise the native generator with trees outside the authored library.
var failed := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failed += 1


func _init() -> void:
	var kernel := FloraKernel.new()
	var query := {
		"op": "params", "preset": "oak", "seed": -178945123,
		"set": {"trunk.height": 8.25, "branches.density": 4.5, "foliage.leaf_size": 0.42}
	}
	var params := kernel.generate(query)
	for format in ["yaml", "ron"]:
		var loaded := kernel.generate({"op": "params", "format": format, "source": params[format]})
		check(loaded.get("fields") == params.fields, format + " editable fields")
		check(loaded.get("seed") == params.seed, format + " seed")
	query.op = "pool"
	var first := kernel.generate(query)
	var second := kernel.generate(query)
	check(first.skeleton == second.skeleton, "deterministic scaffold")
	query.variant = 2
	var varied := kernel.generate(query)
	check(first.skeleton != varied.skeleton, "seed changes branches")
	query.set["branches.density"] = 0
	check(kernel.generate(query).skeleton.size() < first.skeleton.size(), "primary branch density")
	query.set["branches.density"] = 4.5
	query.op = "gpu"
	query.age = 3.
	var gpu := kernel.generate(query)
	query.op = "state"
	query.age = 6.
	var state := kernel.generate(query)
	check(gpu.state.size() == state.state.size() and gpu.state != state.state, "growth")
	query.op = "log"
	query.cut = 0.5
	query.top = 1.8
	var log_data := kernel.generate(query)
	check(log_data.surfaces[3] != null, "log end faces")
	var bounded := true
	for v in log_data.surfaces[0][Mesh.ARRAY_VERTEX]:
		bounded = bounded and v.y >= 0.499 and v.y <= 1.801
	check(bounded, "clipped trunk")
	query.top = 0.
	check(kernel.generate(query).has("error"), "inverted cut rejected")
	var scatter := {"op": "scatter", "size": [30, 30], "spacing": 4., "seed": 42, "grove": 12., "weights": [2, 1]}
	var grove := kernel.generate(scatter)
	check(grove.points == kernel.generate(scatter).points, "deterministic groves")
	check(grove.count > 20, "poisson points")
	for i in grove.count:
		var a := Vector2(grove.points[6 * i], grove.points[6 * i + 1])
		for j in i:
			var b := Vector2(grove.points[6 * j], grove.points[6 * j + 1])
			check(a.distance_to(b) >= 3.9999, "minimum spacing")
	print("Procedural failures ", failed)
	quit(int(failed > 0))
