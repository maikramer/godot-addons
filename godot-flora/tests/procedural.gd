extends SceneTree
## Exercise the native generator with trees outside the authored library.
var failed := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		push_error(label)
		failed += 1


func _init() -> void:
	var kernel := FloraKernel.new()
	check_canopies(kernel)
	check_leaf_atlas(kernel)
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
	query.op = "notch"
	var cap: Array = kernel.generate(query).surfaces[3]
	var vertices: PackedVector3Array = cap[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = cap[Mesh.ARRAY_INDEX]
	var seams := 0
	for i in range(0, indices.size(), 3):
		for j in 3:
			var a := vertices[indices[i + j]]
			var b := vertices[indices[i + (j + 1) % 3]]
			if is_equal_approx(a.y, query.cut) and is_equal_approx(b.y, query.cut) and a.distance_to(b) > .01:
				seams += 1
	check(seams == 2, "both notch faces reach the crease")
	query.op = "log"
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


func check_canopies(k: FloraKernel) -> void:
	var request := {"op": "pool", "seed": -178945123}
	for preset in k.generate({"op": "catalog"}).presets:
		request.preset = preset
		var tree := k.generate(request)
		var lo := FloraLibrary.vec(tree.min)
		var hi := FloraLibrary.vec(tree.max)
		var valid := true
		var last := 2147483647
		for level in 3:
			var vertices := 0
			for part in 3:
				var surface: Variant = tree.surfaces[level * 4 + part]
				if surface == null:
					continue
				var points: PackedVector3Array = surface[Mesh.ARRAY_VERTEX]
				var normals: PackedVector3Array = surface[Mesh.ARRAY_NORMAL]
				vertices += points.size()
				for i in points.size():
					var p := points[i]
					if not p.is_finite() or not normals[i].is_normalized() or p.min(lo) != lo or p.max(hi) != hi:
						valid = false
						break
				for i in surface[Mesh.ARRAY_INDEX]:
					if i < 0 or i >= points.size():
						valid = false
						break
			check(vertices > 0 and vertices < last, "%s LOD %d" % [preset, level])
			last = vertices
		check(valid, preset + " finite geometry, normals, indices and bounds")
		check(tree.leaves.is_empty() == (preset == "dead_tree"), preset + " foliage")
	request.preset = "pine"
	var pine := k.generate(request)
	request.set = {"branches.recursion": 0}
	check(pine.skeleton.size() > k.generate(request).skeleton.size(), "pine secondary branches")
	request.set = {"foliage.hue_variation": 0.0}
	var plain := k.generate(request)
	check(pine.skeleton == plain.skeleton and pine.leaves == plain.leaves, "colour preserves anchors")
	check(pine.surfaces[1][Mesh.ARRAY_COLOR] != plain.surfaces[1][Mesh.ARRAY_COLOR], "leaf pigment")
	request.preset = "apple"
	request.set = {}
	var apple := k.generate(request)
	check(not apple.fruit_points.is_empty(), "procedural fruit")
	request.op = "tree"
	var single := k.generate(request)
	check(single.fruit_points == apple.fruit_points, "same harvest when leaving the batch")
	var phases := {}
	var data: PackedFloat32Array = single.surfaces[1][Mesh.ARRAY_CUSTOM0]
	var colors: PackedColorArray = single.surfaces[1][Mesh.ARRAY_COLOR]
	var bytes := data.to_byte_array()
	for i in colors.size():
		if colors[i].a == .25:
			phases[bytes.decode_u32(i * 16 + 12)] = true
	for fruit in single.fruit_points:
		check(phases.has(fruit[0]), "fruit identifier in the shader")
	request.set = {"foliage.fruit.share": 0.}
	check(k.generate(request).fruit_points.is_empty(), "fruit share")
	request.preset = "palm"
	request.set = {"growth.leaf_threshold": .8}
	request.age = 0.
	check(k.generate(request).leaves.is_empty(), "no leaves at birth")
	request.op = "gpu"
	var gpu := k.generate(request)
	var state: PackedFloat32Array = gpu.state.to_float32_array()
	for i in int(state[0]):
		check(state[4 + i * 20 + 6] == 0., "GPU leaves start closed")
	check(gpu.surfaces[1][Mesh.ARRAY_VERTEX].size() > gpu.leaves.size() * 32, "segmented fronds")


func check_leaf_atlas(k: FloraKernel) -> void:
	var request := {"op": "pool", "seed": -178945123, "preset": "maple"}
	var maple := k.generate(request)
	var tiles := {}
	for surface in [1, 5, 9]:
		var uv: PackedVector2Array = maple.surfaces[surface][Mesh.ARRAY_TEX_UV]
		var indices: PackedInt32Array = maple.surfaces[surface][Mesh.ARRAY_INDEX]
		var contained := true
		for i in range(0, indices.size(), 3):
			var tile := (uv[indices[i]] * 2.).floor()
			tiles[tile] = true
			for j in [1, 2]:
				if (uv[indices[i + j]] * 2.).floor() != tile:
					contained = false
					break
		check(contained, "leaf UVs stay inside one scan")
	check(tiles.size() == 4, "all four leaf scans")
	var plain := k.impostor(maple.surfaces.slice(4, 7), 64, 10.)
	check(plain.layers == 2 and plain.pixels.size() == 64 * 64 * 8 * 8, "two-layer atlas")
	request.preset = "cherry"
	var cherry := k.generate(request)
	var parts: Array = cherry.surfaces.slice(4, 7)
	var spring := k.impostor(parts, 64, 10.)
	check(spring.layers == 3, "flower atlas")
	var pixels: PackedByteArray = spring.pixels
	parts[2] = null
	var summer := k.impostor(parts, 64, 10.)
	check(pixels.slice(0, summer.pixels.size()) == summer.pixels, "petals preserve leaves and wood")
	var flowers := 0
	for i in range(summer.pixels.size() + 3, pixels.size(), 4):
		if pixels[i] > 0:
			flowers += 1
	check(flowers > 0, "visible blossoms")
