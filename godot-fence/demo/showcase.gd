extends Node3D

const LABELS := ["Travessas", "Curral", "Cruzetas", "Paliçada", "Tábua corrida",
	"Treliça", "Estacas", "Vime", "Corda", "Portão"]
@onready var camera := $Camera3D
@onready var lines := $Samples.get_children()
@onready var title := $Overlay/Title
var index := -1
var zoom := 1.0
var yaw := 0.0
var pitch := 0.0
var dragging := false


func _ready() -> void:
	select(-1)


func select(next: int) -> void:
	index = next
	for i in lines.size():
		lines[i].visible = next < 0 or next == i
	zoom = 1.0
	yaw = 0.16 if next < 0 else -0.32
	pitch = 0.61 if next < 0 else 0.26
	title.text = "Cercas de Vael" if next < 0 else LABELS[next]
	frame()


func frame() -> void:
	var target := Vector3(0,0.45,0.85)
	var distance := 22.0
	if index >= 0:
		var fence: Path3D = lines[index]
		target = fence.position + fence.curve.get_point_position(1)*0.5 + Vector3.UP*0.65
		distance = 6.1 if index != 9 else 4.7
	camera.position = target + Vector3(0,sin(pitch),cos(pitch)).rotated(Vector3.UP,yaw)*distance*zoom
	camera.look_at(target)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_ESCAPE, KEY_HOME: select(-1)
			KEY_RIGHT: select((index + 1) % 10)
			KEY_LEFT: select(9 if index < 1 else index - 1)
			KEY_SPACE:
				var gate: Node = lines[9]
				gate.swing(0 if gate.open_degrees > 50 else 102)
			_:
				if event.keycode >= KEY_0 and event.keycode <= KEY_9:
					select((event.keycode - KEY_1 + 10) % 10)
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			dragging = event.pressed
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			zoom = clampf(zoom * (0.9 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.1),0.4,1.5)
			frame()
	if event is InputEventMouseMotion and dragging:
		yaw -= event.relative.x * .006
		pitch = clampf(pitch + event.relative.y * .006, .04, 1.50)
		frame()
