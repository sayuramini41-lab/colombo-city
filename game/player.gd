extends CharacterBody3D
# Third-person walker. The HUD sets `move` and calls `look`.

const WALK := 5.0
const RUN := 16.0

var move := Vector2.ZERO
var yaw := 0.0
var pitch := -0.2
var cam := Camera3D.new()
var drone := Camera3D.new()
var drone_angle := 0.6
var pivot := Node3D.new()
var avatar := Node3D.new()


func _ready() -> void:
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.4
	capsule.height = 1.8
	shape.shape = capsule
	shape.position.y = 0.9
	add_child(shape)
	add_child(avatar)
	_part(0.55, 0.75, 0.3, 1.1, Color(0.85, 0.2, 0.2))    # shirt
	_part(0.4, 0.72, 0.25, 0.36, Color(0.1, 0.12, 0.25))  # legs
	_part(0.3, 0.3, 0.3, 1.65, Color(0.55, 0.38, 0.28))   # head
	pivot.position.y = 1.7
	add_child(pivot)
	var arm := SpringArm3D.new()
	arm.spring_length = 7.0
	arm.margin = 0.3
	arm.add_excluded_object(get_rid())
	pivot.add_child(arm)
	cam.near = 0.5  # better depth precision, stops distant water flickering
	cam.far = 3000.0
	cam.fov = 70.0
	arm.add_child(cam)
	drone.near = 2.0
	drone.far = 7000.0
	drone.fov = 55.0
	drone.top_level = true
	add_child(drone)
	cam.make_current()
	look(Vector2.ZERO)


func _part(w: float, h: float, d: float, y: float, color: Color) -> void:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(w, h, d)
	mesh.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mesh.material_override = mat
	mesh.position.y = y
	avatar.add_child(mesh)


func toggle_drone() -> void:
	if drone.current:
		cam.make_current()
	else:
		drone.make_current()


# Slow aerial circle round the city centre; drag to turn.
func _process(delta: float) -> void:
	if not drone.current:
		return
	drone_angle += delta * 0.03
	var target := Vector3(0, 40, 0)
	drone.position = target + Vector3(sin(drone_angle) * 1100.0, 330.0, cos(drone_angle) * 1100.0)
	drone.look_at(target)


func look(delta: Vector2) -> void:
	if drone.current:
		drone_angle -= delta.x * 0.004
		return
	yaw -= delta.x * 0.006
	pitch = clampf(pitch - delta.y * 0.005, -1.2, 0.8)
	pivot.rotation = Vector3(pitch, yaw, 0)


func _physics_process(delta: float) -> void:
	var input := move
	if input == Vector2.ZERO:  # keyboard, for testing on a computer
		input = Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	var dir := Vector3(input.x, 0, input.y).rotated(Vector3.UP, yaw)
	# A small push walks, a full push runs.
	var speed := RUN if input.length() > 0.95 else WALK
	velocity.x = dir.x * speed
	velocity.z = dir.z * speed
	velocity.y = 0.0 if is_on_floor() else velocity.y - 20.0 * delta
	if dir.length() > 0.1:
		avatar.rotation.y = lerp_angle(avatar.rotation.y, atan2(-dir.x, -dir.z), 10.0 * delta)
	move_and_slide()
