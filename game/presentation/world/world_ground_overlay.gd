# Territory borders, selected-city area and hex grid on the 3D match terrain.
#
# Presentation only. Territory is exactly the snapshot's city `owned_tiles`; a
# city without that field gets no border, and nothing is guessed here. Of a foreign
# city the player may have seen some land but not the city itself: that land comes from
# what the player has seen (`knowledge`).
#
# Every overlay is made of COPIES of the terrain's own top-surface triangles
# (Ts08SurfaceGeometry), so it follows height and curvature exactly. Each hex
# has its own triangles, and across a cliff the two sides share no surface: a
# line lies on each side's own ground and no ground triangle spans the gap. Where
# an outline goes from one owned tile to a lower one, its line goes on down the
# cliff between them, on copies of the shown rock's triangles. The shader
# draws lines from each vertex's ground distance to the outline (UV.x).
#
# - Realm border: per player the outline of the UNION of its cities' tiles,
#   drawn on the owned side only. Edges between the player's own cities, also
#   cliff edges, get none. A foreign realm is drawn where the viewer knows whose
#   the land is on both sides. That goes a little beyond the seen land
#   (`border_beyond`), so that the true border runs on into the mist.
# - Selected city: a pale tint over that city's own tiles, no line.
# - Grid: each hex draws its half of the line along its six edges, so a shared
#   edge is one line. Built on first use, then only shown and hidden.
# - Movement area: one line around the tiles the server says the selected unit
#   can reach this turn. It runs a little inside the outline, clear of realm
#   borders and of the rounded rims of cliffs and the map's edge.
# - Route: a dashed line along the tiles a unit would pass, with a ring where it ends.
#
# - Selection: a gold ring on the tile of the selected unit or city. It lights up
#   softly when it comes to a new tile.
# - Target: a red ring of the same kind on the tile a click would attack.
#
# No collision, no input: clicks go to the terrain as before. The terrain is
# read, never changed or rebuilt.
extends Node3D

const HexWorldProjectionScript = preload("res://domain/world/hex_world_projection.gd")
const Ts08TerrainMathScript = preload("res://domain/world/ts08_terrain_math.gd")
const UnitNameplateViewScript = preload("res://presentation/unit_nameplate_view.gd")
const OVERLAY_SHADER = preload("res://presentation/ground_overlay.gdshader")

const KIND_GRID := 0
const KIND_BORDER := 1
const KIND_CITY := 2
const KIND_MOVEMENT := 3
const KIND_ROUTE := 4
const KIND_SELECTION := 5
const KIND_TARGET := 6
const RING_SECONDS := 0.25
const MOST_ROUTE_POINTS := 32  # as in the shader
# Triangles farther than this from the outline hold no border pixels.
const BORDER_REACH := 0.25
const GRID_REACH := 0.05
const MOST_ROCK := 0.06
const TRIANGLES_PER_HEX := (
	6 * Ts08TerrainMathScript.DEFAULT_SURFACE_SUBDIVISIONS
	* Ts08TerrainMathScript.DEFAULT_SURFACE_SUBDIVISIONS
)

var _geometry = null
var _drawn := PackedVector3Array()  # where the ground is drawn, by lattice node
var _walls := {}  # [tile, tile] -> pieces of the shown cliff between them
var _elevations := {}
var _hex_index := {}  # Vector2i -> position in the lattice's hex order
var _tiles_by_owner := {}
var _tiles_by_city := {}
var _border: MeshInstance3D = null
var _city: MeshInstance3D = null
var _grid: MeshInstance3D = null
var _movement: MeshInstance3D = null
var _route: MeshInstance3D = null
var _selection: MeshInstance3D = null
var _target: MeshInstance3D = null
var _shown_territory := []
var _viewer := -1
var _seen := {}  # tiles whose owner the viewer knows; empty when all is known
var _shown_city: Array = []
var _shown_movement: Array = []
var _shown_route: Array = []
var _ring_tiles := {}  # ring layer -> Vector2i or null
var _rings_shown := {}  # ring layer -> 0..1
# "q,r|edge mask" -> [vertices, distances]; a new city rebuilds only its own hexes.
var _border_cache := {}


