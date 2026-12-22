extends SceneTree

const Grass = preload("res://addons/godot_grass/grass.gd")
const Blades = preload("res://addons/godot_grass/blades.gd")
var errors := 0


func check(ok: bool, label: String) -> void:
	if not ok:
		errors += 1
		push_error(label)


func _init() -> void:
	run.call_deferred()


func run() -> void:
	var presets: Dictionary = JSON.parse_string(
		FileAccess.get_file_as_string("res://addons/godot_grass/presets.json")
	)
	check(presets.size() == 39, "39 upstream and Vael presets")
	var flat := PackedFloat32Array()
	flat.resize(225)
	var flowers := 0
	for name: String in presets:
		var gen := GrassScatter.new()
		var preset: Dictionary = presets[name]
		if not gen.configure([preset], [], PackedByteArray(), 0, 4.):
			check(false, "invalid preset: " + name)
			continue
		var a := gen.tile(Vector2i.ZERO, flat, 1., 7)
		check(a.size() == 3 and a[0].size() + a[1].size() > 0, "empty: " + name)
		check(Blades.palette([preset]).get_height() == preset.plants.size(), "palette: " + name)
		if not a[1].is_empty():
			flowers += 1
	print("presets ", presets.size(), ", flower mixes ", flowers)
	check(flowers > 0, "round flowers")
	var gen := GrassScatter.new()
	var s: Dictionary = presets.FLOWERING_MEADOW.duplicate(true)
	s.bare_share = 0.
	s.density = 50.
	check(gen.configure([s], [], PackedByteArray(), 0, 4.), "configure")
	check(not gen.configure([s], [], PackedByteArray(), 0, 4.), "immutable layout")
	var k := Vector2i(-12, 48)
	var full := gen.tile(k, flat, 1., 4)
	var half := gen.tile(k, flat, 1., 4, .5)
	check(full == gen.tile(k, flat, 1., 4), "deterministic")
	check(full != gen.tile(k, flat, 1., 5), "seed")
	check(full[0].size() + full[1].size() == 7200 * 16, "authored density")
	for i in 2:
		check(half[i] == full[i].slice(0, half[i].size()), "stable prefix at distance")
		for j in range(0, full[i].size(), 16):
			var buffer: PackedFloat32Array = full[i]
			check(
				(
					buffer[j + 3] >= 0
					and buffer[j + 3] < 12
					and buffer[j + 11] >= 0
					and buffer[j + 11] < 12
				),
				"root in tile"
			)
			check(buffer[j + 5] > 0 and absf(buffer[j + 7] + .025) < .001, "height")
			check(buffer[j + 12] < s.plants.size(), "plant index")
	for y: float in [195., NAN]:
		flat.fill(y)
		var none := gen.tile(k, flat, 1., 4)
		check(none[0].is_empty() and none[1].is_empty(), "altitude / holes")
	for z in 15:
		for x in 15:
			flat[z * 15 + x] = float(x)
	check(gen.tile(k, flat, 1., 4)[0].is_empty(), "slope over 38 degrees")
	check(gen.tile(k, PackedFloat32Array(), 1., 4).is_empty(), "short grid")
	var plots := [
		{"center": [0, 0], "size": [18, 15], "style": 1},
		{"center": [0, 0], "size": [6, 2], "yaw": PI * .5, "style": 2}
	]
	var map := GrassScatter.new()
	check(not map.configure([s], [], PackedByteArray(), 2, 4.), "reject truncated mask")
	check(
		map.configure([s, s, s], plots, PackedByteArray([0, 255, 0, 0, 0, 0, 0, 0]), 2, 4.), "map"
	)
	check(map.sample(Vector2(-1, -1)).x == 0, "never override blocked")
	check(map.sample(Vector2(.5, 2)) == Vector2(1, 2), "rotation and smaller plot")
	check(map.sample(Vector2(2, .5)) == Vector2(1, 1), "outer plot")
	check(map.sample(Vector2(5, 0)).x == 0, "world bounds")
	var painted := GrassScatter.new()
	var cells := {Vector2i(-1, -2): Vector2(.25, 1), Vector2i.ZERO: Vector2.ZERO}
	check(not painted.configure([s], [], PackedByteArray(), 0, 4., cells), "reject stale palette")
	check(painted.configure([s, s, s], plots, PackedByteArray(), 0, 4., cells), "paint")
	cells.clear()
	check(painted.sample(Vector2(-.1, -1.1)) == Vector2(.25, 1), "immutable negative cell")
	check(painted.sample(Vector2(.5, .5)).x == 0., "erase over plot")
	check(painted.sample(Vector2(.5, 1.5)) == Vector2(1, 2), "untouched plot")
	for pair in [[0., 1.], [.2, .5], [.5, .25], [.9, .075], [1., 0.]]:
		check(is_equal_approx(Grass.falloff(pair[0] * 100., 100.), pair[1]), "falloff")
	var scene: Node = load("res://demo.tscn").instantiate()
	root.add_child(scene)
	var field: Grass = scene.get_node("Grass")
	var cam: Camera3D = scene.get_node("Camera")
	field.quality = 0
	for i in 5:
		await process_frame
	field.set("style_00/plant_00/width", .041)
	check(field.get("style_00/plant_00/width") == .041, "inspector")
	field.paint = {Vector2i(-4, 2): Vector2(.5, 0)}
	var packed := PackedScene.new()
	check(packed.pack(scene) == OK, "pack")
	var loaded := packed.instantiate()
	check(
		loaded.get_node("Grass").palette_edits.has("style_00/plant_00/width"), "serialized override"
	)
	check(loaded.get_node("Grass").paint == field.paint, "serialized brush")
	loaded.free()
	for i in 5:
		cam.position.x += 230
		await process_frame
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	field.rebuild = true
	for i in 600:
		await process_frame
		if field.pending.is_empty() and field.jobs.is_empty() and field._edit_due == 0:
			break
	check(field.selected_count > 0 and field.selected_count <= 100000, "tier cap")
	check(field.tiles.size() == field.wanted.size(), "no missing tiles after teleport")
	var before := field.generated
	for i in 10:
		await process_frame
	check(field.generated == before, "idle camera does not regenerate")
	field.density = 0.
	await process_frame
	await process_frame
	check(field.resident_instances == 0, "zero density")
	field.density = 1.
	await process_frame
	await process_frame
	scene.queue_free()
	await process_frame
	await process_frame
	print("Grass failures: ", errors)
	quit(errors)
