@tool
extends RefCounted
## Assemble interlocking masses in local space. Scale the formation as a whole
## before computing normals and the collision surface.

const Geometry := preload("geometry.gd")
const PROFILES := ["Boulder", "Slab", "Mesa", "AlpineSpur", "TidalShelf", "Deposit", "Pebble"]
const TINT := {
	"Boulder": Color("7a766e"), "Slab": Color("5c636c"), "Mesa": Color("aa603c"),
	"AlpineSpur": Color("60666e"), "TidalShelf": Color("7c7872"),
	"Deposit": Color("77746f"), "Pebble": Color("676560"),
}

var _rng := RandomNumberGenerator.new()
var _points := PackedVector3Array()
var _indices := PackedInt32Array()


func generate(profile: String, rock_seed: int, finish: Material) -> ArrayMesh:
	if profile == "Pebble":
		return Geometry.pebble(rock_seed, finish)
	_rng.seed = rock_seed
	_points.clear()
	_indices.clear()
	var side := -1.0 if _rng.randf() < 0.5 else 1.0
	match profile:
		"Boulder":
			_mass(Vector3.ZERO, Vector3(2.45, 1.65, 1.88), 16.0, side * 0.21)
			_mass(Vector3(-side * 0.93, 0, 0.48), Vector3(1.1, 0.73, 0.96), 20.0)
		"Slab":
			_mass(Vector3.ZERO, Vector3(1.16, 5.8, 1.34), 32.0, side * 0.08)
			_mass(Vector3(side * 0.92, 0, 0.03), Vector3(0.85, 3.4, 1.18), 32.0, side * 0.13)
		"Mesa":
			_mass(Vector3.ZERO, Vector3(15.2, 10.6, 8.6), 36.0, 0.0, true)
			_mass(Vector3(side * 8, 0, 0.4), Vector3(9, 7, 6.8), 32.0, 0.0, true)
			_mass(Vector3(-side * 5.3, 0, 3.7), Vector3(7.2, 4.6, 5.2), 32.0, 0.0, true)
		"AlpineSpur":
			_mass(Vector3.ZERO, Vector3(16.8, 31.0, 12.6), 25.0, side * 0.14)
			_mass(Vector3(side * 11, 0, 0.5), Vector3(12.2, 21, 9.6), 28.0, side * 0.12)
			_mass(Vector3(-side * 11, 0, 1.5), Vector3(13, 15, 10.2), 26.0, -side * 0.08)
			_mass(Vector3(side * 4.8, 0, 6.2), Vector3(9.6, 9.4, 7.6), 24.0)
		"TidalShelf":
			_mass(Vector3.ZERO, Vector3(13.4, 6.6, 8.2), 8.0)
			for i in 3:
				var angle := TAU * (i + _rng.randf() * 0.3) / 3.0
				_mass(Vector3(cos(angle) * 7.4, 0, sin(angle) * 4.8), Vector3(6, 3.8, 4.6), 9.0)
		"Deposit":
			_mass(Vector3(-0.43, 0, 0), Vector3(0.84, 1.55, 1.46), 31.0, -0.09)
			_mass(Vector3(0.43, 0, -0.1), Vector3(0.82, 1.28, 1.32), 28.0, 0.08)
			_mass(Vector3(0.25, 0, 0.68), Vector3(0.83, 0.77, 0.75), 23.0)
		_:
			push_error("Unknown rock profile: " + profile)
			return null
	var noise := FastNoiseLite.new()
	noise.seed = rock_seed
	noise.frequency = 1.7
	return Geometry.build(_points, _indices, 1.35, Color(0.43, 0.43, 0.43), noise, finish)


func _mass(offset: Vector3, size: Vector3, sharpness: float, lean := 0.0, terrace := false) -> void:
	var ball := Geometry.sculpt(_rng.randi(), sharpness, 3, true)
	var vertices: PackedVector3Array = ball[0]
	var faces: PackedInt32Array = ball[1]
	var yaw := Basis(Vector3.UP, _rng.randf_range(-0.28, 0.28))
	size.y *= _rng.randf_range(0.88, 1.12)
	var first := _points.size()
	for p in vertices:
		p.y += 0.31
		if terrace:
			p.y = minf(p.y, 0.62 + 0.04 * p.x)
			var ledge := 1.0 + 0.047 * sin(p.y * 34.0 + p.x * 1.3)
			p.x *= ledge
			p.z *= ledge
		p *= size
		p.x += lean * p.y
		_points.append(offset + yaw * p)
	for index in faces:
		_indices.append(first + index)
