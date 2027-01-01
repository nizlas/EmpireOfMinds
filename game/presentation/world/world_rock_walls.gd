# Natural rock for upright faces, used for the map's own cliffs and for
# the near side of the ravine around the map (world_surroundings.gd).
#
# Presentation only. Terrain geometry, collision, anchors, edges and clicks stay as
# they are; the cliffs get another picture.
#
# The drawn edge is no hex line: corners are rounded and the line wanders. Ground
# near it is drawn a little shifted, at its true height, so nothing tears; the last
# bit rounds off: the ground bends down at the rim and turns to stone, and the wall goes
# on in the same curve; the foot is the same the other way round. Nothing
# is drawn more than ZONE from the tile edge it belongs to, and less in narrow
# passages between cliffs.
#
# A wall is a sheet hung between neighbouring columns. Each column stands on one
# point of the terrain lattice and is pushed sideways by noise in space, so that
# walls sharing a column always meet and no pattern repeats along them. Close to
# where cliffs meet, end or reach the map's outline, and on low steps, the push
# fades out, so joints stay closed.
extends RefCounted

const Ts08TerrainMath = preload("res://domain/world/ts08_terrain_math.gd")
const TerrainSurfaceMaterial = preload("res://presentation/terrain_surface_material.gd")
const WorldGroundOverlay = preload("res://presentation/world/world_ground_overlay.gd")
const TerrainCliffWallMaterial = preload("res://presentation/terrain_cliff_wall_material.gd")
const ROCK_SHADER = preload("res://presentation/rock_face.gdshader")

# The distance between opposite sides of a hex is sqrt(3); 8 % of that.
const ZONE := 0.08 * 1.7320508
const LINE_REACH := 0.085  # how far the edge line itself may leave the hex line
const SETBACK := 0.05  # the rim lies this far behind the line, the foot before it
const RELIEF_REACH := 0.05  # how far the rock may stand out between them
const ROUND_HEIGHT := 0.3  # of the wall's curve at the rim and at the foot
const ROUNDING_PASSES := 14
const SPACING_PASSES := 4
const PASSAGE_SHARE := 0.35  # of the shift, at the ends of a narrow passage
const END_REACH := 0.5
const SHIFT_BAND := 0.4  # ground this near the edge is drawn shifted
const BEND_BAND := 0.23  # ground this near the line bends into the rock
const UNFOLD_PASSES := 20
const BEND_POWER := 2.3
const RIM_BEND := 0.17
const FOOT_RISE := 0.1
const ROW_HEIGHT := 0.065
const FADE_POINTS := 4  # lattice points from a joint to full shape
const LOW_STEP := 0.25  # cliffs lower than this are shaped less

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


