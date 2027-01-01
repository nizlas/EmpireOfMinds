# Territory borders, selected-city area and hex grid on the 3D match terrain.
#
# Presentation only. Territory is exactly the snapshot's city `owned_tiles`; a
# city without that field gets no border, and nothing is guessed here.
#
# Every overlay is made of COPIES of the terrain's own top-surface triangles
# (Ts08SurfaceGeometry), so it follows height and curvature exactly. Each hex
# has its own triangles, and across a cliff the two sides share no surface: a
# line lies on each side's own ground and nothing spans the gap. The shader
# draws lines from each vertex's ground distance to the outline (UV.x).
#
# - Realm border: per player the outline of the UNION of its cities' tiles,
#   drawn on the owned side only. Edges between the player's own cities, also
#   cliff edges, get none.
# - Selected city: a pale tint over that city's own tiles, no line.
# - Grid: each hex draws its half of the line along its six edges, so a shared
#   edge is one line. Built on first use, then only shown and hidden.
# - Map edge (PROTOTYPE, with world_surroundings.gd): a thin pale line along the
#   outline of all tiles, on the playable side.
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
const KIND_MAP_EDGE := 3
# Triangles farther than this from the outline hold no border pixels.
const BORDER_REACH := 0.25
const GRID_REACH := 0.05
const TRIANGLES_PER_HEX := (
	6 * Ts08TerrainMathScript.DEFAULT_SURFACE_SUBDIVISIONS
	* Ts08TerrainMathScript.DEFAULT_SURFACE_SUBDIVISIONS
)

var _geometry = null
var _drawn := PackedVector3Array()  # where the ground is drawn, by lattice node
var _hex_index := {}  # Vector2i -> position in the lattice's hex order
var _tiles_by_owner := {}
var _tiles_by_city := {}
var _border: MeshInstance3D = null
var _city: MeshInstance3D = null
var _grid: MeshInstance3D = null
var _map_edge: MeshInstance3D = null
var _shown_territory := {}
var _shown_city: Array = []
# "q,r|edge mask" -> [vertices, distances]; a new city rebuilds only its own hexes.
var _border_cache := {}


func _init() -> void:
	name = "WorldGroundOverlay"
	_grid = _make_layer("HexGrid", KIND_GRID)
	_city = _make_layer("SelectedCityArea", KIND_CITY)
	_border = _make_layer("RealmBorders", KIND_BORDER)
	_grid.visible = false
	_map_edge = _make_layer("MapEdge", KIND_MAP_EDGE)
	_map_edge.visible = false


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
	# PROTOTYPE: natural edges shift the drawn ground a little; lines follow it.
	var scenery = world.get("surroundings")
	_drawn = scenery.cliffs["drawn"] if scenery != null else world.geometry.top_positions
	_hex_index.clear()
	for i in coords.size():
		_hex_index[coords[i]] = i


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
	if _geometry == null:
		return
	if _tiles_by_owner != _shown_territory:
		_shown_territory = _tiles_by_owner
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


func set_map_edge_shown(shown: bool) -> void:
	if shown and _map_edge.mesh == null and _geometry != null:
		_map_edge.mesh = _build_map_edge()
	_map_edge.visible = shown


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
# owned hex that meets it, so the hex's own edges are enough.
func _hex_surface(tile: Vector2i, directions: Array, reach: float) -> Array:
	var vertices := PackedVector3Array()
	var distances := PackedVector2Array()
	if not _hex_index.has(tile):
		return [vertices, distances]
	var segments: Array = directions.map(func(i): return edge_segment(tile, i))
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
				for s in segments:
					best = minf(best, at.distance_to(Geometry2D.get_closest_point_to_segment(at, s[0], s[1])))
				known[node] = best
			nearest = minf(nearest, known[node])
		if nearest >= reach:
			continue
		for k in 3:
			var node: int = _geometry.top_triangles[t + k]
			vertices.append(_drawn[node])
			distances.append(Vector2(known[node], 0.0))
	return [vertices, distances]


func _build_borders() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var distances := PackedVector2Array()
	var colors := PackedColorArray()
	for owner_id in _tiles_by_owner:
		var color: Color = UnitNameplateViewScript.owner_nameplate_accent_color(owner_id).srgb_to_linear()
		var outline := outline_edges(_tiles_by_owner[owner_id])
		for tile in outline:
			var key := "%s|%s" % [tile, outline[tile]]
			if not _border_cache.has(key):
				_border_cache[key] = _hex_surface(tile, outline[tile], BORDER_REACH)
			vertices.append_array(_border_cache[key][0])
			distances.append_array(_border_cache[key][1])
			var part := PackedColorArray()
			part.resize(_border_cache[key][0].size())
			part.fill(color)
			colors.append_array(part)
	return _mesh(vertices, distances, colors)


func _build_map_edge() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var distances := PackedVector2Array()
	var outline := outline_edges(_hex_index.keys())
	for tile in outline:
		var part := _hex_surface(tile, outline[tile], BORDER_REACH)
		vertices.append_array(part[0])
		distances.append_array(part[1])
	return _mesh(vertices, distances)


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


static func _mesh(
	vertices: PackedVector3Array, distances: PackedVector2Array, colors := PackedColorArray()
) -> ArrayMesh:
	if vertices.is_empty():
		return null
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = distances
	if not colors.is_empty():
		arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# Drawn in the order grid, map edge, city area, border.
func _make_layer(layer_name: String, kind: int) -> MeshInstance3D:
	var material := ShaderMaterial.new()
	material.shader = OVERLAY_SHADER
	material.set_shader_parameter("kind", kind)
	material.render_priority = [0, 2, 1, 0][kind]
	var layer := MeshInstance3D.new()
	layer.name = layer_name
	layer.material_override = material
	layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(layer)
	return layer
