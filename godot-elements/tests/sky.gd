extends SceneTree
var thunder := 0
var failed := 0


func check(ok: bool, text: String) -> void:
	if not ok:
		push_error(text)
		failed += 1


func _init() -> void:
	run.call_deferred()


func run() -> void:
	var demo := load("res://demo/vale.tscn").instantiate() as Node3D
	root.add_child(demo)
	var e := demo.get_node("Elements")
	var cam := demo.get_node("Camera") as Camera3D
	demo.controls.hide()
	demo.info.hide()
	e.external_clock = true
	for test in [
		["day", 8., "PartlyCloudy"],
		["dusk", 19.92, "PartlyCloudy"],
		["night", 0., "Clear"],
		["storm", 10., "Thunderstorm"],
		["snow", 10., "Snow"]
	]:
		e.hours = test[1]
		e.date = Vector3i(2026, 6, 29)
		e.force_weather(test[2])
		check(e.state.weather == test[2] and e.horizon != null, "sky " + test[0])
		var target: Vector3 = e.vec(e.state.sky.moon if test[0] == "night" else e.state.sky.sun)
		target.y = minf(target.y, .27) if test[0] != "dusk" else .095
		cam.position.y = 64. if test[0] == "night" else 5.
		cam.look_at(cam.global_position + target)
		for i in 14:
			e.advance(.05)
			await process_frame
		await RenderingServer.frame_post_draw
		var picture := root.get_texture().get_image()
		check(picture.save_png("res://.build/" + test[0] + ".png") == OK, "capture")
		check(picture.get_pixel(50, 50) != picture.get_pixel(400, 400), "rendered pixels")
		print(
			test[0], " ", e.state.hour, " ", e.state.sky.altitude, " ", e.state.sky.moon_light_lux
		)
	e.force_weather("Clear")
	e.fx.reset()
	e.thunder.connect(func(_at: Vector3, _level: float) -> void: thunder += 1)
	e.strike(cam.global_position - Vector3(0., 0., 343.), 77)
	e.advance(.05)
	check(e.fx.flash > .2 and thunder == 0, "Light precedes sound")
	for i in 20:
		e.advance(.05)
	check(thunder == 1 and e.fx.bolts.is_empty(), "Delayed thunder")
	var surface := preload("res://addons/godot_elements/surface.gd").new()
	surface.follow(Vector3.ZERO, .1, true)
	surface.follow(Vector3.RIGHT, .1, true)
	check(surface.stamps.size() == 1 and surface.tracks.get_pixel(272, 254).r > 0., "Fresh track")
	surface.follow(Vector3.RIGHT, 56., false)
	check(surface.stamps.is_empty() and surface.tracks.get_pixel(272, 254).r == 0., "Expired track")
	print("Sky failures ", failed)
	quit(int(failed > 0))
