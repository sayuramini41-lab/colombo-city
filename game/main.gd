extends Node3D
# Builds Colombo from data/colombo.json at start-up.

const CHUNK := 250.0
const WALL_COLORS := [
	Color(0.93, 0.89, 0.80), Color(0.85, 0.72, 0.58), Color(0.78, 0.82, 0.86),
	Color(0.95, 0.95, 0.92), Color(0.72, 0.45, 0.35), Color(0.62, 0.70, 0.72),
]

var chunks := {}  # [material name, chunk] -> SurfaceTool
var materials := {}
var solids := {}  # chunk -> collision triangles
var data := {}


func _ready() -> void:
	data = JSON.parse_string(FileAccess.get_file_as_string("res://data/colombo.json"))
	_make_materials()
	_make_sky()
	_make_ground()
	for b in data.buildings:
		_add_building(b)
	for r in data.roads:
		_add_road(r)
	for ring in data.water:
		_add_area("water", ring, 0.06)
	for ring in data.parks:
		_add_area("grass", ring, 0.03)
	for s in data.sea:
		_add_sea(s)
	_commit()
	_make_tower(Vector3(data.tower[0], 0, data.tower[1]))
	var player := preload("res://player.gd").new()
	player.position = Vector3(data.spawn[0], 1.0, data.spawn[1])
	add_child(player)
	add_child(preload("res://hud.gd").new(player))


func _material(color: Color, rough := 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = rough
	return m


func _make_materials() -> void:
	# One window tile (3 m wide, 3.2 m tall), tinted per building by vertex colour.
	var img := Image.create(32, 32, false, Image.FORMAT_RGB8)
	img.fill(Color.WHITE)
	img.fill_rect(Rect2i(7, 8, 18, 17), Color(0.22, 0.30, 0.40))
	img.fill_rect(Rect2i(15, 8, 2, 17), Color(0.8, 0.8, 0.8))
	img.fill_rect(Rect2i(0, 29, 32, 3), Color(0.75, 0.75, 0.75))
	img.generate_mipmaps()
	var wall := _material(Color.WHITE)
	wall.albedo_texture = ImageTexture.create_from_image(img)
	wall.vertex_color_use_as_albedo = true
	materials = {
		"wall": wall,
		"roof": _material(Color(0.52, 0.40, 0.36)),
		"road": _material(Color(0.20, 0.20, 0.22)),
		"water": _material(Color(0.07, 0.30, 0.42), 0.15),
		"grass": _material(Color(0.28, 0.48, 0.20)),
	}


func _make_sky() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.25, 0.50, 0.85)
	sky_mat.sky_horizon_color = Color(0.75, 0.84, 0.92)
	sky_mat.ground_horizon_color = Color(0.75, 0.84, 0.92)
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = sky_mat
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_energy = 0.8
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 400.0
	env.fog_depth_end = 3500.0
	env.fog_light_color = Color(0.75, 0.84, 0.92)
	env.fog_sky_affect = 0.0
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48, -55, 0)
	sun.light_energy = 1.0
	add_child(sun)


func _make_ground() -> void:
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	body.add_child(shape)
	add_child(body)
	var mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(8000, 8000)
	mesh.mesh = plane
	mesh.position.y = -0.15
	mesh.material_override = _material(Color(0.62, 0.58, 0.50))
	add_child(mesh)


func _tool(mat: String, at: Vector3) -> SurfaceTool:
	var key := [mat, Vector2i(floori(at.x / CHUNK), floori(at.z / CHUNK))]
	if not chunks.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		chunks[key] = st
	return chunks[key]


# Adds a triangle facing the side that `n` points to (Godot front faces are clockwise).
func _tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, n: Vector3,
		color := Color.WHITE, ua := Vector2.ZERO, ub := Vector2.ZERO, uc := Vector2.ZERO) -> void:
	var v := [a, b, c]
	var uv := [ua, ub, uc]
	var order := [0, 2, 1] if (b - a).cross(c - a).dot(n) > 0.0 else [0, 1, 2]
	for i in order:
		st.set_normal(n)
		st.set_color(color)
		st.set_uv(uv[i])
		st.add_vertex(v[i])


func _points(ring: Array) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for p in ring:
		pts.append(Vector2(p[0], p[1]))
	return pts