# Gives the built terrain world rocky cliffs and a natural edge line. `outline` has
# the places on the map's outline, each with its neighbours along it. Returns what
# was made: drawn positions per lattice node (for everything that hangs from them),
# the foot points, the wall pieces per tile pair (for lines drawn on them), the
# largest shift from a tile edge and the number of triangles.
func shape_cliffs(world, outline: Dictionary) -> Dictionary:
	var g = world.geometry
	var columns := {}  # place -> {hi, lo, out, pairs, near}
	for face in g.wall_faces:
		var nodes: PackedInt32Array = face.vertex_indices
		var side := _side_of(face, g)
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
	for key in columns:
		var column: Dictionary = columns[key]
		var out: Vector2 = column["out"] / column["walls"]
		column["fade"] = smoothstep(0.0, 1.0, float(mini(steps[key], FADE_POINTS)) / FADE_POINTS) * clampf(out.length() / 0.8, 0.0, 1.0)
		column["out"] = out.normalized()
	var line := _edge_line(world, columns, outline)
	for key in columns:
		line[key]["back"] = SETBACK * columns[key]["fade"] * _bend_share(line[key]["drop"])
	var ground := _shift_ground(g, columns, line)
	var drawn: PackedVector3Array = ground["positions"]
	var widest := 0.0
	for key in columns:
		var column: Dictionary = columns[key]
		column["home"] = line[key]["home"]
		column["bend"] = _bend_share(line[key]["drop"])
		column["back"] = line[key]["back"]
	for key in line:
		widest = maxf(widest, line[key]["shift"].length())
	_unfold(g, drawn, line)
	_face_ground(g, ground, line)

	var sheet := Sheet.new()
	var feet := {}
	var walls := {}  # [tile, tile] -> [{points, ends, left, backs}]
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
			var top := drawn[span[k].x]
			var low := drawn[span[k].y]
			var line_ := left if k == 0 else right
			# By the column alone, so the walls on both its sides share every point.
			sheet.meet(top, ground["normals"][span[k].x])
			var rows := maxi(1, ceili((top.y - low.y) / ROW_HEIGHT))
			for row in rows + 1:
				var t := float(row) / rows
				var p := _cliff_point(column, top, low, 1.0 - t)
				if row > 0 and top.y - p.y < ROUND_HEIGHT * 1.5:
					# In the curve each point stands at least as far out as the one above.
					var out: Vector2 = column["out"]
					var in_by := Vector2(line_[-1].x - p.x, line_[-1].z - p.z).dot(out)
					p += Vector3(out.x, 0.0, out.y) * maxf(in_by, 0.0)
				if t >= 1.0 and column["fade"] > 0.0:
					p.y = minf(_ground_at(g, span[k].y, p) + _foot_rise(column, p, low), low.y) - 0.02
				widest = maxf(widest, Vector2(p.x, p.z).distance_to(column["home"]))
				line_.append(p)
			feet[line_[-1]] = true
		var first := sheet.points().size()
		sheet.add(left, right, _side_of(face, g))
		var tiles := [face.tile_a, face.tile_b]
		if not walls.has(tiles):
			walls[tiles] = []
		walls[tiles].append({
			"points": sheet.points().slice(first), "left": left,
			"ends": [columns[keys[0]]["home"], columns[keys[1]]["home"]],
			"backs": [columns[keys[0]]["back"], columns[keys[1]]["back"]],
		})
	var view := MeshInstance3D.new()
	view.name = "RockCliffs"
	view.mesh = sheet.mesh()
	world.add_child(view)
	var flat: Node3D = world.get_node_or_null("CliffWalls")
	if flat != null:
		flat.visible = false
	_redraw_ground(world.get_node("TopSurface"), ground)
	return {"drawn": drawn, "normals": ground["normals"], "feet": feet, "walls": walls, "widest": widest, "triangles": sheet.triangle_count(), "columns": columns.size()}


# A point of a cliff column, `up` from 0 at the foot to 1 at the rim. The wall leaves
# the rim and meets the foot in a curve, and never stands out over what is below it
# there; the rock's relief has its place between the curves.
func _cliff_point(column: Dictionary, top: Vector3, low: Vector3, up: float) -> Vector3:
	if up >= 1.0:
		return top  # the exact point, so that wall and ground share it
	var p := low.lerp(top, up) if up > 0.0 else low
	var reach: float = column["fade"] * clampf((top.y - low.y) / LOW_STEP, 0.0, 1.0)
	if reach <= 0.0:
		return p
	var height := top.y - low.y
	var curve := minf(ROUND_HEIGHT, 0.42 * height)
	var from_rim := clampf((1.0 - up) * height / curve, 0.0, 1.0)
	var from_foot := clampf(up * height / curve, 0.0, 1.0)
	var back: float = column["back"]
	var push := back * (pow(1.0 - from_foot, 2.0) - pow(1.0 - from_rim, 2.0))
	push += reach * RELIEF_REACH * relief(p, 0.55) * smoothstep(0.35, 1.0, from_rim) * smoothstep(0.0, 0.7, from_foot)
	push = maxf(push, -back)  # never in behind the rim
	# Along the line itself, not from rim to foot: those are already apart.
	var out: Vector2 = column["out"]
	var home: Vector2 = column["home"]
	var at := home + (Vector2(low.x, low.z) + out * push - home).limit_length(ZONE)
	return Vector3(at.x, p.y, at.y)


# How much the ground has risen against the rock where the foot stands.
func _foot_rise(column: Dictionary, p: Vector3, low: Vector3) -> float:
	var away := Vector2(p.x - low.x, p.z - low.z).length()
	return column["bend"] * _bend_at(p) * FOOT_RISE * pow(maxf(0.0, 1.0 - away / BEND_BAND), BEND_POWER)