func _init() -> void:
	name = "WorldGroundOverlay"
	_grid = _make_layer("HexGrid", KIND_GRID)
	_city = _make_layer("SelectedCityArea", KIND_CITY)
	_border = _make_layer("RealmBorders", KIND_BORDER)
	_grid.visible = false
	_movement = _make_layer("MovementArea", KIND_MOVEMENT)
	_route = _make_layer("Route", KIND_ROUTE)
	_selection = _make_layer("SelectionRing", KIND_SELECTION)
	_target = _make_layer("TargetRing", KIND_TARGET)
	set_process(false)


# `world` is a built TerrainWorld. The lattice emits its triangles hex by hex in
# world_map.tile_coords() order, TRIANGLES_PER_HEX each.
func attach(world) -> void:
	_geometry = null
	if world.get("geometry") == null:
		return  # nothing to draw on yet
	var coords: Array = world.world_map.tile_coords()
	if world.geometry.top_triangles.size() != coords.size() * TRIANGLES_PER_HEX * 3:
		push_error("world_ground_overlay: unexpected terrain triangle layout")
		return
	_geometry = world.geometry
	# Natural edges shift the drawn ground a little; lines follow it.
	var scenery = world.get("surroundings")
	_drawn = scenery.cliffs["drawn"] if scenery != null else world.geometry.top_positions
	_walls = scenery.cliffs["walls"] if scenery != null else {}
	_hex_index.clear()
	for i in coords.size():
		_hex_index[coords[i]] = i
		_elevations[coords[i]] = world.world_map.tile_elevation(coords[i].x, coords[i].y)


func set_state(snapshot: Dictionary, selected_city_id: int) -> void:
	_tiles_by_owner = {}
	_tiles_by_city = {}
	var cities = snapshot.get("cities", [])
	for city in cities if cities is Array else []:
		if not city is Dictionary or not city.get("owned_tiles") is Array:
			continue
		var tiles: Array = []
		for t in city["owned_tiles"]:
			tiles.append(Vector2i(int(t[0]), int(t[1])))
		_tiles_by_city[int(city.get("id", -1))] = tiles
		var owner_id := int(city.get("owner_id", -1))
		_tiles_by_owner[owner_id] = _tiles_by_owner.get(owner_id, []) + tiles
	var knowledge = snapshot.get("knowledge", [])
	_seen = {}
	if knowledge is Array and knowledge.size() == 1:  # one player's view
		_viewer = int(knowledge[0]["player_id"])
		for tile in knowledge[0]["seen"]:
			_seen[Vector2i(int(tile[0]), int(tile[1]))] = true
		for fact in knowledge[0]["last_seen"]:
			if not _tiles_by_city.has(int(fact["city_id"])):
				var owner_id := int(fact["owner_id"])
				_tiles_by_owner[owner_id] = _tiles_by_owner.get(owner_id, []) + [Vector2i(int(fact["tile"][0]), int(fact["tile"][1]))]
		for tile in knowledge[0].get("glimpsed", []):
			_seen[Vector2i(int(tile[0]), int(tile[1]))] = true
		for fact in knowledge[0].get("border_beyond", []):
			var tile := Vector2i(int(fact["tile"][0]), int(fact["tile"][1]))
			_seen[tile] = true
			if fact["owner_id"] != null:
				var owner_id := int(fact["owner_id"])
				_tiles_by_owner[owner_id] = _tiles_by_owner.get(owner_id, []) + [tile]
	if _geometry == null:
		return
	if [_tiles_by_owner, _seen] != _shown_territory:
		_shown_territory = [_tiles_by_owner, _seen]
		_border.mesh = _build_borders()
	var city_tiles: Array = _tiles_by_city.get(selected_city_id, [])
	if city_tiles != _shown_city:
		_shown_city = city_tiles
		_city.mesh = _build_city_area(city_tiles)


func grid_shown() -> bool:
	return _grid.visible


func set_grid_shown(shown: bool) -> void:
	if shown and _grid.mesh == null and _geometry != null:
		_grid.mesh = _build_grid()
	_grid.visible = shown


func set_movement_area(tiles: Array) -> void:
	if _geometry == null or tiles == _shown_movement:
		return
	_shown_movement = tiles.duplicate()
	_movement.mesh = _build_movement_area(tiles)


