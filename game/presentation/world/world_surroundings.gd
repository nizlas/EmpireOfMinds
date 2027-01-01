# PROTOTYPE (owner's visual test, 2027-01-01): scenery around the playable map.
#
# Presentation only. The map ends in the middle of a wide valley: the ground goes
# on from the map's rendered edge, a few massifs stand at a distance, and hazy
# ranges close the horizon all the way round. Nothing here is a tile. Everything
# is fixed in the world and generated from constants plus the finished terrain
# geometry, so the same map always gets the same scenery.
#
# One mesh: an irregular part that shares the edge's exact points, heights and
# normals, then rings that grow coarser outwards. It uses the map's own ground
# material; a second pass lays haze over it by distance from the map, so there is
# no step at the edge. It casts no shadows.
#
# The collision body exists only so that a click on scenery in front of the map is
# a click on nothing (terrain_world.gd); it never names a tile.
#
# TOGGLE_KEY shows and hides it together with its camera limits and sky colour.
extends Node3D

const HexWorldProjection = preload("res://domain/world/hex_world_projection.gd")
const TerrainSurfaceMaterial = preload("res://presentation/terrain_surface_material.gd")
const TerrainLighting = preload("res://presentation/world/terrain_lighting.gd")

const ENABLE_ENV := "EOM_SURROUNDINGS_PROTOTYPE"
const TOGGLE_KEY := KEY_B
const COLLISION_LAYER := 1 << 19

const RINGS_START_MARGIN := 4.0  # beyond the map's farthest corner
const RING_POINTS := 320
const OUTER_RADIUS := 420.0
const COLLISION_MARGIN := 14.0
# Edge heights blend into the valley floor over this distance from the map.
const EDGE_BLEND := 8.0
const OUTLINE_STEP := 1.0 / 12.0  # the terrain lattice's point spacing
# A cliff that runs out through the edge goes on as a rock spur of this size.
const SPUR_REACH := 1.5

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

# Limits that keep the scenery believable, as factors of the map's extent.
const MAX_ZOOM_FACTOR := 1.8
const PAN_MARGIN_FACTOR := 0.0
const CAMERA_CLEARANCE := 0.8
const SIGHT_CLEARANCE := 0.3
const SIGHT_STEPS := 50
const SIGHT_TURNS_DEG := [-6.0, -4.0, -2.0, 0.0, 2.0, 4.0, 6.0]
const CAMERA_FAR := 900.0
# Distant rock without the sheen of smooth stone.
const FAR_STONE_ROUGHNESS := 1.7
# The ground shader's finest noise is too small to see out there and costs most.
const FAR_FINE_NOISE_DETAIL := 0.0

# Rocky knolls on the valley floor: highest rise, and how far in they may come.
const KNOLL_HEIGHT := 5.5
const HAZE_START := 14.0  # beyond the first ring

