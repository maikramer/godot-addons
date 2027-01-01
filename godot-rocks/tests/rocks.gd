extends SceneTree
## Runs both in this project and in an empty host containing only the installed addon.

const Rock := preload("res://addons/godot_rocks/rock.gd")
var failures := 0
var checks := 0


func _initialize() -> void:
	run.call_deferred()


func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", label)


func run() -> void:
	if FileAccess.file_exists("res://addons/godot_rocks/rocks.gdextension"):
		check(ClassDB.class_exists("RockSculpt"), "native extension loads")
		if ClassDB.class_exists("RockSculpt"):
			var dirs: PackedVector3Array = ClassDB.class_call_static("RockSculpt", "directions", 2)
			check(dirs.size() == 162, "subdivided icosahedron")
	create_timer(45.0).timeout.connect(func() -> void: quit(99))
	var rock := Rock.new()
	var start := Time.get_ticks_msec()
	for profile: String in Rock.Outcrop.PROFILES:
		rock.profile = profile
		var previous := PackedVector3Array()
		for variant in 8:
			rock.rock_seed = variant
			var mesh := rock.generate_mesh()
			var bounds := mesh.get_aabb()
			var faces := mesh.get_faces()
			var label := "%s %d" % [profile, variant]
			check(bounds.is_finite() and bounds.position.y < 0.0 and bounds.end.y > 0.0, label + " grounded")
			check(faces.size() >= 3840 and previous != faces, label + " distinct")
			check(faces == rock.generate_mesh().get_faces(), label + " repeatable")
			previous = faces
	print("112 meshes in %d ms" % (Time.get_ticks_msec() - start))
	rock.name = "Sample"
	rock.profile = "Deposit"
	rock.rock_seed = 9
	rock.mineral = "amethyst"
	rock.fragments = true
	root.add_child(rock)
	var stone: MeshInstance3D = rock.get_node("Formation/Stone")
	var original := stone.mesh.get_faces()
	var body := rock.get_node("Formation/Body")
	check(body.get_child(0).shape.get_faces() == original, "collision follows the surface")
	var chips: MultiMeshInstance3D = rock.get_node("Formation/Talus")
	check(chips.multimesh.instance_count > 0, "chips on ground")
	check(Rock.Talus.placements(stone, func(_x, _z): return {"ground": 0, "depth": 1}).is_empty(), "no underwater chips")
	var pockets: MultiMeshInstance3D = stone.get_node("Inclusions")
	check(pockets.multimesh.instance_count > 0, "mineral anchors")
	var hit := Vector3(0.2, 0.6, 0.33)
	rock.set_damage(0.6, hit)
	check(pockets.get_instance_shader_parameter("strike").is_equal_approx(Vector4(hit.x, hit.y, hit.z, 1)), "strike on crystals")
	check(is_equal_approx(stone.get_instance_shader_parameter("lode").w, 0.6), "mining")
	rock.set_damage(0)
	check(pockets.get_instance_shader_parameter("strike") == Vector4.ZERO, "regrowth")
	rock.climate = Vector3(2, 0.75, -1)
	check(stone.get_active_material(0).get_shader_parameter("quarry_climate") == Vector3(1, 0.75, 0), "local climate")
	var scene := PackedScene.new()
	check(scene.pack(rock) == OK, "pack")
	var file := "user://rock-%d.tscn" % OS.get_process_id()
	check(ResourceSaver.save(scene, file) == OK, "save")
	rock.free()
	var loaded := ResourceLoader.load(file, "", ResourceLoader.CACHE_MODE_IGNORE) as PackedScene
	DirAccess.remove_absolute(ProjectSettings.globalize_path(file))
	var copy := loaded.instantiate()
	root.add_child(copy)
	check(copy.get_node("Formation/Stone").mesh.get_faces() == original, "same shape after reopening")
	check(copy.get_child_count(true) == 1 and copy.has_node("Formation/Stone/Inclusions"), "one regenerated formation")
	var child := Node.new()
	copy.add_child(child)
	copy.rock_seed = 10
	copy.solid = false
	copy.mineral = "none"
	await process_frame
	await process_frame
	check(copy.get_node("Formation/Stone").mesh.get_faces() != original, "editing the seed")
	check(not copy.has_node("Formation/Body") and not copy.has_node("Formation/Stone/Inclusions"), "optional physics and crystals")
	check(copy.get_child_count(true) == 2 and child.get_parent() == copy, "preserve custom children")
	copy.free()
	print("rocks: %d checks, %d failures" % [checks, failures])
	quit(failures)