func _add_building(b: Dictionary) -> void:
	var pts := _points(b.p)
	var h: float = b.h
	var centre := Vector2.ZERO
	for p in pts:
		centre += p / pts.size()
	# Leave room for the hand-made Lotus Tower.
	if centre.distance_to(Vector2(data.tower[0], data.tower[1])) < 40.0:
		return
	var at := Vector3(centre.x, 0, centre.y)
	var color: Color = WALL_COLORS[absi(hash(centre)) % WALL_COLORS.size()]
	var area := 0.0
	for i in pts.size():
		area += pts[i].cross(pts[(i + 1) % pts.size()])
	var wall := _tool("wall", at)
	var key := Vector2i(floori(at.x / CHUNK), floori(at.z / CHUNK))
	if not solids.has(key):
		solids[key] = PackedVector3Array()
	var u := 0.0
	for i in pts.size():
		var p := pts[i]
		var q := pts[(i + 1) % pts.size()]
		var d := (q - p).normalized()
		var out := Vector2(d.y, -d.x) * signf(area)
		var n := Vector3(out.x, 0, out.y)
		var p0 := Vector3(p.x, 0, p.y)
		var q0 := Vector3(q.x, 0, q.y)
		var p1 := p0 + Vector3.UP * h
		var q1 := q0 + Vector3.UP * h
		var u2 := u + maxf(1.0, roundf(p.distance_to(q) / 3.0))
		var top := h / 3.2
		_tri(wall, p0, q0, q1, n, color, Vector2(u, top), Vector2(u2, top), Vector2(u2, 0))
		_tri(wall, p0, q1, p1, n, color, Vector2(u, top), Vector2(u2, 0), Vector2(u, 0))
		u = u2
		solids[key].append_array(PackedVector3Array([p0, q0, q1, p0, q1, p1]))
	_add_area("roof", b.p, h)


func _add_area(mat: String, ring: Array, y: float) -> void:
	var pts := _points(ring)
	var ids := Geometry2D.triangulate_polygon(pts)
	for i in range(0, ids.size(), 3):
		var a := Vector3(pts[ids[i]].x, y, pts[ids[i]].y)
		var b := Vector3(pts[ids[i + 1]].x, y, pts[ids[i + 1]].y)
		var c := Vector3(pts[ids[i + 2]].x, y, pts[ids[i + 2]].y)
		_tri(_tool(mat, a), a, b, c, Vector3.UP)


func _add_road(r: Dictionary) -> void:
	var half: float = r.w / 2.0
	var y: float = 0.08 + r.w * 0.002  # wider roads sit on top, avoiding flicker
	for i in r.p.size() - 1:
		var a := Vector3(r.p[i][0], y, r.p[i][1])
		var b := Vector3(r.p[i + 1][0], y, r.p[i + 1][1])
		var d := (b - a).normalized()
		var side := Vector3(-d.z, 0, d.x) * half
		a -= d * half * 0.6  # overlap to close gaps at bends
		b += d * half * 0.6
		var st := _tool("road", a)
		_tri(st, a + side, b + side, b - side, Vector3.UP)
		_tri(st, a + side, b - side, a - side, Vector3.UP)


func _add_sea(s: Array) -> void:
	var a := Vector3(s[0], 0.05, s[1])
	var b := Vector3(s[2], 0.05, s[1])
	var c := Vector3(s[2], 0.05, s[3])
	var d := Vector3(s[0], 0.05, s[3])
	var st := _tool("water", a)
	_tri(st, a, b, c, Vector3.UP)
	_tri(st, a, c, d, Vector3.UP)
	# Invisible wall so the player cannot walk into the sea.
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(s[2] - s[0], 6.0, s[3] - s[1])
	shape.shape = box
	body.position = Vector3((s[0] + s[2]) / 2.0, 3.0, (s[1] + s[3]) / 2.0)
	body.add_child(shape)
	add_child(body)


func _commit() -> void:
	for key in chunks:
		var mesh := MeshInstance3D.new()
		mesh.mesh = chunks[key].commit()
		mesh.material_override = materials[key[0]]
		add_child(mesh)
	for key in solids:
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var concave := ConcavePolygonShape3D.new()
		concave.backface_collision = true
		concave.set_faces(solids[key])
		shape.shape = concave
		body.add_child(shape)
		add_child(body)


func _cylinder(at: Vector3, bottom: float, top: float, height: float, color: Color) -> void:
	var mesh := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.bottom_radius = bottom
	c.top_radius = top
	c.height = height
	c.radial_segments = 24
	mesh.mesh = c
	mesh.material_override = _material(color, 0.5)
	mesh.position = at + Vector3.UP * height / 2.0
	add_child(mesh)


# Simplified Lotus Tower, about 350 m tall.
func _make_tower(at: Vector3) -> void:
	var green := Color(0.18, 0.55, 0.40)
	var purple := Color(0.62, 0.25, 0.68)
	_cylinder(at, 30, 26, 12, Color(0.85, 0.83, 0.78))
	_cylinder(at + Vector3.UP * 12, 14, 7, 218, green)
	_cylinder(at + Vector3.UP * 230, 8, 26, 24, purple)
	_cylinder(at + Vector3.UP * 254, 26, 20, 22, purple)
	_cylinder(at + Vector3.UP * 276, 20, 3, 24, Color(0.75, 0.35, 0.75))
	_cylinder(at + Vector3.UP * 300, 2, 0.4, 50, Color(0.8, 0.8, 0.82))
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 30.0
	cyl.height = 12.0
	shape.shape = cyl
	body.position = at + Vector3.UP * 6.0
	body.add_child(shape)
	add_child(body)
