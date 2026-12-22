extends SceneTree
## The editor retains the original comments. The public .ron field is canonical.
var failures := 0
var kernel := FaunaKernel.new()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		printerr("FAIL ", message)


func validate(source: String) -> Dictionary:
	return kernel.dispatch({"op":"load", "validate_only":true, "text":source})


func _init() -> void:
	for species in ["rabbit", "bird", "human", "boar", "deer"]:
		var file := FileAccess.get_file_as_string("res://kernel/assets/%s.noetic.ron" % species)
		var result := validate(file)
		check(not result.has("error") and validate(result.ron).get("ron") == result.ron, species + " round trip")
	var rabbit := FileAccess.get_file_as_string("res://kernel/assets/rabbit.noetic.ron")
	var prototype := rabbit.left(rabbit.find("stages:")) + """
		brain: Brain(
			reaction: [Freeze(secs: 2.0), Flee(to: Burrow), Flee(to: Away)],
	""" + rabbit.substr(rabbit.find("choose: ChooseSpec"))
	prototype = prototype.replace("schema_version: 1,", "")
	var migrated := validate(prototype)
	check(not migrated.has("error"), "schema 0 migration")
	if not migrated.has("error"):
		var branch: Dictionary = migrated.brain.threat
		check(branch.first == [["freeze",100]], "first node")
		check(branch.reactions.freeze.next == [["flee",100]], "first link")
		check(branch.reactions.flee.next == [["flee_2",100]], "repeated node")
		check(branch.reactions.flee_2.next.is_empty(), "end")
		check(validate(migrated.ron).get("ron") == migrated.ron, "migration is idempotent")
	check(validate(rabbit.replace("schema_version: 1", "schema_version: 2")).has("error"), "future schema")
	check(validate(rabbit.replace("next: []", 'next: [("flee", 100)]')).has("error"), "cycle")
	var adjusted := validate(rabbit.replace('("freeze", 60)', '("freeze", 40)').replace("speed: 2.4", "speed: 100"))
	check(adjusted.get("warnings", []).size() == 2 and adjusted.brain.threat.first == [["freeze",50],["flee",50]], "recoverable warnings")
	print("schema failures: ", failures)
	quit(failures)