# Low steps bend the ground less.
static func _bend_share(drop: float) -> float:
	return clampf(drop / 0.5, 0.0, 1.0)


# About 1: the bend is stronger in some places than in others.
func _bend_at(p: Vector3) -> float:
	return clampf(0.8 + 1.0 * _grain.get_noise_2d(p.x * 2.0, p.z * 2.0) + 0.6 * _grain.get_noise_2d(p.x * 3.6, p.z * 3.6 + 40.0), 0.35, 1.3)


# --- the edge line ----------------------------------------------------------------


# Where the edge is drawn: place -> {home, shift, out, drop, back}. The line is the
# hex line rounded by averaging along it, with a slow and a quick wander on top.
func _edge_line(world, columns: Dictionary, outline: Dictionary) -> Dictionary:
	var g = world.geometry
	var line := {}
	for key in columns:
		var pair: Vector2i = columns[key]["pairs"].keys()[0]
		var p: Vector3 = g.top_positions[pair.x]
		var drop := 0.0
		for each in columns[key]["pairs"]:
			drop = maxf(drop, g.top_positions[each.x].y - g.top_positions[each.y].y)
		line[key] = {"home": Vector2(p.x, p.z), "near": columns[key]["near"].keys(), "out": columns[key]["out"], "drop": drop, "back": 0.0}
	for key in outline:
		if not line.has(key):
			line[key] = {"home": outline[key]["home"], "near": [], "out": outline[key]["out"], "drop": 1.0, "back": 0.0}
		line[key]["near"] += outline[key]["near"]
	var at := {}
	var out := {}
	for key in line:
		at[key] = line[key]["home"]
		out[key] = line[key]["out"]
	for pass_ in ROUNDING_PASSES:
		at = _averaged(line, at)
		out = _averaged(line, out)
	# The walls turn with the rounded line, not at once in the hex corners.
	for key in line:
		if out[key].length() > 0.2:
			line[key]["out"] = out[key].normalized()
			if columns.has(key):
				columns[key]["out"] = line[key]["out"]
	var passages := _passage_ends(world, line)
	var ends: Array = line.values().filter(func(each): return each["near"].size() < 2).map(func(each): return each["home"])
	for key in line:
		var home: Vector2 = line[key]["home"]
		var wander := Vector2(_grain.get_noise_2d(home.x * 2.2, home.y * 2.2), _grain.get_noise_2d(home.x * 2.2 + 90.0, home.y * 2.2)) * 0.13
		wander += Vector2(_grain.get_noise_2d(home.x * 7.0 + 30.0, home.y * 7.0), _grain.get_noise_2d(home.x * 7.0, home.y * 7.0 + 60.0)) * 0.016
		var shift: Vector2 = at[key] - home + wander * clampf(line[key]["drop"] / LOW_STEP, 0.0, 1.0)
		var share := 1.0
		for p in ends:  # the end itself stays, and the line leaves it gently
			share = minf(share, smoothstep(0.0, END_REACH, home.distance_to(p)))
		for p in passages:
			share = minf(share, lerpf(PASSAGE_SHARE, 1.0, smoothstep(0.15, 0.6, home.distance_to(p))))
		at[key] = home + shift.limit_length(LINE_REACH) * share
	# The limit can crowd points together in sharp corners: space them out again.
	for pass_ in SPACING_PASSES:
		at = _averaged(line, at)
	for key in line:
		line[key]["shift"] = (at[key] - line[key]["home"]).limit_length(LINE_REACH)
	return line


# Each point moved to the middle of itself and its neighbours along the line; a
# cliff's end stays.
static func _averaged(line: Dictionary, at: Dictionary) -> Dictionary:
	var even := {}
	for key in line:
		var near: Array = line[key]["near"]
		var sum: Vector2 = at[key]
		if near.size() > 1:
			for other in near:
				sum += at[other]
			sum /= near.size() + 1
		even[key] = sum
	return even


