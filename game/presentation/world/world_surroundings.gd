# The landscape around the playable map in the 3D match.
#
# Presentation only. The map lies in a wide valley: the ground goes on outside it, a
# few massifs stand at a distance, and hazy ranges close the horizon all the way
# round. Nothing here is a tile. Everything is fixed in the world and generated from
# constants plus the finished terrain geometry, for a map of any size and shape: the
# outline is read from the tiles, holes and separate parts included, and the
# distances grow with the map. The same map always gets the same landscape.
#
# Right outside the edge the ground breaks off into a ravine with an unbroken steep
# side, so that the end of the playable land can be seen. The near side is a rock wall
# built like the map's cliffs (world_rock_walls.gd). Depth, width and far bank vary;
# in places the far bank rises into a rock wall. The far side runs into the valley.
#
# One mesh: an irregular part around the map, then rings that grow coarser outwards.
# It uses the map's own ground material; a second pass lays haze over the rings by
# distance from the map. It casts no shadows.
#
# The collision body exists only so that a click on scenery in front of the map is
# a click on nothing (terrain_world.gd); it never names a tile.
#
# Beyond the ravine the ground soon rises into rocky foothills and on to the massifs.
# They start at an uneven distance from the map's outer shape (its convex hull), so a
# long or broken map has them as near as a round one, and they stay low where the
# camera goes in the ordinary views.
#
# It also gives the camera its limits, so that the landscape holds from every view.
extends Node3D

const HexWorldProjection = preload("res://domain/world/hex_world_projection.gd")
const TerrainSurfaceMaterial = preload("res://presentation/terrain_surface_material.gd")
const RockWalls = preload("res://presentation/world/world_rock_walls.gd")
const TerrainLighting = preload("res://presentation/world/terrain_lighting.gd")

const COLLISION_LAYER := 1 << 19

const RINGS_START_MARGIN := 4.0  # beyond the map's farthest corner
const RING_POINTS := 320
# The landscape's distances below are laid out for a map whose first ring has this
# radius (19 tiles by 14). Larger and smaller maps scale them (_scale), so that the
# mountains keep their distance from the map and from the camera.
const LAYOUT_RING := 19.1265
const LEAST_SCALE := 0.6
const OUTER_RADIUS := 420.0
const COLLISION_MARGIN := 16.0  # scaled; covers the scenery the camera can stand behind
# Edge heights blend into the valley floor over this distance from the map.
const EDGE_BLEND := 8.0
# [point spacing, from, to] by distance from the map.
const SCATTER_BANDS := [[0.24, 0.12, 4.4], [0.42, 4.4, 6.0], [0.9, 6.0, INF]]
# The ravine, each as [least, most]: how far the near wall leans out at its foot,
# the distance to the far side, that side's width, the depth below the valley floor.
const WALL_LEAN := [0.05, 0.6]
const FAR_SIDE := [1.15, 3.0]
const FAR_RUN := [0.45, 1.3]
const DEPTH := [1.45, 2.9]
const BANK_HEIGHT := 1.5
const WALL_ROWS := 24
const REFINED_SIDE := 0.23  # longest triangle side on the ravine's far rock
const REFINE_PASSES := 4
const FAR_PLANES := 0.45  # how much of its planes the far rock shows
const WALL_TURN_PASSES := 10
# The ravine's sides that are steeper than this (up part of the normal) are drawn as
# rock, this far from the map; the foothills keep the ground material with its stone.
const CLIFF_UP := 0.74
const CLIFF_REACH := 6.0

# Massifs: compass angle, distance from the map centre, half length along the
# ring, half depth, height. The gaps between them are the passes.
const MASSIFS := [
	[18.0, 84.0, 34.0, 20.0, 25.0], [52.0, 108.0, 26.0, 24.0, 19.0],
	[104.0, 74.0, 26.0, 16.0, 15.0], [151.0, 98.0, 40.0, 25.0, 29.0],
	[214.0, 76.0, 27.0, 17.0, 18.0], [246.0, 112.0, 30.0, 26.0, 27.0],
	[303.0, 86.0, 36.0, 20.0, 22.0],
]
const FAR_RANGE_RADIUS := 235.0
const FAR_RANGE_DEPTH := 62.0
const FAR_RANGE_HEIGHT := 46.0

# The overview shows the ravine's far side too, this far outside the map.
const RAVINE_REACH := 3.6
const CAMERA_CLEARANCE := 0.8
const SIGHT_CLEARANCE := 0.3
const OVER_REACH := 2  # grid squares
const INSIDE_DEPTH := 6.0
const SIGHT_STEPS := 50
const SIGHT_TURNS_DEG := [-6.0, -4.0, -2.0, 0.0, 2.0, 4.0, 6.0]
const CAMERA_FAR := 900.0
# Distant rock without the sheen of smooth stone.
const FAR_STONE_ROUGHNESS := 1.7
# The ground shader's finest noise is too small to see out there and costs most.
const FAR_FINE_NOISE_DETAIL := 0.0

