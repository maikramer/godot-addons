@tool
extends Control
## A private Noetic world. No game scene, file or live population is modified.
const World := preload("res://addons/godot_fauna/world.gd")
var world: RefCounted
var sites := []
var individuals := {}
var player: Variant = null
var selected := 0
var paused := false
var storm := false
var accumulator := 0.0
var palette := [Color.GOLD, Color.YELLOW_GREEN, Color.SKY_BLUE, Color.SANDY_BROWN]


func reset(buffer: String) -> void:
	world = World.new()
	var info: Dictionary = world.request({"op":"load","text":buffer})
	if info.has("error"):
		world = null
		return
	player = null
	individuals.clear()
	accumulator = 0.0
	sites = [["Food",[-16,-6],4],["Water",[16,6],4],[info.shelter,[-12,9],2]]
	world.features(sites)
	for i in 3:
		var pos := Vector2(i*4-4,0)
		var id: int = world.spawn(info.species,pos,{"seed":i+1})
		individuals[id] = {"at":pos,"doing":"…","fear":0.0,"target":null}
	queue_redraw()


func scale_factor() -> float:
	return maxf(1.0, minf(size.x / 72.0, size.y / 44.0))


func place(point: Vector2) -> void:
	if selected == 0:
		player = point
	else:
		sites[selected-1][1] = World.plane(point)
		world.features(sites)
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if not world or not event is InputEventMouseButton or not event.pressed:
		return
	if event.button_index == MOUSE_BUTTON_LEFT:
		place((event.position-size*0.5) / scale_factor())
	elif event.button_index == MOUSE_BUTTON_RIGHT:
		player = null
		queue_redraw()


func _process(delta: float) -> void:
	if not world or paused or not is_visible_in_tree():
		return
	accumulator += minf(delta, 0.1)
	while accumulator >= 0.05:
		advance()
		accumulator -= 0.05
		queue_redraw()


func advance() -> void:
	var bodies := []
	for id in individuals:
		bodies.append([id,World.plane(individuals[id].at),false,false])
	var players := [] if player == null else [[World.plane(player),5.0]]
	for row: Dictionary in world.step(0.05, {"bodies":bodies,"players":players,"storm":storm,"seconds_per_hour":10.0}):
		var person: Dictionary = individuals[int(row.id)]
		person.doing = row.anim if row.activity == "react" else row.activity
		person.fear = row.fear
		person.target = row.target
		if row.target != null:
			person.at = person.at.move_toward(Vector2(row.target[0], row.target[1]),row.speed*0.05)


func _draw() -> void:
	if not world:
		return
	var unit := scale_factor()
	var center := size*0.5
	draw_rect(Rect2(Vector2.ZERO, size), Color("#172932") if storm else Color("#192f29"))
	for i in range(-8,9):
		var offset := unit * i * 5.0
		draw_line(Vector2(center.x+offset,0),Vector2(center.x+offset,size.y),Color(1,1,1,0.06))
		draw_line(Vector2(0,center.y+offset),Vector2(size.x,center.y+offset),Color(1,1,1,0.06))
	for i in sites.size():
		var site: Array = sites[i]
		var at := center + unit * Vector2(site[1][0],site[1][1])
		var color: Color = palette[i+1]
		draw_circle(at,unit*site[2],Color(color,0.2))
		draw_circle(at,unit*site[2],color,false,1.5,true)
		draw_string(ThemeDB.fallback_font,at+Vector2(-21,4),site[0],HORIZONTAL_ALIGNMENT_LEFT,-1,13,color)
	if player != null:
		draw_circle(center + unit*player,7,palette[0])
	var y := 20
	for id in individuals:
		var person: Dictionary = individuals[id]
		var point: Vector2 = center + unit * person.at
		if person.target != null:
			var target := center + unit * Vector2(person.target[0],person.target[1])
			draw_dashed_line(point,target,Color(1,1,1,0.42))
		draw_circle(point,5,Color.WHITE)
		draw_string(ThemeDB.fallback_font,point+Vector2(6,-4),str(id))
		draw_string(ThemeDB.fallback_font,Vector2(12,y),"%d   %s   ·   medo %.0f" % [id,person.doing,person.fear],HORIZONTAL_ALIGNMENT_LEFT,-1,14)
		y += 20
