@tool
extends GraphEdit
## Edit only a single list of edges. Preserve the rest of the author's RON verbatim.
signal changed(buffer: String)
signal notice(message: String)
var text := ""
var names: Array = []
var branch := {}
var reader := FaunaKernel.new()


func _ready() -> void:
	right_disconnects = true
	connection_request.connect(func(a, _p, b, _q): link(a, b, true))
	disconnection_request.connect(func(a, _p, b, _q): link(a, b, false))


func edges(data: Dictionary, index: int) -> Array:
	if index == 0:
		return data.first
	return data.reactions[names[index]].get("next", [])


func load_graph(buffer: String, threat: Dictionary) -> void:
	clear_connections()
	for child in get_children():
		if child is GraphNode:
			remove_child(child)
			child.queue_free()
	text = buffer
	branch = threat
	names = [null] + threat.reactions.keys()
	for i in names.size():
		var node := GraphNode.new()
		node.name = "n%d" % i
		node.title = "Ameaça" if i == 0 else str(names[i])
		node.position_offset = Vector2(42 + 255 * (i % 3), 52 + 180 * floori(i / 3.0))
		add_child(node)
		var label := Label.new()
		node.add_child(label)
		node.set_slot(0, i != 0, 0, Color.SKY_BLUE, true, 0, Color.WHEAT)
	refresh()


func refresh() -> void:
	clear_connections()
	for i in names.size():
		var label: Label = get_node("n%d" % i).get_child(0)
		label.text = "Primeira reação" if i == 0 else str(branch.reactions[names[i]]["do"])
		for pair: Array in edges(branch, i):
			label.text += "\n%s   %d%%" % [pair[0], pair[1]]
			var target := names.find(pair[0])
			if target > 0:
				connect_node("n%d" % i, 0, "n%d" % target, 0)


func link(start: StringName, end: StringName, add: bool) -> void:
	var i := int(str(start).substr(1))
	var j := int(str(end).substr(1))
	if j == 0 or i == j:
		return
	var updated := branch.duplicate(true)
	var links := edges(updated, i)
	var existing := links.find_custom(func(pair): return pair[0] == names[j])
	if add == (existing >= 0):
		return
	if add:
		links.append([names[j], 100.0 / maxf(1, links.size())])
	else:
		links.remove_at(existing)
	if (i == 0 and links.is_empty()) or links.size() > 100:
		notice.emit("A ameaça precisa de uma reação inicial. Cada lista admite até 100 ligações.")
		return
	var total := 0.0
	for pair: Array in links:
		total += pair[1]
	var remaining := 100
	var entries := PackedStringArray()
	for k in links.size():
		var pair: Array = links[k]
		var old := float(pair[1])
		var weight := roundi(remaining * old / total) if total > 0 else remaining
		pair[1] = clampi(weight, 1, remaining - (links.size() - k - 1))
		total -= old
		remaining -= pair[1]
		pair[1] = float(pair[1])
		entries.append("(%s, %d)" % [JSON.stringify(pair[0]), pair[1]])
	# Only patch unambiguous simple lists. The C++ parser independently checks semantics.
	var prefix := r"\bthreat\s*:\s*ThreatBranch\s*\(\s*first"
	if i > 0:
		if not str(names[i]).is_valid_identifier():
			notice.emit("Edite este identificador no texto.")
			return
		prefix = '"%s"' % names[i] + r"\s*:\s*ReactionNode\s*\([^\[\]{}]*?\bnext"
	var spans := RegEx.create_from_string(prefix + r"\s*:\s*(\[[^\[\]/]*\])").search_all(text)
	if spans.size() != 1:
		notice.emit("Lista com comentários ou formato especial. Edite-a no texto.")
		return
	var span: RegExMatch = spans[0]
	var patch := text.left(span.get_start(1)) + "[" + ", ".join(entries) + "]" + text.substr(span.get_end(1))
	var info := reader.dispatch({"op":"load","text":patch,"validate_only":true})
	if info.has("error") or info.brain.threat != updated:
		notice.emit(info.get("error", "A alteração não corresponde ao grafo."))
		return
	text = patch
	branch = info.brain.threat
	refresh()
	changed.emit(text)