# Foothills. They begin this far outside the map's hull; the rest is scaled: how much
# later they begin in places, their height, and the distances where they have risen
# and where they give way to the massifs.
const FOOT_GAP := 4.0
const FOOT_START := [0.0, 7.0]
const FOOT_HEIGHT := [2.5, 9.0]
const FOOT_RISE := 22.0
const FOOT_END := [24.0, 58.0]
const OUTCROP_HEIGHT := 1.5
const CRAG_HEIGHT := 0.9
const HULL_GRID := 1.5  # scaled
# Rocky knolls on the valley floor: highest rise.
const KNOLL_HEIGHT := 5.5
const HAZE_START := 14.0  # beyond the first ring

const HAZE_CODE := "
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, blend_mix, depth_draw_never;
uniform vec3 haze : source_color;
uniform vec2 centre;
uniform float start;
uniform float scale;
varying vec3 at;
void vertex() { at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float away = max(distance(at.xz, centre) - start, 0.0) / scale;
	float low = mix(1.25, 0.8, smoothstep(0.0, 22.0, at.y / scale));
	ALBEDO = haze;
	ALPHA = max(1.0 - exp(-away * low / 105.0), smoothstep(250.0, 380.0, away));
}
"

var build_msec := 0
var triangle_count := 0

var _world = null
var _centre := Vector2.ZERO
var _floor_y := 0.0
var _ring_start := 0.0
var _scale := 1.0
var _edge := PackedVector3Array()  # the map's outer edge points
var cliffs := {}  # what world_rock_walls.gd made of the map's own cliffs
var _walls := RockWalls.new()
var _edge_cells := {}  # the same points by unit square
var _coarse_cells := {}  # fewer of them, by square of EDGE_BLEND, with the squares around
var _map_ground: Array = []  # tile anchors
var _hull := PackedVector2Array()
var _beyond := PackedFloat32Array()  # distance outside the hull, on a grid
var _beyond_half := 0
var _near_over := PackedFloat32Array()  # an even surface over the foothills, as _near_heights
var _near_step := 1.0
var _hills := FastNoiseLite.new()
var _ridges := FastNoiseLite.new()
var _crags := FastNoiseLite.new()
var _shape := FastNoiseLite.new()  # how the ravine varies along the edge
var _body: StaticBody3D = null
var _near_heights := PackedFloat32Array()  # grid around the map, for the camera
var _near_half := 0


func attach(world) -> void:
	var t0 := Time.get_ticks_msec()
	name = "Surroundings"
	_world = world
	_hills.seed = 7
	_hills.frequency = 0.05
	_hills.fractal_octaves = 4
	_ridges.seed = 21
	_ridges.frequency = 0.021
	_ridges.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_ridges.fractal_octaves = 5
	_crags.seed = 5
	_crags.frequency = 0.075
	_crags.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	_crags.fractal_octaves = 3
	_shape.seed = 33
	_shape.frequency = 0.16
	_shape.fractal_octaves = 2
	_map_ground = world.tile_anchors.values()
	var outline := {}  # place -> {home, near, out}
	for e in _outer_edges(world.geometry):
		var a: Vector3 = world.geometry.top_positions[e[0]]
		var b: Vector3 = world.geometry.top_positions[e[1]]
		var side := _side_out(a, b)
		for pair in [[a, b], [b, a]]:
			var key := RockWalls.place(pair[0])
			if not outline.has(key):
				outline[key] = {"home": Vector2(pair[0].x, pair[0].z), "near": [], "out": Vector2.ZERO}
			outline[key]["near"].append(RockWalls.place(pair[1]))
			outline[key]["out"] += side * 0.5
	cliffs = _walls.shape_cliffs(world, outline)
	_build()
	_build_near_heights()
	build_msec = Time.get_ticks_msec() - t0
	world.camera.set_landscape_limits({
		"overview": _overview_points(),
		"far": CAMERA_FAR * _scale, "lowest_height": lowest_camera_height,
	})
	# Below the horizon the sky goes on in the horizon's colour, behind the last ridge.
	var sky: ProceduralSkyMaterial = world.get_node("%s/%s" % [TerrainLighting.RIG_NAME, TerrainLighting.ENVIRONMENT_NAME]).environment.sky.sky_material
	sky.ground_bottom_color = TerrainLighting.HORIZON_COLOR
	print("world_surroundings: %d triangles, %d ms" % [triangle_count, build_msec])


# The hull's corners at the map's highest level, and the ravine's far side outside them.
func _overview_points() -> PackedVector3Array:
	var top := -INF
	for v in _map_ground:
		top = maxf(top, v.y)
	var points := PackedVector3Array()
	for i in _hull.size():
		var p := _hull[i]
		var before := (p - _hull[i - 1]).normalized()
		var after := (_hull[(i + 1) % _hull.size()] - p).normalized()
		var out := (before - after).normalized()
		points.append(Vector3(p.x, top, p.y))
		points.append(Vector3(p.x + out.x * RAVINE_REACH, _floor_y + 1.0, p.y + out.y * RAVINE_REACH))
	return points


# --- heights ------------------------------------------------------------------


