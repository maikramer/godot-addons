extends SceneTree
const Lib = preload("res://addons/godot_flora/library.gd")


func _init() -> void:
	var lib := Lib.new()
	for preset in lib.kernel.generate({"op": "catalog"}).presets:
		var data := lib.build({"op": "pool", "preset": preset}, true)
		if data.meshes.size() != 4:
			quit(1)
			return
		if data.gpu:
			var opts = {"op": "gpu", "preset": preset}
			var g := lib.build(opts)
			lib.advance(g, opts, 2.)
		print(preset, " ", data.meshes.size())
	quit()