# The tiles from where the unit stands to where it would go; [] for none.
func set_route(tiles: Array) -> void:
	if _geometry == null or tiles == _shown_route:
		return
	_shown_route = tiles.duplicate()
	var points := PackedVector2Array()
	points.resize(MOST_ROUTE_POINTS)
	var vertices := PackedVector3Array()
	var distances := PackedVector2Array()
	for i in mini(tiles.size(), MOST_ROUTE_POINTS):
		points[i] = _center(tiles[i])
		var part := _hex_surface(tiles[i], [], INF)
		vertices.append_array(part[0])
		distances.append_array(part[1])
	var material := _route.material_override as ShaderMaterial
	material.set_shader_parameter("route", points)
	material.set_shader_parameter("route_points", mini(tiles.size(), MOST_ROUTE_POINTS))
	_route.mesh = _mesh(vertices, distances)


# The tile of the selected unit or city, or null.
func set_selected_tile(tile) -> void:
	_set_ring(_selection, tile)


# The tile that a click would attack, or null.
func set_target_tile(tile) -> void:
	_set_ring(_target, tile)


func _set_ring(layer: MeshInstance3D, tile) -> void:
	if _geometry == null or tile == _ring_tiles.get(layer):
		return
	_ring_tiles[layer] = tile
	layer.mesh = null
	if tile == null:
		return
	var surface := _hex_surface(tile, [], INF)
	layer.mesh = _mesh(surface[0], surface[1])
	_rings_shown[layer] = 0.0
	layer.material_override.set_shader_parameter("ring_centre", _center(tile))
	layer.material_override.set_shader_parameter("ring_shown", 0.0)
	set_process(true)


func _process(delta: float) -> void:
	var lighting := false
	for layer in _rings_shown:
		_rings_shown[layer] = move_toward(_rings_shown[layer], 1.0, delta / RING_SECONDS)
		layer.material_override.set_shader_parameter("ring_shown", smoothstep(0.0, 1.0, _rings_shown[layer]))
		lighting = lighting or _rings_shown[layer] < 1.0
	set_process(lighting)


func shown_route() -> Array:
	return _shown_route


# --- outlines -----------------------------------------------------------------


# {hex -> [direction index]} of the edges whose other side is not in `tiles`
# (another player's land, free land or the end of the map).
static func outline_edges(tiles: Array) -> Dictionary:
	var owned := {}
	for t in tiles:
		owned[t] = true
	var out := {}
	for t in owned:
		var open: Array = []
		for i in 6:
			if not owned.has(t + Ts08TerrainMathScript.NEIGHBOR_DELTAS[i]):
				open.append(i)
		if not open.is_empty():
			out[t] = open
	return out


# Where the outline of `tiles` passes from one of them to another across a cliff:
# [[tile, tile, tile outside], ground-plane corner].
static func outline_cliff_corners(tiles: Array, walls: Dictionary) -> Array:
	var out := []
	for pair in walls:
		if not pair[0] in tiles or not pair[1] in tiles:
			continue
		var deltas := Ts08TerrainMathScript.NEIGHBOR_DELTAS
		var direction := deltas.find(pair[1] - pair[0])
		for side in [-1, 1]:
			var outside: Vector2i = pair[0] + deltas[posmod(direction + side, 6)]
			if outside in tiles:
				continue
			# The corner is the end of the shared edge nearest the tile outside.
			var ends := edge_segment(pair[0], direction)
			var at := _center(outside)
			out.append([pair + [outside], ends[0] if ends[0].distance_to(at) < ends[1].distance_to(at) else ends[1]])
	return out


static func _center(tile: Vector2i) -> Vector2:
	return HexWorldProjectionScript.axial_to_world_xz(tile.x, tile.y)


# Ground-plane end points of the edge toward neighbour `direction`.
static func edge_segment(tile: Vector2i, direction: int) -> PackedVector2Array:
	var center := _center(tile)
	var to_edge := (_center(tile + Ts08TerrainMathScript.NEIGHBOR_DELTAS[direction]) - center) * 0.5
	var half := to_edge.orthogonal() / Ts08TerrainMathScript.SQRT3
	return PackedVector2Array([center + to_edge - half, center + to_edge + half])


# --- meshes -------------------------------------------------------------------