# The lowest height at which a camera at `at` stands above the ground and sees
# `target` over the hills between. Averaged over nearby directions, so that the
# camera rises and sinks gently as it turns past a hill.
func lowest_camera_height(at: Vector3, target: Vector3) -> float:
	var sight := 0.0
	var ground := 0.0
	for turn in SIGHT_TURNS_DEG:
		var near := target + (at - target).rotated(Vector3.UP, deg_to_rad(turn))
		sight += maxf(at.y, _sight_height(near, target))
		ground += maxf(at.y, maxf(_ground_height(near.x, near.z), _on_grid(_near_over, near.x, near.z)) + CAMERA_CLEARANCE)
	var here := Vector2(at.x, at.z)
	var exact := _ground_height(at.x, at.z) if _on_map(here) else _height(here)
	return maxf(maxf(sight, ground) / SIGHT_TURNS_DEG.size(), exact + SIGHT_CLEARANCE)


func _sight_height(at: Vector3, target: Vector3) -> float:
	var lowest := -INF
	for i in range(1, SIGHT_STEPS):
		var part := float(i) / SIGHT_STEPS
		var p := target.lerp(at, part)
		lowest = maxf(lowest, target.y + (_on_grid(_near_over, p.x, p.z) + SIGHT_CLEARANCE - target.y) / part)
	return lowest


# The map's own ground inside it, the scenery outside.
func _ground_height(x: float, z: float) -> float:
	return _on_grid(_near_heights, x, z)


func _on_grid(heights: PackedFloat32Array, x: float, z: float) -> float:
	var gx := (x - _centre.x) / _near_step + _near_half
	var gz := (z - _centre.y) / _near_step + _near_half
	var side := 2 * _near_half
	if gx < 0.0 or gz < 0.0 or gx >= side or gz >= side:
		return _open_height(Vector2(x, z))
	var i := int(gx)
	var j := int(gz)
	var row := side + 1
	return lerpf(
		lerpf(heights[j * row + i], heights[j * row + i + 1], gx - i),
		lerpf(heights[(j + 1) * row + i], heights[(j + 1) * row + i + 1], gx - i),
		gz - j
	)


# As far out as the camera goes. The camera looks over the foothills by an even surface
# that lies on their tops, so that it does not follow every hump as it turns. Ground
# inside the hull and in the ravine lifts it only when it is right above it.
func _build_near_heights() -> void:
	_near_step = _scale
	_near_half = ceili((_ring_start + COLLISION_MARGIN * _scale) / _near_step)
	for j in 2 * _near_half + 1:
		for i in 2 * _near_half + 1:
			var at := _centre + Vector2(i - _near_half, j - _near_half) * _near_step
			var height: float = _blend_of(_map_ground, at)[0] if _on_map(at) else _height(at)
			_near_heights.append(height)
			_near_over.append(height if _hull_distance(at) > FOOT_GAP else _floor_y - INSIDE_DEPTH)
	_near_over = _along_rows(_along_rows(_near_over, true, OVER_REACH), true, OVER_REACH)
	for pass_ in 2:
		_near_over = _along_rows(_along_rows(_near_over, false, OVER_REACH), false, OVER_REACH)
	# Outside the map the ground is steep between the grid's points: count the highest near.
	var tops := _along_rows(_along_rows(_near_heights, true, 1), true, 1)
	var side := 2 * _near_half + 1
	for i in tops.size():
		if not _on_map(_centre + Vector2(i % side - _near_half, i / side - _near_half) * _near_step):
			_near_heights[i] = tops[i]


# The highest or the mean value within `reach` along each row, turned so that a second
# call takes the columns.
func _along_rows(from: PackedFloat32Array, highest: bool, reach: int) -> PackedFloat32Array:
	var side := 2 * _near_half + 1
	var to := PackedFloat32Array()
	to.resize(from.size())
	for j in side:
		for i in side:
			var value := -INF if highest else 0.0
			for k in range(i - reach, i + reach + 1):
				var here := from[j * side + clampi(k, 0, side - 1)]
				value = maxf(value, here) if highest else value + here / (2 * reach + 1)
			to[i * side + j] = value
	return to


# How far outside the map's hull a place is; 0 inside it.
func _hull_distance(at: Vector2) -> float:
	var g := (at - _centre) / (HULL_GRID * _scale) + Vector2(_beyond_half, _beyond_half)
	var side := 2 * _beyond_half
	if g.x < 0.0 or g.y < 0.0 or g.x >= side or g.y >= side:
		return INF
	var i := int(g.x)
	var j := int(g.y)
	var n := j * (side + 1) + i
	return lerpf(lerpf(_beyond[n], _beyond[n + 1], g.x - i), lerpf(_beyond[n + side + 1], _beyond[n + side + 2], g.x - i), g.y - j)


func _build_hull(points: PackedVector2Array) -> void:
	_hull = Geometry2D.convex_hull(points)
	_hull.remove_at(_hull.size() - 1)  # it repeats the first
	_beyond_half = ceili((_ring_start / _scale + FOOT_END[1] + 6.0) / HULL_GRID)
	for j in 2 * _beyond_half + 1:
		for i in 2 * _beyond_half + 1:
			var at := _centre + Vector2(i - _beyond_half, j - _beyond_half) * HULL_GRID * _scale
			var nearest := INF
			if Geometry2D.is_point_in_polygon(at, _hull):
				nearest = 0.0
			else:
				for k in _hull.size():
					nearest = minf(nearest, at.distance_squared_to(Geometry2D.get_closest_point_to_segment(at, _hull[k - 1], _hull[k])))
			_beyond.append(sqrt(nearest))


