# PROTOTYPE: natural rock for upright faces, used for the map's own cliffs and for
# the near side of the ravine around the map (world_surroundings.gd).
#
# Presentation only. Terrain geometry, collision, anchors, edges and clicks stay as
# they are; the cliffs get another picture.
#
# A wall is a sheet hung between neighbouring columns. Each column stands on one
# point of the terrain lattice and is pushed sideways by noise in space, so that
# walls sharing a column always meet and no pattern repeats along them. Along the
# map's cliffs the rim steps back into the upper tile and the foot comes out over
# the lower one, both by at most ZONE. Close to where cliffs meet, end or reach the
# map's outline, and on low steps, the push fades out, so joints stay closed.
extends RefCounted

const TerrainCliffWallMaterial = preload("res://presentation/terrain_cliff_wall_material.gd")
const ROCK_SHADER = preload("res://presentation/rock_face.gdshader")

# The distance between opposite sides of a hex is sqrt(3); 3 % of that.
const ZONE := 0.03 * 1.7320508
const ROW_HEIGHT := 0.085
const FADE_POINTS := 4  # lattice points from a joint to full shape
const LOW_STEP := 0.25  # cliffs lower than this are shaped less
const RIM_CHIP := 0.02  # how far the rim may sink at most

var _blocks := FastNoiseLite.new()
var _cracks := FastNoiseLite.new()
var _grain := FastNoiseLite.new()


func _init() -> void:
	# Blocks: one value per irregular cell, so the face breaks into planes.
	_blocks.seed = 17
	_blocks.noise_type = FastNoiseLite.TYPE_CELLULAR
	_blocks.cellular_return_type = FastNoiseLite.RETURN_CELL_VALUE
	_blocks.cellular_jitter = 1.0
	_blocks.fractal_type = FastNoiseLite.FRACTAL_NONE
	_blocks.frequency = 1.0
	_blocks.domain_warp_enabled = true
	_blocks.domain_warp_amplitude = 0.45
	_blocks.domain_warp_frequency = 0.9
	_cracks.seed = 29
	_cracks.frequency = 1.3
	_cracks.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_cracks.fractal_octaves = 2
	_grain.seed = 41
	_grain.frequency = 0.9
	_grain.fractal_octaves = 3


# -1..1: how far out the rock stands at a point. `size` is the scale of the blocks.
func relief(p: Vector3, size: float) -> float:
	var q := Vector3(p.x, p.y * 0.65, p.z) / size
	return clampf(0.75 * _blocks.get_noise_3dv(q * 1.25) + 0.5 * _grain.get_noise_3dv(q) + 0.4 * _cracks.get_noise_3dv(q), -1.0, 1.0)


# --- the map's own cliffs -------------------------------------------------------


