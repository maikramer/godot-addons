extends RefCounted
## One fixed-step world. Positions use [x,z] for 3D or [x,y] for 2D.

signal event(data: Dictionary)
var kernel := FaunaKernel.new()


static func plane(point: Variant) -> Array:
	if point is Vector3:
		return [point.x, point.z]
	return [point.x, point.y]


func request(command: Dictionary) -> Dictionary:
	var result := kernel.dispatch(command)
	if result.has("error"):
		push_error("Fauna: " + result.error)
	return result


func load_brain(path: String, diet := {}) -> Dictionary:
	return request({"op":"load", "text":FileAccess.get_file_as_string(path), "diet":diet})


func spawn(species: String, at: Variant, options := {}) -> int:
	return int(request({"op":"spawn", "species":species, "pos":plane(at), "options":options}).get("id", 0))


func remove(id: int) -> void:
	request({"op":"remove", "id":id})


func state(id: int) -> Dictionary:
	return request({"op":"agent_state", "id":id})


func save_learning(id: int) -> String:
	return request({"op":"save", "id":id}).get("saved", "")


func damage(id: int, amount: float, origin: Variant = null) -> float:
	return float(request({"op":"damage", "id":id, "amount":amount, "from":plane(origin) if origin != null else null}).get("health", 0.0))


func features(sites: Array) -> void:
	request({"op":"features", "sites":sites})


func step(dt: float, inputs := {}) -> Array:
	var frame := inputs.duplicate()
	frame.dt = dt
	return deliver(request({"op":"step", "frame":frame}))


## Like step(), on a worker thread. Collect the rows with finish() on a later tick.
## Leave the inputs alone until then.
func begin(dt: float, inputs := {}) -> void:
	var frame := inputs.duplicate()
	frame.dt = dt
	kernel.begin_step(frame)


func finish() -> Array:
	var result := kernel.finish_step()
	if result.has("error"):
		push_error("Fauna: " + result.error)
	return deliver(result)


func deliver(result: Dictionary) -> Array:
	for data: Dictionary in result.get("events", []):
		event.emit(data)
	return result.get("agents", [])