# The hex's terrain triangles within `reach` of the given edges, as
# [vertices, distances]. A border corner always has an edge of its own in every
# owned hex that meets it, so the hex's own edges are enough. `beside_rock`:
# distances count from where the rock of a higher neighbour ends.
func _hex_surface(tile: Vector2i, directions: Array, reach: float, beside_rock := false) -> Array:
	var vertices := PackedVector3Array()
	var distances := PackedVector2Array()
	if not _hex_index.has(tile):
		return [vertices, distances]
	var segments: Array = directions.map(func(i): return edge_segment(tile, i))
	var rocks: Array = directions.map(func(i): return _rock_over(tile, i) if beside_rock else [])
	var first: int = _hex_index[tile] * TRIANGLES_PER_HEX * 3
	var known := {}  # each vertex is shared by up to six triangles
	for t in range(first, first + TRIANGLES_PER_HEX * 3, 3):
		var nearest := INF
		for k in 3:
			var node: int = _geometry.top_triangles[t + k]
			if not known.has(node):
				var p: Vector3 = _geometry.top_positions[node]
				var at := Vector2(p.x, p.z)
				var best := 10.0
				for i in segments.size():
					var foot := Geometry2D.get_closest_point_to_segment(at, segments[i][0], segments[i][1])
					var away := at.distance_to(foot)
					if away < reach + MOST_ROCK and not rocks[i].is_empty():
						away -= _nearest_width(rocks[i], foot)
					best = minf(best, away)
				known[node] = best
			nearest = minf(nearest, known[node])
		if nearest >= reach:
			continue
		for k in 3:
			var node: int = _geometry.top_triangles[t + k]
			vertices.append(_drawn[node])
			distances.append(Vector2(known[node], 0.0))
	return [vertices, distances]


# The line down the cliffs at the outline's corners, as [vertices, distances].
# `both_sides`: also on the cliff outside that meets there, so that a line on the
# very corner is seen from everywhere.
func _cliff_lines(tiles: Array, both_sides: bool, foreign := false) -> Array:
	var vertices := PackedVector3Array()
	var distances := PackedVector2Array()
	for found in outline_cliff_corners(tiles, _walls):
		var three: Array = found[0]
		if foreign and _unseen(three[2]):
			continue
		var pieces: Array = _wall_pieces(three[0], three[1])
		var outer := [_wall_pieces(three[0], three[2]), _wall_pieces(three[1], three[2])]
		# With cliffs on both outer sides the one between the tiles is seen anyway.
		if both_sides and (outer[0].is_empty() or outer[1].is_empty()):
			pieces = pieces + outer[0] + outer[1]
		for piece in pieces:
			var away: Array = piece["ends"].map(func(p): return p.distance_to(found[1]))
			if minf(away[0], away[1]) >= BORDER_REACH:
				continue
			for p in piece["points"]:
				vertices.append(p)
				distances.append(Vector2(away[0] if piece["left"].has(p) else away[1], 0.0))
	return [vertices, distances]


static func _nearest_width(rock: Array, at: Vector2) -> float:
	var nearest: Array = rock[0]
	for each in rock:
		if at.distance_squared_to(each[0]) < at.distance_squared_to(nearest[0]):
			nearest = each
	return nearest[1]


func _wall_pieces(a: Vector2i, b: Vector2i) -> Array:
	return _walls.get([a, b], _walls.get([b, a], []))


# How far the rock stands out over the tile's own ground at a cliff above it, by
# ground-plane places along that edge: [[place, width]]. Empty for other edges.
func _rock_over(tile: Vector2i, direction: int) -> Array:
	var other: Vector2i = tile + Ts08TerrainMathScript.NEIGHBOR_DELTAS[direction]
	var out := []
	if not _hex_index.has(other) or _elevations.get(other, 0) < _elevations.get(tile, 0):
		return out
	for piece in _wall_pieces(tile, other):
		for k in 2:
			out.append([piece["ends"][k], piece["backs"][k]])
	return out


# A tile of the map whose owner the viewer does not know.
func _unseen(tile: Vector2i) -> bool:
	return not _seen.is_empty() and _hex_index.has(tile) and not _seen.has(tile)


func _without_unseen(outline: Dictionary) -> Dictionary:
	var out := {}
	for tile in outline:
		var known: Array = outline[tile].filter(
			func(i): return not _unseen(tile + Ts08TerrainMathScript.NEIGHBOR_DELTAS[i]))
		if not known.is_empty():
			out[tile] = known
	return out


