extends SceneTree


func _init() -> void:
	var g := preload("res://addons/godot_elements/compute.gd").new()
	if not g.open():
		quit(1)
		return
	var cloud := preload("res://addons/godot_elements/atmosphere.gd").new()
	cloud.setup(g)
	var w := g.kernel.request({"hours": 12, "preset": "PartlyCloudy"})
	var view := Transform3D(Basis(Vector3.RIGHT, .52), Vector3(0, 8, 0))
	for i in 3:
		cloud.step(view, Projection.create_perspective(67., 16. / 9., .1, 40000.), w, .15)
		cloud.refresh()
	var im := cloud.image()
	var lo := 1.
	var hi := 0.
	for z in cloud.shadow:
		lo = minf(z, lo)
		hi = maxf(z, hi)
	print(
		"pass count ",
		g.calls.size(),
		" transmission ",
		lo,
		"..",
		hi,
		" clouds ",
		im.get_pixel(25, 35)
	)
	im.convert(Image.FORMAT_RGB8)
	im.save_png("res://.build/march.png")
	var ok := hi - lo > .01 and not g.failed
	print("DISPATCH ", ",".join(g.calls.keys()))
	g.close()
	quit(int(not ok))
