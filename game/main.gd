extends Node3D
# Builds Colombo from data/colombo.json at start-up.

const CHUNK := 250.0
const HOMES := ["cream", "white", "peach", "blue"]
const TOWERS := ["glass_blue", "glass_teal", "glass_dark"]

var chunks := {}  # [material name, chunk] -> SurfaceTool
var materials := {}
var solids := {}  # chunk -> collision triangles
var data := {}
var tower_at := Vector3.ZERO


func _ready() -> void:
	data = JSON.parse_string(FileAccess.get_file_as_string("res://data/colombo.json"))
	tower_at = Vector3(data.tower[0], 0, data.tower[1])
	_make_materials()
	_make_sky()
	_make_ground()
	for b in data.buildings:
		_add_building(b)
	for r in data.roads:
		_add_road(r)
	for ring in data.water:
		_add_area("lake", ring, 0.06)
	for ring in data.parks:
		_add_area("grass", ring, 0.03)
	for s in data.sea:
		_add_sea(s)
	for line in data.coast:
		_add_shore(line)
	_commit()
	_make_tower(tower_at)
	var scenery := preload("res://scenery.gd").new()
	add_child(scenery)
	scenery.build(data)
	var player := preload("res://player.gd").new()
	player.position = Vector3(data.spawn[0], 1.0, data.spawn[1])
	add_child(player)
	add_child(preload("res://hud.gd").new(player))


func _texture(tex_name: String) -> ImageTexture:
	var img: Image = (load("res://textures/%s.png" % tex_name) as Texture2D).get_image()
	if img.is_compressed():
		img.decompress()
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _textured(tex_name: String, rough := 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = _texture(tex_name)
	m.roughness = rough
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


func _noise(as_normal: bool) -> NoiseTexture2D:
	var t := NoiseTexture2D.new()
	t.width = 256
	t.height = 256
	t.seamless = true
	t.generate_mipmaps = true
	var n := FastNoiseLite.new()
	n.frequency = 0.02
	n.fractal_octaves = 4
	t.noise = n
	t.as_normal_map = as_normal
	t.bump_strength = 6.0
	return t


func _shader(path: String, params := {}) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = load(path)
	for key in params:
		m.set_shader_parameter(key, params[key])
	return m


func _make_materials() -> void:
	for n in HOMES + TOWERS:
		var m := _textured(n, 0.25 if n in TOWERS else 0.85)
		m.emission_enabled = true
		m.emission = Color.BLACK
		m.emission_operator = BaseMaterial3D.EMISSION_OP_ADD
		m.emission_texture = _texture(n + "_lit")
		m.emission_energy_multiplier = 2.4
		materials[n] = m
	for n in ["road", "lane", "walk", "tiles", "land", "grass", "roof"]:
		materials[n] = _textured(n)
	var waves := _noise(true)
	materials["sea"] = _shader("res://water.gdshader", {"waves": waves})
	materials["lake"] = _shader("res://water.gdshader", {"waves": waves, "colour": Color(0.12, 0.24, 0.20)})
	materials["foam"] = _shader("res://foam.gdshader", {"waves": _noise(false)})


func _make_sky() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	env.sky.sky_material = _shader("res://sky.gdshader", {"clouds": _noise(false)})
	env.sky.radiance_size = Sky.RADIANCE_SIZE_64
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.52, 0.50, 0.68)
	env.ambient_light_energy = 1.2
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_depth_begin = 800.0
	env.fog_depth_end = 5000.0
	env.fog_light_color = Color(0.68, 0.50, 0.56)
	env.fog_sky_affect = 0.0
	var world := WorldEnvironment.new()
	world.environment = env
	add_child(world)
	var sun := DirectionalLight3D.new()
	add_child(sun)
	sun.look_at_from_position(Vector3.ZERO, Vector3(0.97, -0.26, -0.24))  # low sun over the sea
	sun.light_color = Color(1.0, 0.68, 0.44)
	sun.light_energy = 1.25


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
	var m: StandardMaterial3D = materials["land"].duplicate()
	m.uv1_scale = Vector3(8000.0 / 14.0, 8000.0 / 14.0, 1)
	mesh.material_override = m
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
		ua := Vector2.ZERO, ub := Vector2.ZERO, uc := Vector2.ZERO) -> void:
	var v := [a, b, c]
	var uv := [ua, ub, uc]
	var order := [0, 2, 1] if (b - a).cross(c - a).dot(n) > 0.0 else [0, 1, 2]
	for i in order:
		st.set_normal(n)
		st.set_uv(uv[i])
		st.add_vertex(v[i])


