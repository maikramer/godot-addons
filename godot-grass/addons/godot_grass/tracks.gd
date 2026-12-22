@tool
extends RefCounted
## Sparse world-space footprints. Only upload when someone is in the grass
## or a trail is recovering. Keys survive a moving camera without resampling.
const SIDE := 128
const STEP := .25
var cells: Dictionary[Vector2i,Vector2] = {}
var image := Image.create_empty(SIDE, SIDE, false, Image.FORMAT_RG8)
var texture: ImageTexture
var origin := Vector2i.ZERO
var dirty := false


func _init() -> void:
	image.fill(Color8(128, 128, 0))
	texture = ImageTexture.create_from_image(image)


func stamp(p: Vector2, radius: float, strength: float) -> void:
	radius = clampf(radius, .1, 2.)
	var center := Vector2i((p / STEP).floor())
	var extent := ceili(radius / STEP)
	for z in range(-extent, extent + 1):
		for x in range(-extent, extent + 1):
			var key := center + Vector2i(x, z)
			var d := (Vector2(key) + Vector2.ONE * .5) * STEP - p
			var weight := (1. - smoothstep(.18, 1., d.length() / radius)) * strength
			if weight <= 0. or (cells.has(key) and cells[key].length() >= weight):
				continue
			cells[key] = (
				(d.normalized() if d.length_squared() > .000001 else Vector2.RIGHT) * weight
			)
			dirty = true


func update(focus: Vector2, delta: float, recovery: float) -> void:
	if not dirty and cells.is_empty():
		return
	origin = Vector2i((focus / STEP).floor()) - Vector2i.ONE * (SIDE / 2)
	image.fill(Color8(128, 128, 0))
	for key: Vector2i in cells.keys():
		var at := key - origin
		var push := cells[key]
		if at.x < 0 or at.y < 0 or at.x >= SIDE or at.y >= SIDE or push.length_squared() < .0001:
			cells.erase(key)
			continue
		image.set_pixel(
			at.x, at.y, Color8(roundi(128 + 127 * push.x), roundi(128 + 127 * push.y), 0)
		)
		cells[key] = push.move_toward(Vector2.ZERO, delta / maxf(.01, recovery))
	texture.update(image)
	dirty = false
