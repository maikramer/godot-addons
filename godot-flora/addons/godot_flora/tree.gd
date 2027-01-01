@tool
extends Node3D
class_name FloraTree3D

## Standalone editable tree. Use FloraForest3D for shared, streamed trees.
signal generated
signal mature
const Lib = preload("res://addons/godot_flora/library.gd")
@export_enum(
	"oak",
	"pine",
	"willow",
	"birch",
	"palm",
	"cypress",
	"bonsai",
	"maple",
	"spruce",
	"poplar",
	"baobab",
	"dragon_tree",
	"japanese_maple",
	"dead_tree",
	"redwood",
	"shrub",
	"cherry",
	"apple",
	"juniper",
	"fern",
	"fir",
	"high_crown_fir"
)
var preset: String = "oak"
@export_file("*.ron", "*.yaml") var species_file: String
## RON incorporado ao plantar uma variante do mapa. Um arquivo externo tem prioridade.
@export_multiline var source_ron: String
@export var follow_file := true
@export var override_seed := false
@export var seed_value := 42
@export var fields: Dictionary = {}
@export_group("Crescimento")
@export var age: float = -1.
@export var rate: float = 0.
@export var gpu_growth := true
@export var lod_distances := Vector3(45, 110, 260)
@export var adaptive_lod := true
@export var shadow_distance := 90.
@export_group("Ambiente")
## Landscape brushes opt in to the host's surface and weather.
@export var follow_landscape := false
var landscape_weather: Dictionary = {}
@export_range(0., 1.) var year := .29
@export_range(0., 1.) var wetness := .0
@export_range(-1., 1.) var snow := -1.
@export var wind := Vector2(.3, .07)
@export_enum("Natural", "Frio", "Quente", "Musgo") var look := 0
@export_range(0., 1.) var illness := 0.
@export_range(0., 1.) var burn := 0.
@export var leaf_color := Color.TRANSPARENT
@export var wood_color := Color.TRANSPARENT
var library := Lib.new()
var result: Dictionary = {}
var request: Dictionary = {}
var error := ""
var _visual: MeshInstance3D
var _key := ""
var _file_time := -1
var _last_age := -2.
var _delay := 0.
var _shake := 0.
var _was_mature := false
var _poll := 0.
var _using_gpu := false


func _ready() -> void:
	_visual = MeshInstance3D.new()
	add_child(_visual, false, Node.INTERNAL_MODE_BACK)
	rebuild()


func options() -> Dictionary:
	var q := {"preset": preset, "set": fields.duplicate(), "op": "params"}
	if not species_file.is_empty():
		q.format = species_file.get_extension()
		q.source = (
			FileAccess.get_file_as_string(species_file)
			if FileAccess.file_exists(species_file)
			else ""
		)
	elif not source_ron.is_empty():
		q.format = "ron"
		q.source = source_ron
	if override_seed:
		q.seed = seed_value
	return q


func describe() -> Dictionary:
	return library.kernel.generate(options())


## Called on a detached instance. No meshes, shaders or template variants.
func _c3d_export(station: Dictionary = {}) -> Dictionary:
	if not species_file.is_empty() and not FileAccess.file_exists(species_file):
		return {"error": "Missing species file " + species_file}
	var query := options() if station.is_empty() else station.duplicate()
	query.switches = true
	var p: Dictionary = library.kernel.generate(query)
	if p.has("error"):
		return p
	if not p.has("switches"):
		return {"error": "Rebuild the godot-flora extension for procedural export"}
	var traits: Dictionary = p.switches
	return {
		"kind": "flora.v1", "seed": p.seed, "fields": p.fields, "under": p.under,
		"shape": traits.get("branches.crown_shape", ""),
		"leaves": traits.get("foliage.enabled", "true") == "true",
		"wood": (wood_color if wood_color.a > 0. else Lib.rgb(p.wood)).to_rgba32() >> 8,
		"leaf": (leaf_color if leaf_color.a > 0. else Lib.rgb(p.leaf)).to_rgba32() >> 8,
		"age": age, "mature": p.mature, "rate": rate,
		"header": ProjectSettings.globalize_path("res://addons/godot_flora/branching.h"),
	}


