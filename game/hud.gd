extends CanvasLayer
# Touch controls: left half is a joystick, right half turns the camera.

const RADIUS := 110.0

var player: CharacterBody3D
var stick_finger := -1
var look_finger := -1
var origin := Vector2.ZERO
var pad := Control.new()
var knob := Vector2.ZERO
var drone_button: Button


func _init(p: CharacterBody3D) -> void:
	player = p


func _ready() -> void:
	pad.set_anchors_preset(Control.PRESET_FULL_RECT)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.draw.connect(_draw_stick)
	add_child(pad)
	var button := Button.new()
	button.text = "  DRONE VIEW  "
	button.add_theme_font_size_override("font_size", 28)
	button.focus_mode = Control.FOCUS_NONE
	button.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT, Control.PRESET_MODE_MINSIZE, 24)
	button.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	add_child(button)
	drone_button = button
	# OpenStreetMap requires visible credit.
	var credit := Label.new()
	credit.text = "Map data © OpenStreetMap contributors (ODbL) · openstreetmap.org/copyright"
	credit.add_theme_font_size_override("font_size", 16)
	credit.add_theme_color_override("font_outline_color", Color.BLACK)
	credit.add_theme_constant_override("outline_size", 4)
	credit.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 8)
	credit.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	credit.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(credit)


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and drone_button.get_global_rect().has_point(event.position):
			player.toggle_drone()
		elif event.pressed:
			if event.position.x < pad.size.x / 2 and stick_finger < 0:
				stick_finger = event.index
				origin = event.position
				knob = origin
			elif look_finger < 0:
				look_finger = event.index
		elif event.index == stick_finger:
			stick_finger = -1
			player.move = Vector2.ZERO
		elif event.index == look_finger:
			look_finger = -1
		pad.queue_redraw()
	elif event is InputEventScreenDrag:
		if event.index == stick_finger:
			var offset: Vector2 = (event.position - origin).limit_length(RADIUS)
			knob = origin + offset
			player.move = offset / RADIUS
			pad.queue_redraw()
		elif event.index == look_finger:
			player.look(event.relative)


func _draw_stick() -> void:
	var active := stick_finger >= 0
	var centre := origin if active else Vector2(180, pad.size.y - 170)
	pad.draw_circle(centre, RADIUS, Color(1, 1, 1, 0.18))
	pad.draw_circle(knob if active else centre, 48, Color(1, 1, 1, 0.45))