# The rise of the foothills `x` (scaled) outside the ravine. Uneven all the way: late
# and early starts, high and low parts, and gaps that lead out between them.
func _foothills(at: Vector2, x: float) -> float:
	var q := at / _scale
	var u := x - _vary(FOOT_START, q, 400.0)
	if u <= 0.0 or x >= FOOT_END[1]:
		return 0.0
	var gap := lerpf(0.25, 1.0, smoothstep(-0.3, 0.1, _hills.get_noise_2d(q.x * 0.5 - 500.0, q.y * 0.5)))
	var broad := _vary(FOOT_HEIGHT, q * 0.5, 520.0) * gap * smoothstep(0.0, FOOT_RISE, u)
	var ridge := 0.5 + 0.5 * _ridges.get_noise_2d(q.x * 1.7 + 700.0, q.y * 1.7)
	var fine := 0.5 + 0.5 * _ridges.get_noise_2d(q.x * 4.0 - 300.0, q.y * 4.0)
	var crag := 0.5 + 0.5 * _crags.get_noise_2d(q.x * 4.5 + 90.0, q.y * 4.5)
	var outcrop := (OUTCROP_HEIGHT * fine + CRAG_HEIGHT * crag * ridge) * smoothstep(0.0, 4.0, u)
	return (broad * (0.15 + 0.95 * ridge) + outcrop) * (1.0 - smoothstep(FOOT_END[0], FOOT_END[1], x)) * _scale


func _on_map(at: Vector2) -> bool:
	return _world.world_map.has_tile_coord(HexWorldProjection.world_xz_to_axial(at.x, at.y))


# [height by distance-weighted points, distance to the nearest].
static func _blend_of(points, at: Vector2) -> Array:
	var sum := 0.0
	var weight := 0.0
	var nearest := INF
	for p in points:
		var d2 := maxf((p.x - at.x) * (p.x - at.x) + (p.z - at.y) * (p.z - at.y), 1e-6)
		var w := 1.0 / (d2 * d2)
		sum += p.y * w
		weight += w
		nearest = minf(nearest, d2)
	return [sum / weight, sqrt(nearest)]


# Scenery height outside the map; meets the edge's heights at the edge.
func _height(at: Vector2) -> float:
	var open := _open_height(at)
	if at.distance_to(_centre) > _ring_start + EDGE_BLEND:
		return open
	var around: PackedVector3Array = _coarse_cells.get(Vector2i((at / EDGE_BLEND).floor()), PackedVector3Array())
	if around.is_empty():
		return open  # no edge within EDGE_BLEND
	var close := _edge_distance(at, 1.5) < 1.5
	var blend := _blend_of(_edge_near(at, 2) if close else around, at)
	var away: float = blend[1]
	if away >= EDGE_BLEND:
		return open
	var rough := _hills.get_noise_2d(at.x * 5.0, at.y * 5.0) * 0.5 * smoothstep(0.2, 2.5, away) * (1.0 - smoothstep(4.0, EDGE_BLEND, away))
	var height := lerpf(blend[0], open, smoothstep(0.0, EDGE_BLEND, away)) + rough
	return _with_ravine(at, away, blend[0], height)


# A value between the two ends of `span`, varying slowly over the ground.
func _vary(span: Array, at: Vector2, shift: float) -> float:
	return lerpf(span[0], span[1], clampf(0.5 + 1.1 * _shape.get_noise_2d(at.x + shift, at.y - shift), 0.0, 1.0))


# Cuts the ravine into the scenery height `ground`, `away` from an edge at height
# `edge`: its floor and its far side. The near side is a wall (_add_near_wall).
func _with_ravine(at: Vector2, away: float, edge: float, ground: float) -> float:
	var d := away + 0.16 * _crags.get_noise_2d(at.x * 9.0, at.y * 9.0) * smoothstep(0.05, 0.5, away)
	var far := _vary(FAR_SIDE, at, 160.0)
	var run := _vary(FAR_RUN, at, 200.0)
	var up := smoothstep(far, far + run, d)
	var scree := 0.45 * maxf(0.0, 0.3 + _crags.get_noise_2d(at.x * 5.0 + 70.0, at.y * 5.0)) * (1.0 - smoothstep(0.2, 1.1, away))
	var bottom := _floor_height(at, edge) + scree
	var wall := smoothstep(0.12, 0.45, _shape.get_noise_2d(at.x * 0.7 - 280.0, at.y * 0.7))
	var bank := BANK_HEIGHT * wall * (0.55 + 0.45 * _crags.get_noise_2d(at.x * 4.0, at.y * 4.0)) * (1.0 - smoothstep(far + run + 0.5, far + run + 4.0, d))
	return lerpf(bottom, ground + bank * up, up)


func _floor_height(at: Vector2, edge: float) -> float:
	return minf(edge, _floor_y + 0.4) - _vary(DEPTH, at, 240.0) + 0.35 * _hills.get_noise_2d(at.x * 9.0, at.y * 9.0)