func save_species(path: String) -> Error:
	var r := describe()
	if r.has("error") or not path.get_extension() in ["ron", "yaml"]:
		return ERR_INVALID_DATA
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(r[path.get_extension()])
	f.close()
	return OK


func _signature() -> String:
	return str(
		[preset, species_file, source_ron, override_seed, seed_value, fields, gpu_growth, age < 0.]
	)


func rebuild() -> void:
	_key = _signature()
	_file_time = FileAccess.get_modified_time(species_file) if not species_file.is_empty() else 0
	request = options()
	var params := library.kernel.generate(request)
	error = params.get("error", "")
	if not error.is_empty():
		push_warning(error)
		return
	_using_gpu = gpu_growth and params.gpu and age >= 0.
	request.op = "gpu" if _using_gpu else "pool"
	request.age = age
	_last_age = age
	result = library.build(request)
	if result.is_empty():
		return
	_visual.mesh = result.meshes[0]
	generated.emit()


func shake(power := 1.) -> void:
	_shake = power


func _process(dt: float) -> void:
	if not _visual:
		return
	_poll += dt
	if _poll > .35:
		_poll = 0
		if (
			follow_file
			and species_file != ""
			and FileAccess.get_modified_time(species_file) != _file_time
		):
			_key = ""
	if _signature() != _key:
		rebuild()
	if result.is_empty():
		return
	if not Engine.is_editor_hint() and age >= 0. and rate != 0.:
		age = clampf(age + rate * dt, 0., result.mature)
	var grown: bool = age < 0. or age >= result.mature
	if grown and not _was_mature:
		mature.emit()
	_was_mature = grown
	_delay -= dt
	if _last_age != age and error.is_empty():
		if _using_gpu:
			library.advance(result, request, age)
			_last_age = age
		elif _delay <= 0.:
			rebuild()
			_delay = .05
	var camera := get_viewport().get_camera_3d()
	if Engine.is_editor_hint():
		camera = Engine.get_singleton("EditorInterface").get_editor_viewport_3d(0).get_camera_3d()
	if camera:
		var d := (
			camera.size
			if camera.projection == Camera3D.PROJECTION_ORTHOGONAL
			else camera.global_position.distance_to(global_position)
		)
		var shadow_d := d
		var projection := Lib.lod_factor(camera) if adaptive_lod else 0.
		if projection > 0.:
			var dimensions := global_basis.get_scale().abs()
			d /= clampf(result.extent * dimensions[dimensions.max_axis_index()] * projection, .4, 1.)
		var lod := (
			int(d >= lod_distances.x)
			+ int(d >= lod_distances.y)
			+ int(lod_distances.z > 0. and d >= lod_distances.z)
		)
		_visual.mesh = result.meshes[mini(lod, result.meshes.size() - 1)]
		_visual.cast_shadow = (
			GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			if shadow_d < shadow_distance
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		)
	if follow_landscape and not landscape_weather.is_empty():
		var local := landscape_weather
		library.weather_step(dt, local.year, local.wind, local.rain, local.snow, [], Vector4.ZERO)
	else:
		library.weather_step(dt, year, wind, wetness, snow, [], Vector4.ZERO)
	_shake = maxf(0., _shake - dt * 1.7)
	for m: ShaderMaterial in result.materials.values():
		m.set_shader_parameter("individual", Vector4(look + illness * .5, 0., burn, _shake))
		m.set_shader_parameter("leaf", leaf_color if leaf_color.a > 0. else Lib.rgb(result.leaf))
		m.set_shader_parameter("wood", wood_color if wood_color.a > 0. else Lib.rgb(result.wood))