# Flat quad facing up.
func _quad(mat: String, a: Vector3, b: Vector3, c: Vector3, d: Vector3,
		ua: Vector2, ub: Vector2, uc: Vector2, ud: Vector2) -> void:
	var st := _tool(mat, a)
	_tri(st, a, b, c, Vector3.UP, ua, ub, uc)
	_tri(st, a, c, d, Vector3.UP, ua, uc, ud)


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
	if centre.distance_to(Vector2(tower_at.x, tower_at.z)) < 45.0:
		return
	var at := Vector3(centre.x, 0, centre.y)
	var pick := absi(hash(centre))
	var style: String = TOWERS[pick % TOWERS.size()] if h > 30.0 else HOMES[pick % HOMES.size()]
	var area := 0.0
	for i in pts.size():
		area += pts[i].cross(pts[(i + 1) % pts.size()])
	if absf(area) / 2.0 < 80.0 and h < 14.0:  # kiosks and sheds stay low
		h = minf(h, 3.5)
	var hip: bool = h < 10.0 and pts.size() == 4 and absf(area) / 2.0 < 500.0
	var top := h if hip else h + 0.7  # parapet on flat roofs
	var wall := _tool(style, at)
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
		var p1 := p0 + Vector3.UP * top
		var q1 := q0 + Vector3.UP * top
		var u2 := u + maxf(1.0, roundf(p.distance_to(q) / 3.0)) / 4.0
		var v := top / 12.8
		_tri(wall, p0, q0, q1, n, Vector2(u, v), Vector2(u2, v), Vector2(u2, 0))
		_tri(wall, p0, q1, p1, n, Vector2(u, v), Vector2(u2, 0), Vector2(u, 0))
		u = u2
		solids[key].append_array(PackedVector3Array([p0, q0, q1, p0, q1, p1]))
	if hip:
		var peak := Vector3(centre.x, h + minf(3.0, sqrt(absf(area) / 2.0) * 0.28), centre.y)
		var roof := _tool("tiles", at)
		for i in pts.size():
			var a := Vector3(pts[i].x, h, pts[i].y)
			var c := Vector3(pts[(i + 1) % pts.size()].x, h, pts[(i + 1) % pts.size()].y)
			var n := (c - a).cross(peak - a).normalized()
			if n.y < 0.0:
				n = -n
			var l := a.distance_to(c) / 4.0
			_tri(roof, a, c, peak, n, Vector2(0, 0), Vector2(l, 0), Vector2(l / 2.0, 1.5))
	else:
		_add_area("roof", b.p, h)


func _add_area(mat: String, ring: Array, y: float) -> void:
	var pts := _points(ring)
	var ids := Geometry2D.triangulate_polygon(pts)
	for i in range(0, ids.size(), 3):
		var p := [pts[ids[i]], pts[ids[i + 1]], pts[ids[i + 2]]]
		var a := Vector3(p[0].x, y, p[0].y)
		var b := Vector3(p[1].x, y, p[1].y)
		var c := Vector3(p[2].x, y, p[2].y)
		_tri(_tool(mat, a), a, b, c, Vector3.UP, p[0] / 8.0, p[1] / 8.0, p[2] / 8.0)


func _strip(mat: String, a: Vector3, b: Vector3, half: float, ext: float, run: float, length: float) -> void:
	var d := (b - a).normalized()
	var side := Vector3(-d.z, 0, d.x) * half
	var v0 := (run - ext) / 12.0
	var v1 := (run + length + ext) / 12.0
	a -= d * ext  # overlap to close gaps at bends
	b += d * ext
	_quad(mat, a + side, b + side, b - side, a - side,
		Vector2(1, v0), Vector2(1, v1), Vector2(0, v1), Vector2(0, v0))


