extends SceneTree
## Run against the consuming project with --path /path/to/game -s /absolute/path/to/authored.gd.
func _init() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/flora.json"))
	var count := 0
	var failures := 0
	var k := FloraKernel.new()
	for key: String in data.species:
		var q: Dictionary = data.species[key].duplicate()
		for variant in int(q.variants):
			q.variant = variant
			q.op = "pool"
			var actual := k.generate(q)
			var suffix := "_" + str(variant) if variant > 0 else ""
			var path := "res://data/flora_templates/world_" + key + suffix + ".flora"
			var bytes := FileAccess.get_file_as_bytes(path)
			if bytes.is_empty() or var_to_bytes(actual) != bytes.slice(4).decompress(bytes.decode_u32(0), FileAccess.COMPRESSION_ZSTD):
				push_error("Mismatch in authored pool " + key + suffix)
				failures += 1
			count += 1
	print("Authored pools ", count, " failures ", failures)
	quit(int(failures > 0))
