@tool
extends RefCounted
## World-space footprints. Store compression separately so opposing bends
## don't cancel the footprint at its centre when the GPU filters the map.
const SIDE := 128
const STEP := .25
const NEUTRAL := Color8(128, 128, 0)
var cells: Dictionary[Vector2i, Vector3] = {}
var image := Image.create_empty(SIDE, SIDE, false, Image.FORMAT_RGBA8)
var texture: ImageTexture
var origin := Vector2i.ZERO
var _previous: Dictionary[int, Vector2] = {}
var _current: Dictionary[int, Vector2] = {}


func _init() -> void:
	image.fill(NEUTRAL)
	texture = ImageTexture.create_from_image(image)


func clear() -> void:
	_previous.clear()
	_current.clear()
	if not cells.is_empty():
		cells.clear()
		image.fill(NEUTRAL)
		texture.update(image)


func follow(id: int, p: Vector2, radius: float, strength: float) -> void:
	var start: Vector2 = _previous.get(id, p)
	_current[id] = p
	# A teleport must never draw a stripe across the meadow.
	if start.distance_squared_to(p) > 4.:
		start = p
	_sweep(start, p, radius, strength)


func stamp(p: Vector2, radius: float, strength: float) -> void:
	_sweep(p, p, radius, strength)


func _sweep(a: Vector2, b: Vector2, radius: float, strength: float) -> void:
	radius = clampf(radius, .1, 2.)
	strength = clampf(strength, 0., 1.)
	var motion := b - a
	var along := motion / maxf(.000001, motion.length_squared())
	var drag := motion.limit_length(.25) * 2.
	var lo := Vector2i(((a.min(b) - Vector2.ONE * radius) / STEP).floor())
	var hi := Vector2i(((a.max(b) + Vector2.ONE * radius) / STEP).floor())
	for z in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			var key := Vector2i(x, z)
			var d := (Vector2(key) + Vector2.ONE * .5) * STEP - a
			d -= motion * clampf(d.dot(along), 0., 1.)
			var weight := (1. - smoothstep(.18, 1., d.length() / radius)) * strength
			if weight <= 0. or (cells.has(key) and cells[key].z >= weight):
				continue
			var push := (d.normalized() + drag).normalized()
			cells[key] = Vector3(push.x, push.y, weight)


func update(focus: Vector2, delta: float, recovery: float) -> void:
	var old := _previous
	_previous = _current
	_current = old
	_current.clear()
	if cells.is_empty():
		return
	origin = Vector2i((focus / STEP).floor()) - Vector2i.ONE * (SIDE / 2)
	image.fill(NEUTRAL)
	var decay := delta / maxf(.01, recovery)
	for key: Vector2i in cells.keys():
		var at := key - origin
		var push := cells[key]
		if at.x < 0 or at.y < 0 or at.x >= SIDE or at.y >= SIDE or push.z < .005:
			cells.erase(key)
			continue
		image.set_pixel(at.x, at.y, Color(
			(128. + 127. * push.x * push.z) / 255.,
			(128. + 127. * push.y * push.z) / 255., push.z
		))
		push.z -= decay
		cells[key] = push
	texture.update(image)