const HAZE_CODE := "
shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, blend_mix, depth_draw_never;
uniform vec3 haze : source_color;
uniform vec2 centre;
uniform float start;
varying vec3 at;
void vertex() { at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	float away = max(distance(at.xz, centre) - start, 0.0);
	float low = mix(1.25, 0.8, smoothstep(0.0, 22.0, at.y));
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
var _edge := PackedVector3Array()  # the map's outer edge points
var _cliff_ends := {}  # edge points with two heights: key -> the higher one
var _edge_coarse := PackedVector3Array()
var _map_ground: Array = []  # tile anchors
var _hills := FastNoiseLite.new()
var _ridges := FastNoiseLite.new()
var _crags := FastNoiseLite.new()
var _body: StaticBody3D = null
var _near_heights := PackedFloat32Array()  # 1-unit grid around the map, for the camera
var _near_half := 0


static func wanted() -> bool:
	return OS.get_environment(ENABLE_ENV) == "1"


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
	_map_ground = world.tile_anchors.values()
	_build()
	_build_near_heights()
	build_msec = Time.get_ticks_msec() - t0
	print("world_surroundings: %d triangles, %d ms" % [triangle_count, build_msec])
	set_shown(true)


func set_shown(shown: bool) -> void:
	visible = shown
	_body.collision_layer = COLLISION_LAYER if shown else 0
	_world.camera.set_landscape_limits({
		"max_zoom_factor": MAX_ZOOM_FACTOR, "pan_margin_factor": PAN_MARGIN_FACTOR,
		"far": CAMERA_FAR, "lowest_height": lowest_camera_height,
	} if shown else {})
	var sky: ProceduralSkyMaterial = _world.get_node("%s/%s" % [TerrainLighting.RIG_NAME, TerrainLighting.ENVIRONMENT_NAME]).environment.sky.sky_material
	sky.ground_bottom_color = TerrainLighting.HORIZON_COLOR if shown else TerrainLighting.GROUND_BOTTOM_COLOR


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and key.keycode == TOGGLE_KEY and key.get_modifiers_mask() == 0:
		set_shown(not visible)
		get_viewport().set_input_as_handled()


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
		ground += maxf(at.y, _ground_height(near.x, near.z) + CAMERA_CLEARANCE)
	return maxf(maxf(sight, ground) / SIGHT_TURNS_DEG.size(), _ground_height(at.x, at.z) + SIGHT_CLEARANCE)


func _sight_height(at: Vector3, target: Vector3) -> float:
	var lowest := -INF
	for i in range(1, SIGHT_STEPS):
		var part := float(i) / SIGHT_STEPS
		var p := target.lerp(at, part)
		if Vector2(p.x, p.z).distance_to(_centre) > _ring_start:
			lowest = maxf(lowest, target.y + (_ground_height(p.x, p.z) + SIGHT_CLEARANCE - target.y) / part)
	return lowest


# The map's own ground inside it, the scenery outside.
func _ground_height(x: float, z: float) -> float:
	var gx := x - _centre.x + _near_half
	var gz := z - _centre.y + _near_half
	var side := 2 * _near_half
	if gx < 0.0 or gz < 0.0 or gx >= side or gz >= side:
		return _open_height(Vector2(x, z))
	var i := int(gx)
	var j := int(gz)
	var row := side + 1
	return lerpf(
		lerpf(_near_heights[j * row + i], _near_heights[j * row + i + 1], gx - i),
		lerpf(_near_heights[(j + 1) * row + i], _near_heights[(j + 1) * row + i + 1], gx - i),
		gz - j
	)


func _build_near_heights() -> void:
	_near_half = int(ceil(_ring_start + EDGE_BLEND))
	for j in 2 * _near_half + 1:
		for i in 2 * _near_half + 1:
			var at := _centre + Vector2(i - _near_half, j - _near_half)
			_near_heights.append(_blend_of(_map_ground, at)[0] if _on_map(at) else _height(at))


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
	var blend := _blend_of(_edge_coarse, at)
	var away: float = blend[1]
	if away >= EDGE_BLEND:
		return open
	if away < 1.5:
		blend = _blend_of(_edge, at)
		away = blend[1]
	var rough := _hills.get_noise_2d(at.x * 5.0, at.y * 5.0) * 0.5 * smoothstep(0.2, 2.5, away) * (1.0 - smoothstep(4.0, EDGE_BLEND, away))
	var height := lerpf(blend[0], open, smoothstep(0.0, EDGE_BLEND, away)) + rough
	for end in _cliff_ends.values():
		var d := Vector2(end.x, end.z).distance_to(at) / SPUR_REACH
		if d < 3.0 and end.y > height:
			height = lerpf(height, end.y, 0.85 * exp(-d * d) * smoothstep(0.0, 0.35, away))
	return height


# Valley floor, massifs and far ranges, without regard to the map.
func _open_height(at: Vector2) -> float:
	var from := at - _centre
	var r := from.length()
	var height := _floor_y + _hills.get_noise_2d(at.x, at.y) * (1.1 + 0.02 * r)
	var crag := 0.5 + 0.5 * _crags.get_noise_2d(at.x, at.y)
	var where := smoothstep(0.05, 0.45, _hills.get_noise_2d(at.x * 0.6 + 300.0, at.y * 0.6))
	height += KNOLL_HEIGHT * where * smoothstep(0.35, 0.95, crag) * smoothstep(_ring_start - 4.0, _ring_start + 34.0, r)
	if r < 36.0:
		return height
	var ridge := 0.5 + 0.5 * _ridges.get_noise_2d(at.x, at.y)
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
	return height + rock * (0.2 + 0.85 * ridge + 0.16 * crag)


# --- mesh ---------------------------------------------------------------------


func _build() -> void:
	var g = _world.geometry
	var edges := _outer_edges(g)
	# One scenery vertex per edge point; where a cliff runs out through the edge
	# the point has two heights, and the scenery starts from the lower one.
	var index_at := {}
	var points := PackedVector2Array()
	var vertices := PackedVector3Array()
	var edge_normals := PackedVector3Array()
	for e in edges:
		for n in e:
			var v: Vector3 = g.top_positions[n]
			var key := _key(v)
			if not index_at.has(key):
				index_at[key] = vertices.size()
				points.append(Vector2(v.x, v.z))
				vertices.append(v)
				edge_normals.append(g.top_normals[n])
			elif absf(v.y - vertices[index_at[key]].y) > 1e-4:
				_cliff_ends[key] = v if v.y > vertices[index_at[key]].y else vertices[index_at[key]]
				if v.y < vertices[index_at[key]].y:
					vertices[index_at[key]] = v
					edge_normals[index_at[key]] = g.top_normals[n]
	_edge = vertices.duplicate()
	for i in range(0, _edge.size(), 3):
		_edge_coarse.append(_edge[i])
	var box := Rect2(points[0], Vector2.ZERO)
	_floor_y = INF
	for v in _edge:
		box = box.expand(Vector2(v.x, v.z))
		_floor_y = minf(_floor_y, v.y)
	_centre = box.get_center()
	for p in points:
		_ring_start = maxf(_ring_start, p.distance_to(_centre) + RINGS_START_MARGIN)

	_scatter(points)
	var first_ring := points.size()
	for i in RING_POINTS:
		points.append(_ring_point(i, _ring_start))
	for i in range(edge_normals.size(), points.size()):
		vertices.append(Vector3(points[i].x, _height(points[i]), points[i].y))

	var indices := PackedInt32Array()
	# Points in exact rows make the triangulation go wrong, so it sees the outline
	# a hair uneven; the mesh uses the exact points.
	var uneven := points.duplicate()
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	for i in edge_normals.size():
		uneven[i] += Vector2(rng.randf() - 0.5, rng.randf() - 0.5) * 0.004
	var tri := Geometry2D.triangulate_delaunay(uneven)
	for i in range(0, tri.size(), 3):
		var flat := absf((points[tri[i + 1]] - points[tri[i]]).cross(points[tri[i + 2]] - points[tri[i]])) < 1e-5
		if not flat and not _on_map((points[tri[i]] + points[tri[i + 1]] + points[tri[i + 2]]) / 3.0):
			_add_joined(indices, vertices, index_at, edge_normals.size(), tri[i], tri[i + 1], tri[i + 2])
	# The upright sliver between a map edge and the lower scenery point below it.
	for e in edges:
		var a: Vector3 = g.top_positions[e[0]]
		var b: Vector3 = g.top_positions[e[1]]
		var la: int = index_at[_key(a)]
		var lb: int = index_at[_key(b)]
		if a.y > vertices[la].y + 1e-5 or b.y > vertices[lb].y + 1e-5:
			var ia := vertices.size()
			vertices.append_array([a, b])
			indices.append_array([ia, ia + 1, lb, ia, lb, la])

	var near_count := indices.size()
	var previous := first_ring
	var radius := _ring_start
	while radius < OUTER_RADIUS:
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
	_add_mesh(vertices, indices, near_count, edge_normals)
	_add_body(vertices, indices)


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


static func _key(v: Vector3) -> Vector2i:
	return Vector2i(roundi(v.x * 500.0), roundi(v.z * 500.0))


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
			var ka := _key(g.top_positions[a])
			var kb := _key(g.top_positions[b])
			var key := [ka, kb] if ka < kb else [kb, ka]
			seen[key] = [] if seen.has(key) else [a, b]
	return seen.values().filter(func(e): return not e.is_empty())


# Loose points between the edge and the first ring, sparser farther out.
func _scatter(points: PackedVector2Array) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	for band in [[0.34, 0.3, 1.6], [0.62, 1.6, 4.2], [1.0, 4.2, INF]]:
		var step: float = band[0]
		var n := int(ceil(_ring_start / step))
		for j in range(-n, n + 1):
			for i in range(-n, n + 1):
				var at := _centre + Vector2(i + 0.5 * (j & 1), j * 0.866) * step
				at += Vector2(rng.randf() - 0.5, rng.randf() - 0.5) * step * 0.45
				if at.distance_to(_centre) > _ring_start - 0.6 * step or _on_map(at):
					continue
				var away := INF
				for e in _edge:
					away = minf(away, (e.x - at.x) * (e.x - at.x) + (e.z - at.y) * (e.z - at.y))
				away = sqrt(away)
				if away >= float(band[1]) and away < float(band[2]):
					points.append(at)


# Adds the triangle, split where a side skips points of the outline (the
# triangulation drops flat triangles), so that no outline point is left loose.
func _add_joined(indices: PackedInt32Array, v: PackedVector3Array, index_at: Dictionary, outline: int, a: int, b: int, c: int) -> void:
	for side in [[a, b, c], [b, c, a], [c, a, b]]:
		if side[0] >= outline or side[1] >= outline:
			continue
		var from := Vector2(v[side[0]].x, v[side[0]].z)
		var to := Vector2(v[side[1]].x, v[side[1]].z)
		var parts := roundi(from.distance_to(to) / OUTLINE_STEP)
		if parts < 2:
			continue
		var next := from.lerp(to, 1.0 / parts)
		var mid: int = index_at.get(_key(Vector3(next.x, 0.0, next.y)), -1)
		if mid >= 0 and mid != side[0] and mid != side[1]:
			_add_joined(indices, v, index_at, outline, side[0], mid, side[2])
			_add_joined(indices, v, index_at, outline, mid, side[1], side[2])
			return
	_add_facing_up(indices, v, a, b, c)


# Clockwise seen from above, which is the front side.
static func _add_facing_up(indices: PackedInt32Array, v: PackedVector3Array, a: int, b: int, c: int) -> void:
	var up := (v[b].z - v[a].z) * (v[c].x - v[a].x) - (v[b].x - v[a].x) * (v[c].z - v[a].z)
	indices.append_array([a, c, b] if up > 0.0 else [a, b, c])


func _add_mesh(vertices: PackedVector3Array, indices: PackedInt32Array, near_count: int, edge_normals: PackedVector3Array) -> void:
	var normals := PackedVector3Array()
	normals.resize(vertices.size())
	for i in range(0, indices.size(), 3):
		var a := vertices[indices[i]]
		var n := (vertices[indices[i + 2]] - a).cross(vertices[indices[i + 1]] - a)
		for k in 3:
			normals[indices[i + k]] += n
	for i in normals.size():
		normals[i] = edge_normals[i] if i < edge_normals.size() else normals[i].normalized()
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = TerrainSurfaceMaterial.build_world_uv_array(vertices)
	arrays[Mesh.ARRAY_TANGENT] = TerrainSurfaceMaterial.build_top_surface_tangents(normals)
	var mesh := ArrayMesh.new()
	arrays[Mesh.ARRAY_INDEX] = indices.slice(0, near_count)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, TerrainSurfaceMaterial.create_material())
	arrays[Mesh.ARRAY_INDEX] = indices.slice(near_count)
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := TerrainSurfaceMaterial.create_material()
	material.set_shader_parameter("stone_roughness_multiplier", FAR_STONE_ROUGHNESS)
	material.set_shader_parameter("fine_noise_detail", FAR_FINE_NOISE_DETAIL)
	var haze := ShaderMaterial.new()
	haze.shader = Shader.new()
	haze.shader.code = HAZE_CODE
	haze.set_shader_parameter("haze", TerrainLighting.HORIZON_COLOR)
	haze.set_shader_parameter("centre", _centre)
	haze.set_shader_parameter("start", _ring_start + HAZE_START)
	material.next_pass = haze
	mesh.surface_set_material(1, material)
	var view := MeshInstance3D.new()
	view.name = "Landscape"
	view.mesh = mesh
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(view)


func _add_body(vertices: PackedVector3Array, indices: PackedInt32Array) -> void:
	var faces := PackedVector3Array()
	var reach := _ring_start + COLLISION_MARGIN
	for i in range(0, indices.size(), 3):
		if Vector2(vertices[indices[i]].x, vertices[indices[i]].z).distance_to(_centre) < reach:
			for k in 3:
				faces.append(vertices[indices[i + k]])
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var node := CollisionShape3D.new()
	node.shape = shape
	_body = StaticBody3D.new()
	_body.name = "ClickStop"
	_body.add_child(node)
	add_child(_body)


func is_click_stop(collider) -> bool:
	return collider != null and collider == _body