# Corners at the ends of walkable tile edges that have a cliff or the outline at
# both ends: the way through there is one tile edge wide.
static func _passage_ends(world, line: Dictionary) -> PackedVector2Array:
	var out := PackedVector2Array()
	var map = world.world_map
	for tile in map.tile_coords():
		for i in 6:
			var other: Vector2i = tile + Ts08TerrainMath.NEIGHBOR_DELTAS[i]
			if not map.has_tile_coord(other) or not map.has_edge_between(tile, other) or str(map.edge_between(tile, other).transition) != "smooth":
				continue
			var ends := WorldGroundOverlay.edge_segment(tile, i)
			if line.has(place(Vector3(ends[0].x, 0.0, ends[0].y))) and line.has(place(Vector3(ends[1].x, 0.0, ends[1].y))):
				out.append_array(ends)
	return out


# Ground near the edge line moves with it, less farther in. A shifted point takes
# the ground's true height at its new place, then bends down at a rim or up at a
# foot. Returns positions and normals per node.
func _shift_ground(g, columns: Dictionary, line: Dictionary) -> Dictionary:
	var cells := {}  # square of SHIFT_BAND -> line points in it and around it
	for key in line:
		var cell := Vector2i((line[key]["home"] / SHIFT_BAND).floor())
		for j in range(-1, 2):
			for i in range(-1, 2):
				var near_cell := cell + Vector2i(i, j)
				if not cells.has(near_cell):
					cells[near_cell] = []
				cells[near_cell].append(line[key])
	var positions: PackedVector3Array = g.top_positions.duplicate()
	var normals: PackedVector3Array = g.top_normals.duplicate()
	for node in positions.size():
		var p := positions[node]
		var at := Vector2(p.x, p.z)
		var close = cells.get(Vector2i((at / SHIFT_BAND).floor()))
		if close == null:
			continue
		var nearest := SHIFT_BAND * SHIFT_BAND
		var best = null
		var sum := Vector2.ZERO
		var weight := 0.0
		for point in close:
			var d2: float = at.distance_squared_to(point["home"])
			if d2 >= SHIFT_BAND * SHIFT_BAND:
				continue
			var w := 1.0 / maxf(d2 * d2, 1e-10)
			sum += point["shift"] * w
			weight += w
			if d2 < nearest:
				nearest = d2
				best = point
		if best == null:
			continue
		var away := sqrt(nearest)
		var out: Vector2 = best["out"]
		# On the line itself the node's own place in its column tells the side.
		var low: bool = (at - best["home"]).dot(out) > 0.0
		if nearest < 1e-8:
			low = false
			var key := place(p)
			if columns.has(key):
				for pair in columns[key]["pairs"]:
					low = low or (pair.y == node and pair.x != node)
		if not low:
			sum -= out * float(best["back"]) * weight
		var shift := sum / weight * (1.0 - smoothstep(0.0, SHIFT_BAND, away))
		var n := normals[node]
		p = Vector3(p.x + shift.x, p.y - (n.x * shift.x + n.z * shift.y) / maxf(n.y, 0.3), p.z + shift.y)
		if away < BEND_BAND:
			var bend := _bend_at(p)
			# Where it bends more it also starts farther in: no even band of stone.
			var size := pow(1.0 - away / BEND_BAND, BEND_POWER / sqrt(bend)) * bend * _bend_share(best["drop"])
			p.y += FOOT_RISE * size if low else -RIM_BEND * size
		positions[node] = p
	return {"positions": positions, "normals": normals}


# Directions of the drawn ground where it was moved. At the rim the ground looks
# half out from the wall, and the wall starts with the same direction.
static func _face_ground(g, ground: Dictionary, line: Dictionary) -> void:
	var drawn: PackedVector3Array = ground["positions"]
	var was: PackedVector3Array = g.top_positions
	var tris: PackedInt32Array = g.top_triangles
	var sums := {}
	for t in range(0, tris.size(), 3):
		var a := tris[t]
		var b := tris[t + 1]
		var c := tris[t + 2]
		if drawn[a] == was[a] and drawn[b] == was[b] and drawn[c] == was[c]:
			continue
		var n := (drawn[b] - drawn[a]).cross(drawn[c] - drawn[a])
		if n.y < 0.0:
			n = -n
		for node in [a, b, c]:
			if drawn[node] != was[node]:
				sums[node] = sums.get(node, Vector3.ZERO) + n
	for node in sums:
		var n: Vector3 = sums[node].normalized()
		var point = line.get(place(was[node]))
		if point != null:
			var out: Vector2 = point["out"]
			n = (n + Vector3(out.x, 0.0, out.y) * 0.35 * _bend_share(point["drop"])).normalized()
		ground["normals"][node] = n


