extends Node3D
# Sea-wall rocks, trees, street lamps and moving traffic.

const CHUNK := 300.0
const CELL := 4.0
const CARS := 220
const CAR_COLOURS := [
	Color(0.9, 0.9, 0.92), Color(0.12, 0.12, 0.14), Color(0.7, 0.08, 0.08),
	Color(0.1, 0.2, 0.55), Color(0.55, 0.57, 0.6), Color(0.95, 0.7, 0.05),
]

var rng := RandomNumberGenerator.new()
var blocked := {}  # grid cells taken by buildings, roads or water
var batches := {}  # [kind, chunk] -> transforms
var meshes := {}  # kind -> mesh
var lanes := []  # [points, lengths, total]
var cars := []  # [lane, distance, speed, side]
var car_nodes: MultiMesh
var lamp_nodes: MultiMesh


func build(data: Dictionary) -> void:
	rng.seed = 1948
	_block(data)
	_make_meshes()
	_rocks(data.coast)
	_street(data.roads)
	_parks(data.parks)
	_gardens(data)
	_commit()
	_traffic()


func _cell(x: float, z: float) -> Vector2i:
	return Vector2i(floori(x / CELL), floori(z / CELL))


func _fill(ring: Array) -> void:
	var pts := PackedVector2Array()
	for p in ring:
		pts.append(Vector2(p[0], p[1]))
	var box := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		box = box.expand(p)
	var lo := _cell(box.position.x, box.position.y)
	var hi := _cell(box.end.x, box.end.y)
	for i in range(lo.x, hi.x + 1):
		for j in range(lo.y, hi.y + 1):
			if Geometry2D.is_point_in_polygon(Vector2(i + 0.5, j + 0.5) * CELL, pts):
				blocked[Vector2i(i, j)] = true


func _block(data: Dictionary) -> void:
	for b in data.buildings:
		_fill(b.p)
	for ring in data.water:
		_fill(ring)
	for s in data.sea:
		var lo := _cell(maxf(s[0], -2000.0), s[1])
		var hi := _cell(s[2], s[3])
		for i in range(lo.x, hi.x + 1):
			for j in range(lo.y, hi.y + 1):
				blocked[Vector2i(i, j)] = true
	for r in data.roads:
		for i in r.p.size() - 1:
			var a := Vector2(r.p[i][0], r.p[i][1])
			var b := Vector2(r.p[i + 1][0], r.p[i + 1][1])
			var steps := int(a.distance_to(b) / 3.0) + 1
			var reach := int(ceil(r.w / 2.0 / CELL))
			for k in steps + 1:
				var p := a.lerp(b, float(k) / steps)
				var c := _cell(p.x, p.y)
				for dx in range(-reach, reach + 1):
					for dz in range(-reach, reach + 1):
						blocked[c + Vector2i(dx, dz)] = true