# Valley floor, massifs and far ranges, without regard to the map.
func _open_height(at: Vector2) -> float:
	var from := at - _centre
	var r := from.length() / _scale
	var height := _floor_y + _hills.get_noise_2d(at.x, at.y) * (1.1 + 0.02 * r)
	var crag := 0.5 + 0.5 * _crags.get_noise_2d(at.x, at.y)
	var where := smoothstep(0.05, 0.45, _hills.get_noise_2d(at.x * 0.6 + 300.0, at.y * 0.6))
	var x := (_hull_distance(at) - FOOT_GAP) / _scale
	height += KNOLL_HEIGHT * where * smoothstep(0.35, 0.95, crag) * smoothstep(0.0, 34.0, x)
	height += _foothills(at, x)
	if r < 36.0:
		return height
	var ridge := 0.5 + 0.5 * _ridges.get_noise_2d(at.x / _scale, at.y / _scale)
	var angle := rad_to_deg(from.angle())
	var rock := 0.0
	for m in MASSIFS:
		var turn := deg_to_rad(wrapf(angle - float(m[0]), -180.0, 180.0))
		var along := sin(turn) * r / float(m[2]) if absf(turn) < PI * 0.5 else INF
		var across := (cos(turn) * r - float(m[1])) / float(m[3])
		rock = maxf(rock, float(m[4]) * exp(-(along * along + across * across)))
	var out := (r - FAR_RANGE_RADIUS) / FAR_RANGE_DEPTH
	var lift := 0.62 + 0.55 * _hills.get_noise_2d(cos(from.angle()) * 60.0, sin(from.angle()) * 60.0)
	rock = maxf(rock, FAR_RANGE_HEIGHT * lift * exp(-out * out))
	return height + _scale * rock * (0.2 + 0.85 * ridge + 0.16 * crag)


# --- mesh ---------------------------------------------------------------------


func _build() -> void:
	var g = _world.geometry
	var edges := _outer_edges(g)
	# One scenery point per edge point, down on the ravine floor behind the wall.
	var index_at := {}
	var points := PackedVector2Array()
	var vertices := PackedVector3Array()
	for e in edges:
		for n in e:
			var v: Vector3 = g.top_positions[n]
			var key := RockWalls.place(v)
			if not index_at.has(key):
				index_at[key] = vertices.size()
				points.append(Vector2(v.x, v.z))
				vertices.append(v)
			elif v.y < vertices[index_at[key]].y:
				vertices[index_at[key]] = v
	_edge = vertices.duplicate()
	for v in _edge:
		var cell := Vector2i(Vector2(v.x, v.z).floor())
		if not _edge_cells.has(cell):
			_edge_cells[cell] = PackedVector3Array()
		_edge_cells[cell].append(v)
	for i in range(0, _edge.size(), 6):
		var cell := Vector2i((Vector2(_edge[i].x, _edge[i].z) / EDGE_BLEND).floor())
		for y in range(-2, 3):
			for x in range(-2, 3):
				var near_cell := cell + Vector2i(x, y)
				if not _coarse_cells.has(near_cell):
					_coarse_cells[near_cell] = PackedVector3Array()
				_coarse_cells[near_cell].append(_edge[i])
	var box := Rect2(points[0], Vector2.ZERO)
	_floor_y = INF
	for v in _edge:
		box = box.expand(Vector2(v.x, v.z))
		_floor_y = minf(_floor_y, v.y)
	_centre = box.get_center()
	for p in points:
		_ring_start = maxf(_ring_start, p.distance_to(_centre) + RINGS_START_MARGIN)
	_scale = maxf(LEAST_SCALE, snappedf(_ring_start / LAYOUT_RING, 0.01))
	_build_hull(points)

	for i in vertices.size():
		vertices[i].y = _height(points[i])
	_scatter(points)
	var first_ring := points.size()
	for i in RING_POINTS:
		points.append(_ring_point(i, _ring_start))
	for i in range(_edge.size(), points.size()):
		vertices.append(Vector3(points[i].x, _height(points[i]), points[i].y))

	var indices := PackedInt32Array()
	# Points in exact rows make the triangulation go wrong, so it sees the outline
	# a hair uneven; the mesh uses the exact points.
	var uneven := points.duplicate()
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i in _edge.size():
		uneven[i] += Vector2(rng.randf() - 0.5, rng.randf() - 0.5) * 0.004
	var tri := Geometry2D.triangulate_delaunay(uneven)
	for i in range(0, tri.size(), 3):
		var flat := absf((points[tri[i + 1]] - points[tri[i]]).cross(points[tri[i + 2]] - points[tri[i]])) < 1e-5
		if not flat and not _on_map((points[tri[i]] + points[tri[i + 1]] + points[tri[i + 2]]) / 3.0):
			_add_facing_up(indices, vertices, tri[i], tri[i + 1], tri[i + 2])
	var near_count := indices.size()
	var previous := first_ring
	var radius := _ring_start
	while radius < OUTER_RADIUS * _scale:
		radius *= 1.0 + TAU / RING_POINTS
		var start := vertices.size()
		for i in RING_POINTS:
			var p := _ring_point(i, radius)
			vertices.append(Vector3(p.x, _height(p), p.y))
		for i in RING_POINTS:
			var j := (i + 1) % RING_POINTS
			_add_facing_up(indices, vertices, previous + i, previous + j, start + i)
			_add_facing_up(indices, vertices, previous + j, start + j, start + i)
		previous = start
	_soften(vertices, first_ring + RING_POINTS)
	triangle_count = indices.size() / 3
	var wall = _near_wall(g, edges)
	triangle_count += wall.triangle_count()
	_add_body(vertices, indices, wall.points())
	_add_mesh(vertices, indices, near_count, first_ring, wall)


