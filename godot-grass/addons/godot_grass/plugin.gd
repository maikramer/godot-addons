@tool
extends "res://addons/world_tools/world_plugin.gd"

const Grass = preload("grass.gd")
var target: Grass
var palette: OptionButton
var cover: SpinBox
var softness: SpinBox
var summary: Label
var quality: OptionButton
var preset: OptionButton
var density: SpinBox
var wind: SpinBox
var preview: CheckButton
var shadows: CheckButton
var apply: Button
var presets: Dictionary
var elapsed := 0.
var last_preset := ""


func _enter_tree() -> void:
	setup("Relva", "GodotGrass", "MultiMeshInstance3D", Color("badf82"))
	section("Cobertura", "GodotGrass")
	tiles(["Pintar", "Limpar", "Restaurar", "Amostra"], ["Paint", "Clear", "Reload", "ColorPick"])
	brush("Pintar no 3D", 5.)
	palette = choices("", [])
	cover = number("Cobertura", .01, 1., .01, 1.)
	softness = number("Suavidade", 0., 1., .05, .25)
	choose(0)
	summary = label("")
	section("Campo", "Environment")
	presets = JSON.parse_string(
		FileAccess.get_file_as_string("res://addons/godot_grass/presets.json")
	)
	preset = choices("", presets.keys())
	quality = choices(
		"Qualidade", ["Baixa · 40 m", "Média · 70 m", "Alta · 100 m", "Ultra · 150 m"]
	)
	density = number("Densidade", 0., 4., .05, 1.)
	wind = number("Vento", 0., 4., .05, 1.)
	preview = check("Prévia no editor")
	shadows = check("Sombras")
	apply = action("Aplicar ao campo", "Save", _apply_field)
	action("Ler do campo", "Reload", _refresh)
	label("Limpar abre clareiras. Restaurar recupera a vegetação original. [ ] raio · Esc cancelar")
	scene_changed.connect(func(_root): _refresh.call_deferred())
	EditorInterface.get_selection().selection_changed.connect(_selection_changed)
	_refresh.call_deferred()


func choose(index: int) -> void:
	super.choose(index)
	if cover:
		cover.get_parent().visible = index == 0
		palette.visible = index == 0 or index == 3
		softness.get_parent().visible = index < 2


func _selection_changed() -> void:
	# Selecting a fence or a tree must not discard the current grass brush.
	if selection_for(Grass) != target:
		_refresh()


func _refresh() -> void:
	target = selection_for(Grass) as Grass
	enabled.disabled = target == null
	apply.disabled = target == null
	if not target:
		enabled.button_pressed = false
		summary.text = "Selecione um GrassField3D."
		return
	quality.select(target.quality)
	density.value = target.density
	wind.value = target.wind_scale
	preview.button_pressed = target.preview_in_editor
	shadows.button_pressed = target.shadows
	preset.select(presets.keys().find(target.preset))
	_palette()


func _palette() -> void:
	last_preset = target.preset
	preset.visible = target.style_map.is_empty()
	palette.clear()
	var styles := Grass.Inspector.apply(target.source_styles, target.palette_edits)
	for i in styles.size():
		var s: Dictionary = styles[i]
		var names: Array = presets.keys().filter(
			func(key): return presets[key] == target.source_styles[i]
		)
		var title := (
			str(names[0]) if names else "Estilo %02d · %d plantas" % [i + 1, s.plants.size()]
		)
		var labels: Array = target.style_map.get("style_names", [])
		if i < labels.size():
			title = "%02d · %s" % [i, labels[i]]
		var image := Image.create(30, 16, false, Image.FORMAT_RGB8)
		for j in 3:
			var c: Array = s[["ground_color", "dry_color", "ground_color"][j]]
			if j == 2:
				c = s.plants[0].get("tip_color", c)
			image.fill_rect(Rect2i(j * 10, 0, 10, 16), Color(c[0], c[1], c[2]).linear_to_srgb())
		palette.add_icon_item(ImageTexture.create_from_image(image), title)
	if palette.item_count:
		palette.select(clampi(target.style_index, 0, palette.item_count - 1))


func _process(delta: float) -> void:
	elapsed += delta
	if elapsed < .35 or not is_instance_valid(target) or not dock.is_visible_in_tree():
		return
	elapsed = 0.
	if (
		last_preset != target.preset
		or palette.item_count != target.source_styles.size()
		or preset.visible != target.style_map.is_empty()
	):
		_palette()
	summary.text = (
		"%s · %d m² editados\n%d blocos · %d instâncias"
		% [target.name, target.paint.size(), target.tiles.size(), target.resident_instances]
	)


func _apply_field() -> void:
	if not is_instance_valid(target):
		return
	var changes := {
		"quality": quality.selected,
		"density": density.value,
		"wind_scale": wind.value,
		"shadows": shadows.button_pressed,
		"preview_in_editor": preview.button_pressed
	}
	if target.style_map.is_empty() and preset.selected >= 0:
		changes.preset = preset.get_item_text(preset.selected)
	edit(target, "Relva · campo", changes)


func ready_to_paint() -> bool:
	return is_instance_valid(target) and target.scatter != null and palette.selected >= 0


func draw_tool(canvas: Control) -> void:
	if mode_id < 2:
		ring(canvas, brush_center, radius.value * (1. - softness.value), Vector3.BACK, Color.WHITE)


func commit_drag() -> void:
	if mode_id == 3:
		var at := Vector2(drag[0].x, drag[0].z).floor() + Vector2(.5, .5)
		var sample := target.scatter.sample(at)
		palette.select(int(sample.y))
		cover.value = sample.x
		choose(0)
		return
	var weights := brush_weights(stamps(), radius.value, softness.value)
	var style := palette.selected if mode_id == 0 else -1
	var next := paint_cells(target, weights, style, cover.value, mode_id == 2)
	if next != target.paint:
		edit(target, "Relva · " + modes[mode_id].text, {"paint": next})


static func brush_weights(path: Array[Vector3], r: float, feather: float) -> Dictionary:
	var extent := ceili(r)
	var weights := {}
	for point in path:
		var p := Vector2(point.x, point.z)
		var origin := Vector2i(p.floor())
		for x in range(-extent, extent + 1):
			for z in range(-extent, extent + 1):
				var cell := origin + Vector2i(x, z)
				var dist := p.distance_to(Vector2(cell) + Vector2(.5, .5))
				if dist > r:
					continue
				var w := 1. if feather == 0. else 1. - smoothstep(1. - feather, 1., dist / r)
				if w > weights.get(cell, 0.):
					weights[cell] = w
	return weights


# A negative style clears coverage without destroying the underlying palette index.
static func paint_cells(
	field: Grass, weights: Dictionary, style: int, coverage: float, restore := false
) -> Dictionary:
	var next := field.paint.duplicate()
	for cell: Vector2i in weights:
		if restore:
			next.erase(cell)
			continue
		var base: Vector2 = (
			field.paint[cell]
			if field.paint.has(cell)
			else field.scatter.sample(Vector2(cell) + Vector2(.5, .5))
		)
		var value := lerpf(base.x, coverage if style >= 0 else 0., weights[cell])
		next[cell] = Vector2(value, style if style >= 0 else base.y)
	return next