func _colour(c: Color, glow := 0.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	m.roughness = 0.9
	if glow > 0.0:
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = glow
	return m


# Merge simple shapes into one mesh; each part is [mesh, transform, material].
func _merge(parts: Array) -> ArrayMesh:
	var out := ArrayMesh.new()
	for part in parts:
		var st := SurfaceTool.new()
		st.append_from(part[0], 0, part[1])
		st.commit(out)
		out.surface_set_material(out.get_surface_count() - 1, part[2])
	return out


func _cyl(bottom: float, top: float, height: float, sides: int) -> CylinderMesh:
	var c := CylinderMesh.new()
	c.bottom_radius = bottom
	c.top_radius = top
	c.height = height
	c.radial_segments = sides
	c.rings = 0
	return c


func _ball(radius: float, height: float, sides := 7, rings := 4) -> SphereMesh:
	var s := SphereMesh.new()
	s.radius = radius
	s.height = height
	s.radial_segments = sides
	s.rings = rings
	return s


func _box(x: float, y: float, z: float) -> BoxMesh:
	var b := BoxMesh.new()
	b.size = Vector3(x, y, z)
	return b


func _at(x: float, y: float, z: float, basis := Basis.IDENTITY) -> Transform3D:
	return Transform3D(basis, Vector3(x, y, z))


func _make_meshes() -> void:
	var trunk := _colour(Color(0.32, 0.22, 0.14))
	var leaf := _colour(Color(0.13, 0.34, 0.10))
	var palm_leaf := _colour(Color(0.18, 0.42, 0.10))
	meshes["tree"] = _merge([
		[_cyl(0.3, 0.22, 3.0, 5), _at(0, 1.5, 0), trunk],
		[_ball(2.8, 3.8), _at(0, 4.3, 0), leaf],
		[_ball(1.8, 2.6), _at(1.6, 3.8, 0.7), leaf],
		[_ball(1.7, 2.4), _at(-1.3, 4.9, -0.8), leaf],
	])
	var palm := [[_cyl(0.28, 0.16, 8.0, 5), _at(0, 4.0, 0), trunk]]
	for i in 7:
		var turn := Basis(Vector3.UP, TAU * i / 7.0) * Basis(Vector3.RIGHT, 0.35)
		palm.append([_box(0.8, 0.06, 3.4), Transform3D(turn, Vector3(0, 8.0, 0) + turn * Vector3(0, 0, 1.6)), palm_leaf])
	meshes["palm"] = _merge(palm)
	meshes["lamp"] = _merge([
		[_cyl(0.12, 0.08, 6.0, 5), _at(0, 3.0, 0), _colour(Color(0.2, 0.2, 0.22))],
		[_ball(0.32, 0.5, 6, 3), _at(0, 6.1, 0), _colour(Color(1.0, 0.74, 0.35), 2.2)],
	])
	meshes["rock"] = _merge([[_ball(1.0, 1.4, 5, 2), Transform3D.IDENTITY, _colour(Color(0.20, 0.18, 0.18))]])


func _put(kind: String, t: Transform3D) -> void:
	var key := [kind, Vector2i(floori(t.origin.x / CHUNK), floori(t.origin.z / CHUNK))]
	if not batches.has(key):
		batches[key] = []
	batches[key].append(t)


func _scatter(kind: String, x: float, z: float, y := 0.0) -> void:
	var s := rng.randf_range(0.75, 1.25)
	_put(kind, Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * s), Vector3(x, y, z)))


func _rocks(coast: Array) -> void:
	for line in coast:
		for i in line.size() - 1:
			var a := Vector3(line[i][0], 0, line[i][1])
			var b := Vector3(line[i + 1][0], 0, line[i + 1][1])
			var length := a.distance_to(b)
			if length < 0.1:
				continue
			var d := (b - a) / length
			var sea := Vector3(-d.z, 0, d.x)
			var k := 0.0
			while k < length:
				for row in 2:
					var p := a + d * (k + rng.randf()) + sea * (1.0 + row * 2.2 + rng.randf())
					_scatter("rock", p.x, p.z, 0.45 - row * 0.3)
				k += 2.6


func _street(roads: Array) -> void:
	for r in roads:
		if r.w < 9.0:
			continue
		var pts := PackedVector3Array()
		var lengths := PackedFloat32Array()
		var total := 0.0
		for i in r.p.size():
			pts.append(Vector3(r.p[i][0], 0.0, r.p[i][1]))
			if i > 0:
				lengths.append(pts[i].distance_to(pts[i - 1]))
				total += lengths[i - 1]
		if total > 40.0:
			lanes.append([pts, lengths, total, r.w])
		var next := 10.0
		var run := 0.0
		var count := 0
		for i in lengths.size():
			var d := (pts[i + 1] - pts[i]).normalized()
			var side: Vector3 = Vector3(-d.z, 0, d.x) * (r.w / 2.0 + 1.6)
			while next < run + lengths[i]:
				var p: Vector3 = pts[i] + d * (next - run) + side * (1.0 if count % 2 == 0 else -1.0)
				_put("lamp", _at(p.x, 0, p.z))
				count += 1
				next += 28.0
			run += lengths[i]


func _parks(parks: Array) -> void:
	for ring in parks:
		var pts := PackedVector2Array()
		for p in ring:
			pts.append(Vector2(p[0], p[1]))
		# Keep the middle open, as on Galle Face Green; plant round the edge.
		for i in pts.size():
			var a := pts[i]
			var b := pts[(i + 1) % pts.size()]
			var k := 4.0
			while k < a.distance_to(b):
				var p := a.move_toward(b, k)
				if not blocked.has(_cell(p.x, p.y)):
					_scatter("palm" if rng.randf() < 0.5 else "tree", p.x, p.y)
				k += 13.0