# The direction away from the map at the outline piece a-b.
func _side_out(a: Vector3, b: Vector3) -> Vector2:
	var side := Vector2(b.z - a.z, a.x - b.x).normalized()
	return -side if _on_map(Vector2((a.x + b.x) * 0.5, (a.z + b.z) * 0.5) + side * 0.02) else side


# The near side of the ravine: a wall from the map's edge down below the floor. It
# hangs from the drawn edge points and leans out irregularly as it goes down.
func _near_wall(g, edges: Array) -> RockWalls.Sheet:
	var out_at := {}  # place -> direction away from the map
	var near := {}
	var double := {}  # a cliff runs out through the edge here
	var height := {}
	for e in edges:
		var a: Vector3 = g.top_positions[e[0]]
		var b: Vector3 = g.top_positions[e[1]]
		var side := _side_out(a, b)
		for pair in [[a, b], [b, a]]:
			var key := RockWalls.place(pair[0])
			out_at[key] = out_at.get(key, Vector2.ZERO) + side
			near[key] = near.get(key, []) + [RockWalls.place(pair[1])]
			if height.has(key) and absf(height[key] - pair[0].y) > 1e-4:
				double[key] = true
			height[key] = pair[0].y
	# Even out the corners, so that columns fan out instead of crossing.
	for pass_ in WALL_TURN_PASSES:
		var even := {}
		for key in out_at:
			var sum: Vector2 = out_at[key].normalized()
			for other in near[key]:
				sum += out_at[other].normalized()
			even[key] = sum
		out_at = even
	var sheet := RockWalls.Sheet.new()
	var columns := {}
	for e in edges:
		var lines: Array = []
		for n in e:
			if not columns.has(n):
				var top: Vector3 = g.top_positions[n]
				var key := RockWalls.place(top)
				sheet.meet(cliffs["drawn"][n], cliffs["normals"][n])
				columns[n] = _wall_column(cliffs["drawn"][n], out_at[key].normalized(), double.has(key))
				for p in columns[n]:
					sheet.round_off(p, smoothstep(0.1, 0.9, cliffs["drawn"][n].y - p.y))
			lines.append(columns[n])
		var key_a := RockWalls.place(g.top_positions[e[0]])
		var key_b := RockWalls.place(g.top_positions[e[1]])
		sheet.add(lines[0], lines[1], out_at[key_a].normalized() + out_at[key_b].normalized())
	return sheet


func _wall_column(top: Vector3, out: Vector2, straight: bool) -> PackedVector3Array:
	var at := Vector2(top.x, top.z)
	var foot := _floor_height(at, top.y) - 0.5
	var lean := _vary(WALL_LEAN, at, 40.0)
	var line := PackedVector3Array()
	for row in WALL_ROWS + 1:
		var down := pow(float(row) / WALL_ROWS, 1.6)  # closer together in the curve at the rim
		var p := Vector3(top.x, lerpf(top.y, foot, down), top.z)
		if row > 0 and not straight:
			# First the curve that goes on from the bent ground, then free rock.
			var fall := top.y - p.y
			# It comes in slowly: a quick start makes a sloping shelf under the rim.
			var free := smoothstep(0.1, 1.3, fall)
			var curve := _vary([0.07, 0.15], at * 3.0, 300.0) * (1.0 - pow(1.0 - minf(fall / 0.32, 1.0), 2.0))
			var push := curve + lean * down * free + free * (0.24 * _walls.relief(p, 1.3) + 0.08) + smoothstep(0.1, 0.5, fall) * 0.07 * _walls.relief(p, 0.45)
			# Out past the tile edge before the floor, which starts there.
			p += Vector3(out.x, 0.0, out.y) * clampf(push, 0.3 * down, 0.95)
		line.append(p)
	return line


# One smoothing pass over the rings from `from` on: no single-point needles.
static func _soften(vertices: PackedVector3Array, from: int) -> void:
	# The rings follow each other, after the sliver points that have no ring.
	var rings := (vertices.size() - from) / RING_POINTS
	var start := vertices.size() - rings * RING_POINTS
	var old := vertices.duplicate()
	for ring in range(1, rings - 1):
		for i in RING_POINTS:
			var at := start + ring * RING_POINTS + i
			var side := old[at - i + (i + 1) % RING_POINTS].y + old[at - i + (i + RING_POINTS - 1) % RING_POINTS].y
			vertices[at].y = 0.4 * old[at].y + 0.15 * (side + old[at - RING_POINTS].y + old[at + RING_POINTS].y)


func _ring_point(i: int, radius: float) -> Vector2:
	return _centre + Vector2.from_angle(TAU * i / RING_POINTS) * radius


