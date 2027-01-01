extends SceneTree


## Same camera and sky, no editor, uncapped, median and p95 after warmup.
func _init() -> void:
	run.call_deferred()


func measure(label: String) -> void:
	for i in 40:
		await process_frame
	var previous := Time.get_ticks_usec()
	var times: Array[float] = []
	for i in 180:
		await process_frame
		var stamp := Time.get_ticks_usec()
		times.push_back((stamp - previous) * .001)
		previous = stamp
	times.sort()
	print(
		label,
		" median_ms=",
		times[90],
		" p95_ms=",
		times[171],
		" calls=",
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		" primitives=",
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	)


func run() -> void:
	var scene = load("res://demo.tscn").instantiate()
	root.add_child(scene)
	var grass = scene.get_node("Grass")
	var tiers := [3] if "--ultra" in OS.get_cmdline_user_args() else [1, 0, 2]
	for tier in tiers:
		grass.quality = tier
		await process_frame
		while grass.rebuild or not grass.pending.is_empty() or not grass.jobs.is_empty():
			await process_frame
		print(grass.stats())
		await measure(str(tier))
	grass.enabled = false
	await measure("off")
	quit()