# The lower tile's surface, taken as flat around the node, at the place of `p`.
static func _ground_at(g, node: int, p: Vector3) -> float:
	var from: Vector3 = g.top_positions[node]
	var n: Vector3 = g.top_normals[node]
	return from.y - (n.x * (p.x - from.x) + n.z * (p.z - from.z)) / maxf(n.y, 0.3)


# The direction a piece of cliff looks in, toward its lower tile.
static func _side_of(face, g) -> Vector2:
	var nodes: PackedInt32Array = face.vertex_indices
	var n := Vector3.ZERO
	for i in range(1, nodes.size() - 1):
		n += (g.top_positions[nodes[i]] - g.top_positions[nodes[0]]).cross(g.top_positions[nodes[i + 1]] - g.top_positions[nodes[0]])
	return Vector2(n.x, n.z).normalized()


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


# In tight corners the shift can fold a ground triangle over. The free points of
# such a triangle move to the middle of their neighbours, and if that is not enough
# the points around them too, until none is folded.
static func _unfold(g, drawn: PackedVector3Array, line: Dictionary) -> void:
	var was: PackedVector3Array = g.top_positions
	var tris: PackedInt32Array = g.top_triangles
	var near := PackedInt32Array()
	for t in range(0, tris.size(), 3):
		if drawn[tris[t]] != was[tris[t]] or drawn[tris[t + 1]] != was[tris[t + 1]] or drawn[tris[t + 2]] != was[tris[t + 2]]:
			near.append(t)
	var loose := {}  # node -> its neighbours
	for pass_ in UNFOLD_PASSES:
		var folded := false
		for t in near:
			var a := tris[t]
			var b := tris[t + 1]
			var c := tris[t + 2]
			var area := (drawn[b].z - drawn[a].z) * (drawn[c].x - drawn[a].x) - (drawn[b].x - drawn[a].x) * (drawn[c].z - drawn[a].z)
			var before := (was[b].z - was[a].z) * (was[c].x - was[a].x) - (was[b].x - was[a].x) * (was[c].z - was[a].z)
			if area * signf(before) < 0.1 * absf(before):
				folded = true
				for node in [a, b, c]:
					if not loose.has(node) and not line.has(place(was[node])):
						loose[node] = {}
		if not folded:
			return
		if pass_ % 4 == 3:
			for node in loose.keys():
				for other in loose[node]:
					if not loose.has(other) and not line.has(place(was[other])):
						loose[other] = {}
		for t in near:
			for k in 3:
				if loose.has(tris[t + k]):
					loose[tris[t + k]][tris[t + (k + 1) % 3]] = true
					loose[tris[t + k]][tris[t + (k + 2) % 3]] = true
		for node in loose:
			var sum := Vector3.ZERO
			for other in loose[node]:
				sum += drawn[other]
			drawn[node] = sum / loose[node].size()


static func _redraw_ground(top: MeshInstance3D, ground: Dictionary) -> void:
	var arrays := top.mesh.surface_get_arrays(0)
	var material := top.mesh.surface_get_material(0)
	arrays[Mesh.ARRAY_VERTEX] = ground["positions"]
	arrays[Mesh.ARRAY_NORMAL] = ground["normals"]
	arrays[Mesh.ARRAY_TEX_UV] = TerrainSurfaceMaterial.build_world_uv_array(ground["positions"])
	arrays[Mesh.ARRAY_TANGENT] = TerrainSurfaceMaterial.build_top_surface_tangents(ground["normals"])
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
	var _met := {}  # point -> direction shared with the ground there

	var _planes := {}  # point -> how much of its plane's own direction it shows

	# A rounded place is lit evenly (0), broken rock plane by plane (1).
	func round_off(point: Vector3, share: float) -> void:
		_planes[point] = share * PLANE_SHARE

	func meet(point: Vector3, direction: Vector3) -> void:
		_met[point] = direction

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
			if _met.has(_points[i]):
				even = _met[_points[i]]
				normals.append(even)
			else:
				normals.append(even.lerp(_faces[i / 3].normalized(), _planes.get(_points[i], PLANE_SHARE)).normalized())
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