# Node pairs on the map's outline. A cliff seam has a pair on each side, so only
# pairs whose place occurs once lie on the outline.
static func _outer_edges(g) -> Array:
	var seen := {}
	var tris: PackedInt32Array = g.top_triangles
	for t in range(0, tris.size(), 3):
		for k in 3:
			var a := tris[t + k]
			var b := tris[t + (k + 1) % 3]
			var ka := RockWalls.place(g.top_positions[a])
			var kb := RockWalls.place(g.top_positions[b])
			var key := [ka, kb] if ka < kb else [kb, ka]
			seen[key] = [] if seen.has(key) else [a, b]
	return seen.values().filter(func(e): return not e.is_empty())


# Loose points between the edge and the first ring, sparser farther out; close
# together over the ravine, whose sides are steep.
func _scatter(points: PackedVector2Array) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var outer_rng := RandomNumberGenerator.new()  # for the rows farthest north and south
	outer_rng.seed = 12
	for band in SCATTER_BANDS:
		var step: float = band[0]
		var n := int(ceil(_ring_start / step))
		var reached := {}  # unit squares that can hold points of this band
		if band[2] < INF:
			var reach := ceili(band[2])
			for cell in _edge_cells:
				for y in range(-reach, reach + 1):
					for x in range(-reach, reach + 1):
						reached[cell + Vector2i(x, y)] = true
		var rows := ceili(n / 0.866)  # they lie closer together than the points in a row
		for j in range(-rows, rows + 1):
			var random := rng if absi(j) <= n else outer_rng
			for i in range(-n, n + 1):
				var at := _centre + Vector2(i + 0.5 * (j & 1), j * 0.866) * step
				at += Vector2(random.randf() - 0.5, random.randf() - 0.5) * step * 0.45
				if at.distance_to(_centre) > _ring_start - 0.6 * step or not (reached.is_empty() or reached.has(Vector2i(at.floor()))):
					continue
				var away := _edge_distance(at, band[2])
				if away >= float(band[1]) and (away < float(band[2]) or band[2] == INF) and not _on_map(at):
					points.append(at)


# Distance to the nearest edge point, or `limit` if none is nearer. Beyond the
# squares around the edge the exact distance does not matter.
func _edge_distance(at: Vector2, limit: float) -> float:
	var nearest := limit * limit
	for p in _coarse_cells.get(Vector2i((at / EDGE_BLEND).floor()), PackedVector3Array()) if limit > 6.0 else _edge_near(at, ceili(limit)):
		nearest = minf(nearest, (p.x - at.x) * (p.x - at.x) + (p.z - at.y) * (p.z - at.y))
	return sqrt(nearest)


# The edge points in the unit squares up to `reach` squares from the point's own.
func _edge_near(at: Vector2, reach: int) -> PackedVector3Array:
	var out := PackedVector3Array()
	var cell := Vector2i(at.floor())
	for j in range(-reach, reach + 1):
		for i in range(-reach, reach + 1):
			out.append_array(_edge_cells.get(cell + Vector2i(i, j), PackedVector3Array()))
	return out


# Clockwise seen from above, which is the front side.
static func _add_facing_up(indices: PackedInt32Array, v: PackedVector3Array, a: int, b: int, c: int) -> void:
	var up := (v[b].z - v[a].z) * (v[c].x - v[a].x) - (v[b].x - v[a].x) * (v[c].z - v[a].z)
	indices.append_array([a, c, b] if up > 0.0 else [a, b, c])


static func _normals_of(vertices: PackedVector3Array, indices: PackedInt32Array) -> PackedVector3Array:
	var normals := PackedVector3Array()
	normals.resize(vertices.size())
	for i in range(0, indices.size(), 3):
		var a := vertices[indices[i]]
		var n := (vertices[indices[i + 2]] - a).cross(vertices[indices[i + 1]] - a)
		for k in 3:
			normals[indices[i + k]] += n
	for i in normals.size():
		normals[i] = normals[i].normalized()
	return normals


