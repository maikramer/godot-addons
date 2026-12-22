extends SceneTree
## Contract tests for the C++ kernel, without a physics world or editor.
const Rig := preload("res://addons/godot_puppet/test_rig.gd")
const Puppet := preload("res://addons/godot_puppet/puppet.gd")
var kernel := PuppetKernel.new()
var failures := 0
var checks := 0


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		printerr("FAIL ", message)
		failures += 1


func _initialize() -> void:
	run.call_deferred()


func step(actors: Array, poses: Array, data := PackedFloat32Array()) -> Dictionary:
	var request := {"op": "step", "delta": 1.0 / 60, "actors": actors, "gravity": [0, -9.81, 0]}
	return kernel.dispatch(request, poses, data).actors


func run() -> void:
	var sk := Rig.make()
	var p := Puppet.new()
	root.add_child(sk)
	sk.add_child(p)
	var description := p._description(sk)
	var poses := p._locals(sk)
	description.id = "a"
	description.names[0] = "mixamorig_Hips"
	description.names[12] = "mixamorig:RightForeArm"
	description.names[15] = "DEF-calf_l"
	check(kernel.dispatch(description, poses).get("mounted", false), "bone aliases")
	var other := poses.duplicate()
	other[0] = Transform3D(Basis(Vector3.UP, 1.35), Vector3(14, 2, -7))
	description.id = "b"
	check(kernel.dispatch(description, other).get("mounted", false), "second rig")
	var a := {"id": "a", "commands": [], "observe": true}
	var b := {"id": "b", "commands": [], "observe": true}
	var frames := step([a, b], poses + other)
	var max_difference := 0.0
	for i in frames.a.obs.size():
		max_difference = maxf(max_difference, absf(frames.a.obs[i] - frames.b.obs[i]))
	check(max_difference < 0.001, "observation is invariant to translation and yaw")
	var spec: Array = frames.b.rig.parts
	var data := PackedFloat32Array()
	for part in spec:
		data.append_array(PackedFloat32Array(part.pos))
		data.append_array(PackedFloat32Array(part.rot))
		data.append_array(PackedFloat32Array([0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 0]))
	var torso: Dictionary = spec[Puppet.Part.SPINE_UPPER]
	var q: Array = torso.rot
	var center := (
		Puppet.vector(torso.pos) + Quaternion(q[0], q[1], q[2], q[3]) * Puppet.vector(torso.center)
	)
	var strike := {
		"op": "impulse",
		"part": Puppet.Part.SPINE_UPPER,
		"impulse": [0, 2, 0],
		"point": [center.x + 1, center.y, center.z]
	}
	var second := {"op": "impulse", "part": Puppet.Part.SPINE_UPPER, "impulse": [1, 0, 0]}
	b.commands = [strike, second, {"op": "look", "point": [0, 0, 0], "duration": NAN}]
	b.body_offset = 0
	a.body_offset = data.size()
	data.append_array(
		PackedFloat32Array([0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1, 1])
	)
	data.append_array(PackedFloat32Array([0, 0, 0, 0, 1, 0, NAN, 0]))
	frames = step([a, b], poses + other, data)
	check(frames.a.has("error") and not frames.b.has("error"), "invalid contact isolated")
	var act: Array = frames.b.actuation[Puppet.Part.SPINE_UPPER]
	check(Puppet.vector(act[2]).is_equal_approx(Vector3(1, 2, 0)), "accumulated impulses")
	check(Puppet.vector(act[3]).is_equal_approx(Vector3(0, 0, 2)), "torque about world CoM")
	check(frames.b.gaze == null, "reject invalid gaze")
	var residual := []
	for i in 16:
		residual.append([0.0, 0.0, 0.0])
	residual[Puppet.Part.HEAD] = [0.0, 0.3, 0.0]
	b.commands = [
		{"op": "action", "residual": residual, "stiffness": [0.8, 1, 1, 1, 1], "priority": 50}
	]
	frames = step([b], other, data)
	var target: Array = frames.b.drive[Puppet.Part.HEAD]
	check(is_equal_approx(target[1], sin(0.15)) and is_equal_approx(target[4], 0.8), "policy drive")
	b.commands = [{"op": "stop", "name": "policy"}]
	frames = step([b], other, data)
	check(is_zero_approx(frames.b.drive[Puppet.Part.HEAD][1]), "restore joint after policy")
	description.id = "a"
	check(kernel.dispatch(description, poses).get("mounted", false), "remount after bad contact")
	a.body_offset = data.size() - 6
	check(step([a], poses, data).a.has("error"), "truncated sample")
	description.config.total_mass = -1
	check(kernel.dispatch(description, poses).has("error"), "invalid profile")
	description.config.total_mass = 70
	description.parents[0] = 14
	check(kernel.dispatch(description, poses).has("error"), "cyclic skeleton")
	sk.free()
	print("Kernel Puppet: %d checks / %d failures" % [checks, failures])
	quit(1 if failures else 0)