# Gives the built terrain world rocky cliffs. Returns what was made of them:
# rim positions per lattice node (for lines drawn along the rim), the foot points,
# the largest sideways push and the number of triangles.
func shape_cliffs(world, outline: Dictionary) -> Dictionary:
	var g = world.geometry
	var columns := {}  # place -> {hi, lo, out, pairs, near}
	for face in g.wall_faces:
		var nodes: PackedInt32Array = face.vertex_indices
		var n := Vector3.ZERO
		for i in range(1, nodes.size() - 1):
			n += (g.top_positions[nodes[i]] - g.top_positions[nodes[0]]).cross(g.top_positions[nodes[i + 1]] - g.top_positions[nodes[0]])
		var side := Vector2(n.x, n.z).normalized()
		var by_place := {}
		for node in nodes:
			var key := place(g.top_positions[node])
			if not by_place.has(key):
				by_place[key] = []
			by_place[key].append(node)
		var keys := by_place.keys()
		for key in keys:
			var pair: Array = by_place[key]
			pair.sort_custom(func(a, b): return g.top_positions[a].y > g.top_positions[b].y)
			if not columns.has(key):
				columns[key] = {"out": Vector2.ZERO, "pairs": {}, "near": {}, "walls": 0}
			var column: Dictionary = columns[key]
			column["pairs"][Vector2i(pair[0], pair[-1])] = true
			column["out"] += side
			column["walls"] += 1
			for other in keys:
				if other != key:
					column["near"][other] = true
	var steps := _steps_from_joints(columns, outline)
	var rim: PackedVector3Array = g.top_positions.duplicate()
	var widest := 0.0
	for key in columns:
		var column: Dictionary = columns[key]
		var out: Vector2 = column["out"] / column["walls"]
		column["fade"] = smoothstep(0.0, 1.0, float(mini(steps[key], FADE_POINTS)) / FADE_POINTS) * out.length()
		column["out"] = out.normalized()
		if column["fade"] <= 0.0:
			continue
		var pair: Vector2i = column["pairs"].keys()[0]
		var top: Vector3 = g.top_positions[pair.x]
		var moved := _cliff_point(column, top, g.top_positions[pair.y], 1.0)
		rim[pair.x] = moved
		widest = maxf(widest, Vector2(moved.x - top.x, moved.z - top.z).length())

	var sheet := Sheet.new()
	var feet := {}
	for face in g.wall_faces:
		var ends := {}
		for node in face.vertex_indices:
			ends[place(g.top_positions[node])] = true
		var keys := ends.keys()
		# Same pair of sides at both ends of this face: the nodes it names.
		var span: Array = keys.map(func(key): return _pair_of(face, g, key))
		var left := PackedVector3Array()
		var right := PackedVector3Array()
		for k in 2:
			var column: Dictionary = columns[keys[k]]
			var top: Vector3 = g.top_positions[span[k].x]
			var low: Vector3 = g.top_positions[span[k].y]
			var line := left if k == 0 else right
			# By the column alone, so the walls on both its sides share every point.
			var rows := maxi(1, ceili((top.y - low.y) / ROW_HEIGHT))
			for row in rows + 1:
				var t := float(row) / rows
				var p := _cliff_point(column, top, low, 1.0 - t)
				if t >= 1.0 and column["fade"] > 0.0:
					p.y = _ground_at(g, span[k].y, p) - 0.01
				widest = maxf(widest, Vector2(p.x - top.x, p.z - top.z).length())
				line.append(p)
			feet[line[-1]] = true
		var facing := Vector2.ZERO
		for key in keys:
			facing += columns[key]["out"]
		sheet.add(left, right, facing)
	var view := MeshInstance3D.new()
	view.name = "RockCliffs"
	view.mesh = sheet.mesh()
	world.add_child(view)
	var flat: Node3D = world.get_node_or_null("CliffWalls")
	if flat != null:
		flat.visible = false
	_move_rim(world.get_node("TopSurface"), rim)
	return {"rim": rim, "feet": feet, "widest": widest, "triangles": sheet.triangle_count(), "columns": columns.size()}


# A point of a cliff column, `up` from 0 at the foot to 1 at the rim.
func _cliff_point(column: Dictionary, top: Vector3, low: Vector3, up: float) -> Vector3:
	var p := low.lerp(top, up)
	var reach: float = column["fade"] * ZONE * clampf((top.y - low.y) / LOW_STEP, 0.0, 1.0)
	if reach <= 0.0:
		return p
	# Out at the foot, back at the rim, and free between them.
	var lean := 0.65 * (1.0 - smoothstep(0.0, 0.3, up)) - 0.6 * smoothstep(0.72, 1.0, up)
	var push := clampf(lean + 0.95 * relief(p, 0.55), -1.0, 1.0)
	if up >= 1.0:
		push = minf(push, 0.0)
		p.y -= RIM_CHIP * column["fade"] * clampf(-push, 0.0, 1.0)
	elif up <= 0.0:
		push = maxf(push, 0.0)
	var out: Vector2 = column["out"]
	return p + Vector3(out.x, 0.0, out.y) * push * reach


# The lower tile's surface, taken as flat around the node, at the place of `p`.
static func _ground_at(g, node: int, p: Vector3) -> float:
	var from: Vector3 = g.top_positions[node]
	var n: Vector3 = g.top_normals[node]
	return from.y - (n.x * (p.x - from.x) + n.z * (p.z - from.z)) / maxf(n.y, 0.3)


static func _pair_of(face, g, key: Vector2i) -> Vector2i:
	var high := -1
	var low := -1
	for node in face.vertex_indices:
		var p: Vector3 = g.top_positions[node]
		if place(p) == key:
			if high < 0 or p.y > g.top_positions[high].y:
				high = node
			if low < 0 or p.y < g.top_positions[low].y:
				low = node
	return Vector2i(high, low)