func _build_borders() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var distances := PackedVector2Array()
	var colors := PackedColorArray()
	var cliff := [PackedVector3Array(), PackedVector2Array()]
	var cliff_colors := PackedColorArray()
	for owner_id in _tiles_by_owner:
		var color: Color = UnitNameplateViewScript.owner_nameplate_accent_color(owner_id).srgb_to_linear()
		var outline := outline_edges(_tiles_by_owner[owner_id])
		if owner_id != _viewer:
			outline = _without_unseen(outline)
		for tile in outline:
			var key := "%s|%s" % [tile, outline[tile]]
			if not _border_cache.has(key):
				_border_cache[key] = _hex_surface(tile, outline[tile], BORDER_REACH, true)
			vertices.append_array(_border_cache[key][0])
			distances.append_array(_border_cache[key][1])
			var part := PackedColorArray()
			part.resize(_border_cache[key][0].size())
			part.fill(color)
			colors.append_array(part)
		var down := _cliff_lines(_tiles_by_owner[owner_id], true, owner_id != _viewer)
		cliff[0].append_array(down[0])
		cliff[1].append_array(down[1])
		var painted := PackedColorArray()
		painted.resize(down[0].size())
		painted.fill(color)
		cliff_colors.append_array(painted)
	return _mesh(cliff[0], cliff[1], cliff_colors, _mesh(vertices, distances, colors))


func _build_movement_area(tiles: Array) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var distances := PackedVector2Array()
	var outline := outline_edges(tiles)
	for tile in outline:
		var part := _hex_surface(tile, outline[tile], BORDER_REACH)
		vertices.append_array(part[0])
		distances.append_array(part[1])
	var down := _cliff_lines(tiles, false)
	return _mesh(down[0], down[1], PackedColorArray(), _mesh(vertices, distances))


func _build_city_area(tiles: Array) -> ArrayMesh:
	var vertices := PackedVector3Array()
	var distances := PackedVector2Array()
	var outline := outline_edges(tiles)
	for tile in tiles:
		var part := _hex_surface(tile, outline.get(tile, []), INF)
		vertices.append_array(part[0])
		distances.append_array(part[1])
	return _mesh(vertices, distances)


# Every hex has the same triangle layout, so which triangles touch an edge, and
# their distances, are worked out once and reused for the whole map.
func _build_grid() -> ArrayMesh:
	var corners := PackedInt32Array()
	var corner_distances := PackedVector2Array()
	var sample: Vector2i = _hex_index.keys()[0]
	var surface := _hex_surface(sample, range(6), INF)
	for t in range(0, TRIANGLES_PER_HEX * 3, 3):
		if minf(surface[1][t].x, minf(surface[1][t + 1].x, surface[1][t + 2].x)) < GRID_REACH:
			for k in 3:
				corners.append(t + k)
				corner_distances.append(surface[1][t + k])
	var vertices := PackedVector3Array()
	var distances := PackedVector2Array()
	for tile in _hex_index:
		var first: int = _hex_index[tile] * TRIANGLES_PER_HEX * 3
		for c in corners:
			vertices.append(_drawn[_geometry.top_triangles[first + c]])
		distances.append_array(corner_distances)
	return _mesh(vertices, distances)


# One surface, added to `mesh` when given.
static func _mesh(
	vertices: PackedVector3Array, distances: PackedVector2Array, colors := PackedColorArray(),
	mesh: ArrayMesh = null
) -> ArrayMesh:
	if vertices.is_empty():
		return mesh
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = distances
	if not colors.is_empty():
		arrays[Mesh.ARRAY_COLOR] = colors
	if mesh == null:
		mesh = ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# Drawn in the order grid, city area, border, movement area, route, selection, target.
func _make_layer(layer_name: String, kind: int) -> MeshInstance3D:
	var material := ShaderMaterial.new()
	material.shader = OVERLAY_SHADER
	material.set_shader_parameter("kind", kind)
	material.render_priority = [0, 2, 1, 3, 4, 5, 6][kind]
	var layer := MeshInstance3D.new()
	layer.name = layer_name
	layer.material_override = material
	layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(layer)
	return layer