func _add_road(r: Dictionary) -> void:
	var w: float = r.w
	var y := 0.14 + w * 0.004  # wider roads sit on top, avoiding flicker
	var run := 0.0
	for i in r.p.size() - 1:
		var a := Vector3(r.p[i][0], y, r.p[i][1])
		var b := Vector3(r.p[i + 1][0], y, r.p[i + 1][1])
		var length := a.distance_to(b)
		if length < 0.1:
			continue
		_strip("road" if w >= 9.0 else "lane", a, b, w / 2.0, w * 0.18, run, length)
		if w >= 7.0:
			a.y = 0.09
			b.y = 0.09
			_strip("walk", a, b, w / 2.0 + 2.4, w * 0.3, run, length)
		run += length


func _add_sea(s: Array) -> void:
	var a := Vector3(s[0], 0.05, s[1])
	var b := Vector3(s[2], 0.05, s[1])
	var c := Vector3(s[2], 0.05, s[3])
	var d := Vector3(s[0], 0.05, s[3])
	var st := _tool("sea", Vector3(s[2], 0, s[1]))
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


# Promenade on the land side of the coastline and surf on the water side.
func _add_shore(line: Array) -> void:
	var run := 0.0
	for i in line.size() - 1:
		var a := Vector3(line[i][0], 0, line[i][1])
		var b := Vector3(line[i + 1][0], 0, line[i + 1][1])
		var length := a.distance_to(b)
		if length < 0.1:
			continue
		var d := (b - a) / length
		var sea := Vector3(-d.z, 0, d.x)  # OSM coastlines keep water on the right
		var u := Vector3(0, 0.11, 0)
		_quad("walk", a + u, b + u, b - sea * 9.0 + u, a - sea * 9.0 + u,
			Vector2(0, run / 9.0), Vector2(0, (run + length) / 9.0),
			Vector2(1, (run + length) / 9.0), Vector2(1, run / 9.0))
		var f := Vector3(0, 0.22, 0)
		_quad("foam", a + sea * 4.0 + f, b + sea * 4.0 + f, b + sea * 26.0 + f, a + sea * 26.0 + f,
			Vector2(run, 0), Vector2(run + length, 0), Vector2(run + length, 1), Vector2(run, 1))
		run += length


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


func _glow(color: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.roughness = 0.4
	m.emission_enabled = true
	m.emission = color
	m.emission_energy_multiplier = energy
	return m


func _cylinder(at: Vector3, y: float, bottom: float, top: float, height: float,
		mat: Material, sides := 24) -> void:
	var mesh := MeshInstance3D.new()
	var c := CylinderMesh.new()
	c.bottom_radius = bottom
	c.top_radius = top
	c.height = height
	c.radial_segments = sides
	c.rings = 0
	mesh.mesh = c
	mesh.material_override = mat
	mesh.position = at + Vector3.UP * (y + height / 2.0)
	add_child(mesh)


# Lotus Tower, about 350 m, lit for the evening.
func _make_tower(at: Vector3) -> void:
	var white := _glow(Color(0.92, 0.88, 0.78), 0.35)
	var green := _glow(Color(0.05, 0.75, 0.38), 0.55)
	var pink := _glow(Color(0.85, 0.08, 0.55), 0.7)
	var violet := _glow(Color(0.50, 0.08, 0.70), 0.6)
	var gold := _glow(Color(1.0, 0.72, 0.22), 1.0)
	_cylinder(at, 0, 34, 32, 8, white, 40)
	_cylinder(at, 8, 38, 38, 2, gold, 40)
	_cylinder(at, 10, 18, 9, 40, green)
	_cylinder(at, 50, 9, 7, 160, green)
	for i in 8:  # ribs on the stem
		var a := TAU * i / 8.0
		_cylinder(at + Vector3(cos(a), 0, sin(a)) * 8.3, 10, 1.5, 0.7, 205, green, 6)
	_cylinder(at, 210, 7, 15, 20, green)
	_cylinder(at, 230, 13, 27, 20, violet, 12)
	_cylinder(at, 250, 27, 28, 14, pink, 12)
	_cylinder(at, 264, 28, 18, 20, pink, 12)
	_cylinder(at, 284, 18, 6, 14, violet, 12)
	_cylinder(at, 298, 8, 5, 8, gold)
	_cylinder(at, 306, 2.6, 0.3, 46, gold, 8)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var cyl := CylinderShape3D.new()
	cyl.radius = 36.0
	cyl.height = 12.0
	shape.shape = cyl
	body.position = at + Vector3.UP * 6.0
	body.add_child(shape)
	add_child(body)