# Cuts the long sides of steep triangles until they are as fine as the near wall,
# and gives the new points some relief. A cut side is cut in both its triangles, so
# the surface stays whole; the first ring is left alone for the ground outside it.
# `steep` has one entry per triangle. Returns the new triangles.
func _refined(vertices: PackedVector3Array, near: PackedInt32Array, steep: Array, first_ring: int) -> PackedInt32Array:
	var facing := _normals_of(vertices, near)
	for pass_ in REFINE_PASSES:
		var cuts := {}  # side -> its new point
		for t in steep.size():
			if not steep[t]:
				continue
			for k in 3:
				var a := near[3 * t + k]
				var b := near[3 * t + (k + 1) % 3]
				var side := Vector2i(mini(a, b), maxi(a, b))
				if cuts.has(side) or (a >= first_ring and a < first_ring + RING_POINTS and b >= first_ring and b < first_ring + RING_POINTS):
					continue
				var long := vertices[a].distance_to(vertices[b])
				if long <= REFINED_SIDE:
					continue
				var n := (facing[a] + facing[b]).normalized()
				var p := (vertices[a] + vertices[b]) * 0.5
				cuts[side] = vertices.size()
				vertices.append(p + n * minf(0.16 * long, 0.07) * _walls.relief(p, 0.6))
				facing.append(n)
		if cuts.is_empty():
			break
		var finer := PackedInt32Array()
		var kinds: Array = []
		for t in steep.size():
			var v := [near[3 * t], near[3 * t + 1], near[3 * t + 2]]
			var m := []
			for k in 3:
				var a: int = v[k]
				var b: int = v[(k + 1) % 3]
				m.append(cuts.get(Vector2i(mini(a, b), maxi(a, b)), -1))
			var parts: Array
			var count: int = m.filter(func(x): return x >= 0).size()
			if count == 0:
				parts = [v]
			elif count == 3:
				parts = [[v[0], m[0], m[2]], [m[0], v[1], m[1]], [m[2], m[1], v[2]], [m[0], m[1], m[2]]]
			else:
				# Turned so that side 0 is cut and, of two, side 2 is the whole one.
				var s := 0
				while m[s] < 0 or (count == 2 and m[(s + 2) % 3] >= 0):
					s += 1
				var a: int = v[s]
				var b: int = v[(s + 1) % 3]
				var c: int = v[(s + 2) % 3]
				if count == 1:
					parts = [[a, m[s], c], [m[s], b, c]]
				else:
					var far: int = m[(s + 1) % 3]
					parts = [[m[s], b, far], [a, m[s], far], [a, far, c]]
			for part in parts:
				finer.append_array(part)
				kinds.append(steep[t])
		near = finer
		steep.assign(kinds)
	return near


func _add_mesh(vertices: PackedVector3Array, indices: PackedInt32Array, near_count: int, first_ring: int, near_wall: RockWalls.Sheet) -> void:
	var steep: Array = []
	for i in range(0, near_count, 3):
		var a := vertices[indices[i]]
		var n := (vertices[indices[i + 2]] - a).cross(vertices[indices[i + 1]] - a)
		steep.append(n.y < CLIFF_UP * n.length() and _edge_distance(Vector2(a.x, a.z), CLIFF_REACH) < CLIFF_REACH)
	var outside := indices.slice(near_count)
	var near := _refined(vertices, indices.slice(0, near_count), steep, first_ring)
	var normals := _normals_of(vertices, near + outside)
	triangle_count += (near.size() - near_count) / 3
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = TerrainSurfaceMaterial.build_world_uv_array(vertices)
	arrays[Mesh.ARRAY_TANGENT] = TerrainSurfaceMaterial.build_top_surface_tangents(normals)
	var mesh := ArrayMesh.new()
	var gentle := PackedInt32Array()
	for t in steep.size():
		var i := 3 * t
		if not steep[t]:
			# The foothills have the distant ground's duller stone wherever they begin.
			var first := vertices[near[i]]
			var on := outside if _hull_distance(Vector2(first.x, first.z)) > FOOT_GAP else gentle
			on.append_array([near[i], near[i + 1], near[i + 2]])
			continue
		var a := vertices[near[i]]
		var b := vertices[near[i + 1]]
		var c := vertices[near[i + 2]]
		var n := (c - a).cross(b - a)
		near_wall.triangle(a, b, c, Vector2(n.x, n.z))
		for p in [a, b, c]:
			near_wall.round_off(p, FAR_PLANES)
	# Rock and ground have one direction where they meet, so the light runs on.
	for i in gentle + outside:
		near_wall.meet(vertices[i], normals[i])
	arrays[Mesh.ARRAY_INDEX] = gentle
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, TerrainSurfaceMaterial.create_material())
	arrays[Mesh.ARRAY_INDEX] = outside
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := TerrainSurfaceMaterial.create_material()
	material.set_shader_parameter("stone_roughness_multiplier", FAR_STONE_ROUGHNESS)
	material.set_shader_parameter("fine_noise_detail", FAR_FINE_NOISE_DETAIL)
	var haze := ShaderMaterial.new()
	haze.shader = Shader.new()
	haze.shader.code = HAZE_CODE
	haze.set_shader_parameter("haze", TerrainLighting.HORIZON_COLOR)
	haze.set_shader_parameter("centre", _centre)
	haze.set_shader_parameter("start", _ring_start + HAZE_START * _scale)
	haze.set_shader_parameter("scale", _scale)
	material.next_pass = haze
	mesh.surface_set_material(1, material)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, near_wall.arrays())
	mesh.surface_set_material(2, RockWalls.create_material())
	var view := MeshInstance3D.new()
	view.name = "Landscape"
	view.mesh = mesh
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(view)


func _add_body(vertices: PackedVector3Array, indices: PackedInt32Array, wall: PackedVector3Array) -> void:
	var faces := wall.duplicate()
	var reach := _ring_start + COLLISION_MARGIN * _scale
	for i in range(0, indices.size(), 3):
		if Vector2(vertices[indices[i]].x, vertices[indices[i]].z).distance_to(_centre) < reach:
			for k in 3:
				faces.append(vertices[indices[i + k]])
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var node := CollisionShape3D.new()
	node.shape = shape
	_body = StaticBody3D.new()
	_body.collision_layer = COLLISION_LAYER
	_body.name = "ClickStop"
	_body.add_child(node)
	add_child(_body)


func is_click_stop(collider) -> bool:
	return collider != null and collider == _body
