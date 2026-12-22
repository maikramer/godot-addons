extends Node3D
const Forest = preload("res://addons/godot_flora/forest.gd")
@onready var tree: FloraTree3D = $Exemplar
@onready var camera: Camera3D = $Camera
var forest := Forest.new()
var ground_mat := ShaderMaterial.new()
var species: Array
var caption := Label.new()
var label := Label.new()
var radius := 22.
var yaw := .17
var pitch := .11
var next_year := .71
var goal_height := 5.
var season := 2
var solo := false


func hud(node: Label, p: Vector2, size: int, col: String) -> void:
	node.position = p
	node.add_theme_font_size_override("font_size", size)
	node.add_theme_color_override("font_color", Color(col))
	node.add_theme_constant_override("outline_size", 5)
	node.add_theme_color_override("font_outline_color", Color("101e21a9"))
	add_child(node)


func _ready() -> void:
	add_child(forest)
	var floor_body := StaticBody3D.new()
	var hit := CollisionShape3D.new()
	hit.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(hit)
	add_child(floor_body)
	ground_mat.shader = preload("res://demo/grass.gdshader")
	$Ground.material_override = ground_mat
	species = tree.library.kernel.generate({"op": "catalog"}).presets
	forest.species = {
		"oak": {"preset": "oak", "variants": 4},
		"birch": {"preset": "birch", "variants": 4},
		"fir": {"preset": "fir", "variants": 4},
		"poplar": {"preset": "poplar", "variants": 3},
		"fern": {"preset": "fern", "variants": 3},
		"shrub": {"preset": "shrub", "variants": 3},
		"apple": {"preset": "apple", "variants": 2}
	}
	forest.plant(
		"orchard", "apple", Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * 1.8), Vector3(12, 0, 1))
	)
	forest.scatter(
		Rect2(-90, -105, 180, 123),
		["oak", "birch", "fir", "poplar"],
		5.3,
		77,
		[2, 1, .9, 1],
		func(p: Vector3): return 0. if p.z > -9. and absf(p.x) < 13. else .95
	)
	forest.scatter(
		Rect2(-27, -23, 54, 34),
		["fern", "shrub"],
		1.42,
		802,
		[3, 1],
		func(p: Vector3): return .82 if absf(p.x) > 4. or p.z < -2.5 else 0.,
		4.
	)
	hud(label, Vector2(42, 29), 15, "ffe1a1")
	hud(caption, Vector2(40, 53), 34, "fff7e6")
	var help := Label.new()
	hud(help, Vector2(42, 722), 16, "fff7e6")
	help.text = "← →   Espécie      1–4   Estação      Espaço   Crescer      V   Rajada      F   Isolar      N   Semente\nArraste com botão direito para orbitar      Roda para aproximar      Clique numa árvore do bosque para cortar"
	_frame()


func _frame() -> void:
	var bounds := tree.result.meshes[0].get_aabb() as AABB
	goal_height = bounds.get_center().y
	radius = maxf(2., maxf(bounds.size.y * 1.88, bounds.size.x * 1.25))


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and (event.button_mask & MOUSE_BUTTON_MASK_RIGHT) != 0:
		yaw -= event.relative.x * .008
		pitch = clampf(pitch + event.relative.y * .005, -.08, 1.25)
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			radius = maxf(1., radius * .89)
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			radius = minf(160., radius * 1.12)
		if event.button_index == MOUSE_BUTTON_LEFT and not solo:
			var start := camera.project_ray_origin(event.position)
			var ray := camera.project_ray_normal(event.position)
			var hit := get_world_3d().direct_space_state.intersect_ray(
				PhysicsRayQueryParameters3D.create(start, start + ray * 70)
			)
			if hit and hit.collider.has_meta("flora_id"):
				forest.chop(hit.collider.get_meta("flora_id"), Vector2(ray.x, ray.z))
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode >= KEY_1 and event.keycode <= KEY_4:
		season = event.keycode - KEY_1
		next_year = [.024, .3, .71, .94][season]
	match event.keycode:
		KEY_LEFT, KEY_RIGHT, KEY_N:
			if event.keycode == KEY_N:
				tree.override_seed = true
				tree.seed_value += 1
			else:
				tree.preset = species[posmod(
					species.find(tree.preset) + (1 if event.keycode == KEY_RIGHT else -1),
					species.size()
				)]
			tree.age = -1
			tree.rebuild()
			_frame()
		KEY_SPACE:
			tree.rate = tree.result.mature / 7.
			tree.age = 0.
		KEY_F:
			solo = not solo
			forest.visible = not solo
		KEY_V:
			forest.gust(Vector2(-8, 0))
			tree.library.gust = forest.library.gust
			tree.library.gust_speed = 18.
			tree.shake(.54)


func _process(dt: float) -> void:
	var target := Vector3.UP * goal_height
	camera.position = (
		target + Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * radius
	)
	camera.look_at(target)
	tree.year = move_toward(tree.year, next_year, dt * .45)
	forest.year = tree.year
	ground_mat.set_shader_parameter("snow", tree.library.snow)
	label.text = (
		"GODOT FLORA      /      %02d   DE   %02d     •     %s"
		% [
			species.find(tree.preset) + 1,
			species.size(),
			["PRIMAVERA", "VERÃO", "OUTONO", "INVERNO"][season]
		]
	)
	caption.text = tree.preset.capitalize() + "    ·    " + str(int(tree.result.seed))
