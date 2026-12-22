@tool
extends Window
## Inspect a Vael-style species table, or read an opt-in local debug session.
const TABLE := "res://data/content/wildlife.json"
var filename := TABLE
var budget := SpinBox.new()
var status := Label.new()
var listing := Tree.new()
var http := HTTPRequest.new()
var timer := Timer.new()
var live := CheckButton.new()
var raw := ""
var url := "http://127.0.0.1:15702/"


func _ready() -> void:
	title = "Fauna · População"
	transient = true
	exclusive = true
	close_requested.connect(hide)
	visibility_changed.connect(func():
		if not visible:
			live.button_pressed = false)
	var column := VBoxContainer.new()
	add_child(column)
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bar := HBoxContainer.new()
	column.add_child(bar)
	var validate := Button.new()
	validate.text = "Verificar espécies"
	validate.pressed.connect(load_table)
	bar.add_child(validate)
	budget.min_value = 0
	budget.max_value = 10000
	budget.step = 5
	budget.prefix = "Limite"
	budget.custom_minimum_size.x = 152
	bar.add_child(budget)
	var save := Button.new()
	save.text = "Gravar limite"
	save.pressed.connect(save_budget)
	bar.add_child(save)
	for control: Control in [validate,budget,save]:
		control.visible = FileAccess.file_exists(filename)
	live.text = "Inspecionar partida"
	live.toggled.connect(monitor)
	bar.add_child(live)
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(status)
	column.add_child(listing)
	listing.size_flags_vertical = Control.SIZE_EXPAND_FILL
	listing.hide_root = true
	listing.column_titles_visible = true
	add_child(timer)
	add_child(http)
	http.timeout = 2.0
	http.max_redirects = 0
	http.request_completed.connect(receive)
	timer.wait_time = 0.5
	timer.timeout.connect(query)
	load_table()


func columns(names: Array) -> void:
	listing.clear()
	listing.columns = names.size()
	listing.create_item()
	for i in names.size():
		listing.set_column_title(i,names[i])


func show_row(fields: Array) -> void:
	var item := listing.create_item(listing.get_root())
	for i in fields.size():
		item.set_text(i,str(fields[i]))


func load_table() -> void:
	live.button_pressed = false
	columns(["Espécie","Cérebro","Grupo","Raio","PV","Validação"])
	status.text = "Inicie a partida com VAEL_NOETIC_DEBUG=1 para observar a população."
	if not FileAccess.file_exists(filename):
		return
	raw = FileAccess.get_file_as_string(filename)
	var data: Variant = JSON.parse_string(raw)
	if not data is Dictionary or not data.get("species") is Array or not data.has("budget"):
		status.text = "Tabela de espécies inválida."
		raw = ""
		return
	budget.value = data.budget
	var native := FaunaKernel.new()
	var seen := {}
	var failures := 0
	for row in data.species:
		if not row is Dictionary or not row.has_all(["id","brain","home","model","diet"]) or not row.home is Dictionary:
			failures += 1
			continue
		var file := filename.get_base_dir().path_join(row.brain).simplify_path()
		var info := {}
		if file.begins_with(filename.get_base_dir()+"/") and FileAccess.file_exists(file):
			info = native.dispatch({"op":"load","text":FileAccess.get_file_as_string(file),"diet":row.diet,"validate_only":true})
		var group: Array = row.home.get("group",[])
		var valid: bool = info.get("species")==row.id and not seen.has(row.id) and group.size()==2 and group[0]>=1 and group[0]<=group[1] and row.home.get("radius",0)>0
		seen[row.id] = true
		failures += int(not valid)
		show_row([row.id,row.brain.get_file(),group,row.home.get("radius",0),info.get("max_health","—"),"OK" if valid else info.get("error","Incompatível")])
	status.text = "%d espécies · %d erros" % [seen.size(),failures]
	if failures:
		raw = ""


func save_budget() -> void:
	if not raw or FileAccess.get_file_as_string(filename)!=raw:
		status.text = "Volte a verificar a tabela antes de gravar."
		return
	var spans := RegEx.create_from_string('"budget"\\s*:\\s*([0-9]+)').search_all(raw)
	if spans.size()!=1:
		status.text = "Não foi possível identificar o limite."
		return
	var span: RegExMatch = spans[0]
	var patch := raw.left(span.get_start(1))+str(int(budget.value))+raw.substr(span.get_end(1))
	var out := FileAccess.open(filename+".fauna.tmp",FileAccess.WRITE)
	if not out or not out.store_string(patch):
		status.text = "Erro ao gravar o ficheiro temporário."
		return
	out.close()
	if DirAccess.rename_absolute(filename+".fauna.tmp",filename)!=OK:
		status.text = "Erro ao substituir a tabela."
		return
	raw = patch
	status.text = "Limite gravado. Reinicie a partida."


func monitor(active: bool) -> void:
	timer.stop()
	http.cancel_request()
	if active:
		columns(["ID","Espécie","Atividade","PV","Fome","Medo","Papel"])
		timer.start()
		query()
	else:
		load_table()


func query() -> void:
	if http.get_http_client_status()==HTTPClient.STATUS_DISCONNECTED:
		var body := JSON.stringify({"id":1,"jsonrpc":"2.0","method":"fauna.snapshot"})
		http.request(url,["Content-Type: application/json"],HTTPClient.METHOD_POST,body)


func receive(_result: int, code: int, _headers: PackedStringArray, data: PackedByteArray) -> void:
	if not live.button_pressed:
		return
	var reply: Variant = JSON.parse_string(data.get_string_from_utf8()) if code==200 else null
	if not reply is Dictionary or not reply.get("result") is Array:
		status.text = "Sem ligação. Inicie o jogo com VAEL_NOETIC_DEBUG=1."
		return
	listing.clear()
	listing.create_item()
	for row: Dictionary in reply.result:
		show_row([int(row.id),row.kind,row.doing,roundi(row.health),roundi(row.hunger),roundi(row.fear),row.role])
	status.text = "%d animais · 127.0.0.1" % reply.result.size()
