@tool
extends RefCounted
## Generate native Inspector fields from the active style, including fork
## parameters. Stable keys include both indices, so undo works across selection.
const RANGES = {
	"density": "0,512,.1",
	"height_bias": "-1,1,.01",
	"width": "0.001,1,.001",
	"head_width": "0,1,.001",
	"head_tiers": "0,4,1",
	"petals": "0,15,1",
	"toon_bands": "0,16,1",
	"tuft_spacing": ".05,3,.01",
	"wind_scale": "0,4,.01",
	"patch_size": ".1,100,.1,or_greater",
	"height_patch_size": ".1,100,.1,or_greater",
	"bare_patch_size": ".1,100,.1,or_greater"
}


static func fields(styles: Array, style: int, plant: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if style >= styles.size():
		return out
	var s: Dictionary = styles[style]
	for k in [-1, plant]:
		if k >= s.plants.size():
			continue
		var data: Dictionary = s if k < 0 else s.plants[k]
		for key: String in data:
			if key == "plants" or (k == 0 and key in ["share", "clustering"]):
				continue
			var prefix := "style_%02d/" % style
			if k >= 0:
				prefix += "plant_%02d/" % k
			var field := {
				"name": prefix + key,
				"type": TYPE_FLOAT,
				"usage": PROPERTY_USAGE_EDITOR,
				"hint": PROPERTY_HINT_RANGE,
				"hint_string": RANGES.get(key, "0,1,.01")
			}
			if key.ends_with("_color"):
				field.type = TYPE_COLOR
				field.hint = PROPERTY_HINT_COLOR_NO_ALPHA
				field.hint_string = ""
			elif key == "height":
				field.type = TYPE_VECTOR2
				field.hint_string = "0,64,.01"
			elif key in ["head_tiers", "petals", "toon_bands"]:
				field.type = TYPE_INT
			out.append(field)
	return out


static func section(styles: Array, path: String) -> Dictionary:
	var keys := path.split("/")
	var id := int(keys[0].trim_prefix("style_"))
	if id >= styles.size():
		return {}
	if keys.size() == 2:
		return styles[id]
	var k := int(keys[1].trim_prefix("plant_"))
	return styles[id].plants[k] if k < styles[id].plants.size() else {}


static func read(styles: Array, path: String) -> Variant:
	var d := section(styles, path)
	var key := path.get_file()
	if not d.has(key):
		return null
	var v: Variant = d[key]
	if key == "height":
		return Vector2(v[0], v[1])
	if key.ends_with("_color"):
		return Color(v[0], v[1], v[2]).linear_to_srgb()
	if key in ["head_tiers", "petals", "toon_bands"]:
		return int(v)
	return v


static func apply(styles: Array, changes: Dictionary) -> Array:
	var out := styles.duplicate(true)
	for path: String in changes:
		var d := section(out, path)
		var key := path.get_file()
		if not d.has(key):
			continue
		var v: Variant = changes[path]
		if v is Color:
			var c: Color = v.srgb_to_linear()
			d[key] = [c.r, c.g, c.b]
		elif v is Vector2:
			d[key] = [minf(v.x, v.y), maxf(v.x, v.y)]
		else:
			d[key] = v
	return out