# Lattice steps along the cliffs to the nearest joint: a place where the sides of
# the cliff change, where it ends, or on the map's outline.
static func _steps_from_joints(columns: Dictionary, outline: Dictionary) -> Dictionary:
	var steps := {}
	var front: Array = []
	for key in columns:
		var column: Dictionary = columns[key]
		var pair: Vector2i = column["pairs"].keys()[0]
		if column["pairs"].size() > 1 or pair.x == pair.y or column["near"].size() != 2 or outline.has(key):
			steps[key] = 0
			front.append(key)
	var at := 0
	while at < front.size():
		var key: Vector2i = front[at]
		at += 1
		for next in columns[key]["near"]:
			if not steps.has(next):
				steps[next] = steps[key] + 1
				front.append(next)
	for key in columns:
		if not steps.has(key):
			steps[key] = FADE_POINTS
	return steps


# The drawn ground follows the rim. Its texture, normals and material are kept.
static func _move_rim(top: MeshInstance3D, rim: PackedVector3Array) -> void:
	var arrays := top.mesh.surface_get_arrays(0)
	var material := top.mesh.surface_get_material(0)
	arrays[Mesh.ARRAY_VERTEX] = rim
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, material)
	top.mesh = mesh


static func place(p: Vector3) -> Vector2i:
	return Vector2i(roundi(p.x * 500.0), roundi(p.z * 500.0))


# --- sheets ---------------------------------------------------------------------


static func create_material() -> ShaderMaterial:
	var source := TerrainCliffWallMaterial.create_material()
	var material := ShaderMaterial.new()
	material.shader = ROCK_SHADER
	for map in TerrainCliffWallMaterial.TEXTURE_PATHS:
		material.set_shader_parameter(map, source.get_shader_parameter(map))
	return material


# Triangles between columns, drawn partly as planes and partly smooth.
class Sheet:
	const PLANE_SHARE := 0.7

	var _points := PackedVector3Array()  # three per triangle
	var _faces := PackedVector3Array()  # one direction per triangle, by its area
	var _sums := {}  # point -> summed direction

	# `left` and `right` run from rim to foot and may have different numbers of
	# points. `facing` is the side the wall is seen from.
	func add(left: PackedVector3Array, right: PackedVector3Array, facing: Vector2) -> void:
		var i := 0
		var j := 0
		while i < left.size() - 1 or j < right.size() - 1:
			# Step down the side that gives the shorter cross line.
			var go_left := j >= right.size() - 1
			if i < left.size() - 1 and not go_left:
				go_left = left[i + 1].distance_squared_to(right[j]) < left[i].distance_squared_to(right[j + 1])
			if go_left:
				triangle(left[i], right[j], left[i + 1], facing)
				i += 1
			else:
				triangle(left[i], right[j], right[j + 1], facing)
				j += 1

	func triangle(a: Vector3, b: Vector3, c: Vector3, facing: Vector2) -> void:
		var n := (c - a).cross(b - a)
		if n.length_squared() < 1e-14:
			return
		if n.x * facing.x + n.z * facing.y < 0.0:
			n = -n
			_points.append_array([a, c, b])
		else:
			_points.append_array([a, b, c])
		_faces.append(n)
		for p in [a, b, c]:
			_sums[p] = _sums.get(p, Vector3.ZERO) + n

	func triangle_count() -> int:
		return _faces.size()

	func points() -> PackedVector3Array:
		return _points

	func arrays() -> Array:
		var normals := PackedVector3Array()
		var smooth := PackedColorArray()
		for i in _points.size():
			var even: Vector3 = _sums[_points[i]].normalized()
			normals.append(even.lerp(_faces[i / 3].normalized(), PLANE_SHARE).normalized())
			smooth.append(Color(even.x * 0.5 + 0.5, even.y * 0.5 + 0.5, even.z * 0.5 + 0.5))
		var out := []
		out.resize(Mesh.ARRAY_MAX)
		out[Mesh.ARRAY_VERTEX] = _points
		out[Mesh.ARRAY_NORMAL] = normals
		out[Mesh.ARRAY_COLOR] = smooth
		return out

	func mesh() -> ArrayMesh:
		var made := ArrayMesh.new()
		if not _points.is_empty():
			made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays())
			made.surface_set_material(0, create_rock())
		return made

	static func create_rock() -> ShaderMaterial:
		return load("res://presentation/world/world_rock_walls.gd").create_material()
