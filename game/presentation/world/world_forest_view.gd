# Forest on the 3D match terrain: one spruce model, repeated.
#
# Presentation only. A tile has trees exactly when the logical map says its
# ground_cover is forest; the trees never decide anything. A tile with a city shows
# none, to leave room for the buildings; its logical forest is unchanged.
#
# Every tree stands on a vertex of its own hex's terrain triangles, so it follows
# height and slope without sampling. Trees keep clear of the tile centre (units,
# markers) and of the hex edge (borders, grid). No collision: clicks go to the
# terrain as before.
#
# Trees are drawn in groups, one MultiMesh per forest tile (_group_of), all sharing
# one mesh and material. Godot culls each group and picks its level of detail by
# itself, from the group's own box, so nothing runs per frame here. The levels are
# made when the model is imported (spruce_import.gd).
extends Node3D

const WorldMapScript = preload("res://domain/world/world_map.gd")
const WorldGroundOverlayScript = preload("res://presentation/world/world_ground_overlay.gd")
const HexWorldProjectionScript = preload("res://domain/world/hex_world_projection.gd")

const SPRUCE := preload("res://assets/prototype/3d/nature/spruce/spruce.glb")

const TREES_PER_TILE := 8
# Candidate places per tile (more than are used, so tiles look different).
const SPOTS := 18
const INNER_RADIUS := 0.42
const OUTER_RADIUS := 0.66
const TREE_HEIGHT := 0.40
const SINK := 0.02  # below ground, so no gap shows on a slope
# Keeps the spruce's levels of detail twice as far out as Godot's default (1.0), so
# trees around a city stay full at normal zoom. Provisional, for this model only.
const SPRUCE_LOD_BIAS := 2.0

# Model space -> a tree TREE_HEIGHT tall with the foot of its trunk at the origin.
var _model := Transform3D()
var _mesh: Mesh
var _groups := {}  # group key -> MultiMeshInstance3D
var _transforms := {}  # forest tile -> Array[Transform3D]
var _bare_tiles := {}


func _init() -> void:
	name = "WorldForest"
	_use_model()


# `world` is a built TerrainWorld; same triangle layout as WorldGroundOverlay.
func attach(world) -> void:
	for group in _groups.values():
		group.free()
	_groups.clear()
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
	_draw_groups(_transforms.keys())


# Tiles with a city are left bare. Redraws only the groups where that changed.
func set_cities(cities: Array) -> void:
	var bare := {}
	for city in cities:
		var tile := Vector2i(int(city["position"][0]), int(city["position"][1]))
		if _transforms.has(tile):
			bare[tile] = true
	var changed := []
	for tile in _transforms:
		if bare.has(tile) != _bare_tiles.has(tile):
			changed.append(tile)
	_bare_tiles = bare
	_draw_groups(changed)


func trees_on(tile: Vector2i) -> Array:
	return [] if _bare_tiles.has(tile) else _transforms.get(tile, [])


# How trees are grouped for drawing: one group per tile. Larger groups only need
# another key here; the map and the rules know nothing about it.
static func _group_of(tile: Vector2i) -> Vector2i:
	return tile


# (Re)draws the groups that contain `tiles`.
func _draw_groups(tiles: Array) -> void:
	var trees := {}
	for tile in tiles:
		trees[_group_of(tile)] = []
	for tile in _transforms:
		if trees.has(_group_of(tile)):
			trees[_group_of(tile)].append_array(trees_on(tile))
	for key in trees:
		if not _groups.has(key):
			_groups[key] = _new_group()
		var group: MultiMeshInstance3D = _groups[key]
		# The node carries the model's scale: Godot ignores the instances' own scale
		# when it picks a level of detail.
		var to_group := group.transform.affine_inverse()
		group.visible = not trees[key].is_empty()
		group.multimesh.instance_count = trees[key].size()
		for i in trees[key].size():
			group.multimesh.set_instance_transform(i, to_group * trees[key][i] * _model)


func _new_group() -> MultiMeshInstance3D:
	var group := MultiMeshInstance3D.new()
	group.transform.basis = _model.basis
	group.lod_bias = SPRUCE_LOD_BIAS
	group.multimesh = MultiMesh.new()
	group.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	group.multimesh.mesh = _mesh
	add_child(group)
	return group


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


# The imported mesh and material are shared by every tree.
func _use_model() -> void:
	var scene := SPRUCE.instantiate()
	var part: MeshInstance3D = scene.find_children("*", "MeshInstance3D", true, false)[0]
	_mesh = part.mesh
	scene.free()
	var box := _mesh.get_aabb()
	var size := TREE_HEIGHT / box.size.y
	_model = Transform3D(Basis().scaled(Vector3.ONE * size), Vector3.DOWN * box.position.y * size)
