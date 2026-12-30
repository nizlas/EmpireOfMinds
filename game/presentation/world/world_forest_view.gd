# Placeholder forest on the 3D match terrain: simple firs, a trunk and green cones.
#
# Presentation only. A tile has trees exactly when the logical map says its
# ground_cover is forest; the trees never decide anything. A tile with a city shows
# none, to leave room for the buildings; its logical forest is unchanged.
#
# Every tree stands on a vertex of its own hex's terrain triangles, so it follows
# height and slope without sampling. Trees keep clear of the tile centre (units,
# markers) and of the hex edge (borders, grid). One MultiMesh, no collision: clicks
# go to the terrain as before.
extends MultiMeshInstance3D

const WorldMapScript = preload("res://domain/world/world_map.gd")
const WorldGroundOverlayScript = preload("res://presentation/world/world_ground_overlay.gd")
const HexWorldProjectionScript = preload("res://domain/world/hex_world_projection.gd")

const TREES_PER_TILE := 8
# Candidate places per tile (more than are used, so tiles look different).
const SPOTS := 18
const INNER_RADIUS := 0.42
const OUTER_RADIUS := 0.66
const TREE_HEIGHT := 0.40
const SINK := 0.02  # below ground, so no gap shows on a slope

var _transforms := {}  # forest tile -> Array[Transform3D]
var _bare_tiles := {}


func _init() -> void:
	name = "WorldForest"
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = _tree_mesh()


# `world` is a built TerrainWorld; same triangle layout as WorldGroundOverlay.
func attach(world) -> void:
	_transforms.clear()
	_bare_tiles.clear()
	if world.get("geometry") == null:
		return
	var coords: Array = world.world_map.tile_coords()
	var per_hex: int = WorldGroundOverlayScript.TRIANGLES_PER_HEX * 3
	if world.geometry.top_triangles.size() != coords.size() * per_hex:
		push_error("world_forest_view: unexpected terrain triangle layout")
		return
	var spots := _spot_corners(world.geometry, coords[0], per_hex)
	for i in coords.size():
		var tile: Vector2i = coords[i]
		if world.world_map.tile_at(tile.x, tile.y).ground_cover != WorldMapScript.GROUND_FOREST:
			continue
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(tile)
		var order := range(spots.size())
		var trees: Array[Transform3D] = []
		for n in mini(TREES_PER_TILE, order.size()):
			var corner: int = spots[order.pop_at(rng.randi_range(0, order.size() - 1))]
			var at: Vector3 = world.geometry.top_positions[world.geometry.top_triangles[i * per_hex + corner]]
			var size := rng.randf_range(0.75, 1.1)
			trees.append(Transform3D(
				Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3.ONE * size),
				at - Vector3.UP * SINK
			))
		_transforms[tile] = trees
	_rebuild()


# Tiles with a city are left bare. Rebuilds only when that set changes.
func set_cities(cities: Array) -> void:
	var bare := {}
	for city in cities:
		var tile := Vector2i(int(city["position"][0]), int(city["position"][1]))
		if _transforms.has(tile):
			bare[tile] = true
	if bare != _bare_tiles:
		_bare_tiles = bare
		_rebuild()


func trees_on(tile: Vector2i) -> Array:
	return [] if _bare_tiles.has(tile) else _transforms.get(tile, [])


func _rebuild() -> void:
	var all: Array = []
	for tile in _transforms:
		all.append_array(trees_on(tile))
	multimesh.instance_count = all.size()
	for i in all.size():
		multimesh.set_instance_transform(i, all[i])


# Every hex has the same triangle layout: the corners nearest to a ring of places
# are found once, on one hex, and reused for all.
static func _spot_corners(geometry, sample: Vector2i, per_hex: int) -> Array:
	var center := HexWorldProjectionScript.axial_to_world_xz(sample.x, sample.y)
	var out: Array = []
	for s in SPOTS:
		var radius: float = INNER_RADIUS if s % 2 == 0 else OUTER_RADIUS
		var wanted := center + Vector2.from_angle(TAU * s / SPOTS) * radius
		var best := -1
		var best_distance := INF
		for c in per_hex:
			var p: Vector3 = geometry.top_positions[geometry.top_triangles[c]]
			var d := wanted.distance_squared_to(Vector2(p.x, p.z))
			if d < best_distance:
				best_distance = d
				best = c
		out.append(best)
	return out


static func _tree_mesh() -> ArrayMesh:
	var mesh := ArrayMesh.new()
	# [bottom radius, top radius, height, base height] in units of TREE_HEIGHT.
	_add_cones(mesh, [[0.06, 0.05, 0.30, 0.0]], Color(0.30, 0.19, 0.10))
	_add_cones(mesh, [[0.27, 0.0, 0.50, 0.20], [0.21, 0.0, 0.40, 0.42], [0.14, 0.0, 0.32, 0.68]], Color(0.09, 0.27, 0.12))
	return mesh


static func _add_cones(mesh: ArrayMesh, parts: Array, color: Color) -> void:
	var tool := SurfaceTool.new()
	for part in parts:
		var cone := CylinderMesh.new()
		cone.bottom_radius = part[0] * TREE_HEIGHT
		cone.top_radius = part[1] * TREE_HEIGHT
		cone.height = part[2] * TREE_HEIGHT
		cone.radial_segments = 8
		cone.rings = 0
		tool.append_from(cone, 0, Transform3D(Basis(), Vector3.UP * (part[3] + part[2] * 0.5) * TREE_HEIGHT))
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 1.0
	tool.set_material(material)
	tool.commit(mesh)
