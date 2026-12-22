@tool
extends RefCounted

const ROOT := "res://addons/godot_fence/textures/"
static var cache := {}
static var wind := Vector2(2.0, 0.3)
static var actor := Vector3.DOWN * 10000.0


static func get_set(key: String) -> Material:
	if cache.has(key):
		return cache[key]
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var path := ROOT + key + "/"
	if key == "iron":
		mat.albedo_color = Color(0.20, 0.21, 0.23)
		mat.metallic = 0.75
		mat.roughness = 0.54
	elif key == "rope_hemp":
		var rope := ShaderMaterial.new()
		rope.shader = preload("rope.gdshader")
		rope.set_shader_parameter("fibers", load(path + "albedo.webp"))
		rope.set_shader_parameter("grain", load(path + "normal.webp"))
		cache[key] = rope
		return rope
	elif ResourceLoader.exists(path + "albedo.webp"):
		mat.albedo_texture = load(path + "albedo.webp")
		mat.normal_enabled = true
		mat.normal_texture = load(path + "normal.webp")
		mat.ao_enabled = true
		mat.ao_texture = load(path + "orm.webp")
		mat.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		mat.roughness_texture = mat.ao_texture
		mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		mat.heightmap_enabled = true
		mat.heightmap_texture = load(path + "height.webp")
		mat.heightmap_scale = 1.1
	else:
		push_warning("Missing fence material: " + key)
		mat.albedo_color = Color("856646")
	cache[key] = mat
	return mat


static func move_ropes(breeze: Vector2, hero: Vector3) -> void:
	wind = breeze.limit_length(10.0)
	actor = hero
	var rope: ShaderMaterial = cache.get("rope_hemp")
	if rope:
		rope.set_shader_parameter("wind", wind)
		rope.set_shader_parameter("actor", actor)