# Colombo is green: fill free ground between buildings with trees, palms near the sea.
func _gardens(data: Dictionary) -> void:
	var keep_clear := []
	for ring in data.parks:
		var pts := PackedVector2Array()
		for p in ring:
			pts.append(Vector2(p[0], p[1]))
		keep_clear.append(pts)
	var tries := 0
	var placed := 0
	while placed < 4500 and tries < 18000:
		tries += 1
		var p := Vector2(rng.randf_range(-1650.0, 1650.0), rng.randf_range(-1270.0, 1270.0))
		if blocked.has(_cell(p.x, p.y)):
			continue
		if keep_clear.any(func(ring): return Geometry2D.is_point_in_polygon(p, ring)):
			continue
		_scatter("palm" if rng.randf() < 0.2 else "tree", p.x, p.y)
		placed += 1
	for line in data.coast:
		for i in line.size() - 1:
			var a := Vector2(line[i][0], line[i][1])
			var b := Vector2(line[i + 1][0], line[i + 1][1])
			var d := (b - a).normalized()
			var land := Vector2(d.y, -d.x)
			var p := (a + b) / 2.0 + land * 7.0
			if a.distance_to(b) > 8.0 and not blocked.has(_cell(p.x, p.y)):
				_put("lamp", _at(p.x, 0, p.y))


func _multi(mesh: Mesh, count: int, colours := false) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = colours
	mm.mesh = mesh
	mm.instance_count = count
	var node := MultiMeshInstance3D.new()
	node.multimesh = mm
	add_child(node)
	return mm


func _commit() -> void:
	for key in batches:
		var list: Array = batches[key]
		# Centre each batch on its chunk so distance culling works.
		var centre := Vector3((key[1].x + 0.5) * CHUNK, 0, (key[1].y + 0.5) * CHUNK)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = meshes[key[0]]
		mm.instance_count = list.size()
		for i in list.size():
			var t: Transform3D = list[i]
			t.origin -= centre
			mm.set_instance_transform(i, t)
		var node := MultiMeshInstance3D.new()
		node.multimesh = mm
		node.position = centre
		node.visibility_range_end = 1400.0 if key[0] != "rock" else 1800.0
		add_child(node)


func _traffic() -> void:
	if lanes.is_empty():
		return
	var paint := StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.roughness = 0.3
	var body := _merge([
		[_box(1.9, 0.7, 4.3), _at(0, 0.75, 0), paint],
		[_box(1.7, 0.6, 2.2), _at(0, 1.35, 0.3), paint],
	])
	var lights := _merge([
		[_box(1.5, 0.2, 0.1), _at(0, 0.75, -2.18), _colour(Color(1.0, 0.95, 0.75), 2.5)],
		[_box(1.5, 0.2, 0.1), _at(0, 0.75, 2.18), _colour(Color(1.0, 0.08, 0.05), 2.0)],
	])
	car_nodes = _multi(body, CARS, true)
	lamp_nodes = _multi(lights, CARS)
	var total := 0.0
	for lane in lanes:
		total += lane[2]
	for i in CARS:
		var pick := rng.randf() * total
		var lane: Array = lanes[0]
		for l in lanes:
			pick -= l[2]
			if pick <= 0.0:
				lane = l
				break
		cars.append([lane, rng.randf() * lane[2], rng.randf_range(7.0, 14.0), 1.0 if i % 2 == 0 else -1.0])
		car_nodes.set_instance_color(i, CAR_COLOURS[rng.randi() % CAR_COLOURS.size()])


func _process(delta: float) -> void:
	for i in cars.size():
		var car: Array = cars[i]
		var lane: Array = car[0]
		car[1] = fposmod(car[1] + car[2] * delta * car[3], lane[2])
		var left: float = car[1]
		var k := 0
		var lengths: PackedFloat32Array = lane[1]
		while k < lengths.size() - 1 and left > lengths[k]:
			left -= lengths[k]
			k += 1
		var a: Vector3 = lane[0][k]
		var b: Vector3 = lane[0][k + 1]
		var d: Vector3 = (b - a).normalized() * car[3]
		if d.length_squared() < 0.5:
			continue
		var right: Vector3 = d.cross(Vector3.UP)
		# Sri Lanka drives on the left.
		var p: Vector3 = a.move_toward(b, left) - right * (lane[3] * 0.25) + Vector3.UP * 0.2
		var t := Transform3D(Basis.looking_at(d), p)
		car_nodes.set_instance_transform(i, t)
		lamp_nodes.set_instance_transform(i, t)
