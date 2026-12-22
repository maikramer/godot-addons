extends SceneTree


func _init() -> void:
	var gpu := preload("res://addons/godot_elements/compute.gd").new()
	if not gpu.open():
		quit(1)
		return
	print("KERNELS ", ",".join(gpu.kernel.compute("")))
	for name in gpu.kernel.compute(""):
		gpu.program(name)
	print("pipelines ", gpu.programs.size())
	gpu.buffer("height", 1024)
	gpu.buffer("sand", 1024)
	gpu.uniform(
		"gen", [Vector4i(32, 32, 6, 473), [1, 40, 20, .4], [5, .25], [.5, .3, .4, .5], [2, 2.4]]
	)
	gpu.dispatch("terrain_generate", ["gen", "height", "sand"], Vector3i(32, 32, 1))
	var a := gpu.read("height")
	print("bed ", a[32], " ", a[545], " sand ", gpu.read("sand")[55])
	var ok: bool = not gpu.failed and a[32] != a[545] and gpu.programs.size() == 56
	gpu.close()
	quit(int(not ok))
