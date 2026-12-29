# N8a world-city presentation: renders authoritative snapshot-v3 cities at
# the N4 tile anchors using the modular Ancient Era city visual catalog.
#
# Contract (locked):
# - The server snapshot is the only gameplay truth: each city row is exactly
#   {"id", "owner_id", "position": [q, r], "name"} (+ optional current_project
#   after N8b) and this view reconciles ONE stable Node3D root per city,
#   keyed by exact city id.
# - The city root stays exactly at TerrainWorld.tile_anchors[tile] (center pin).
#   Never an origin fallback, never a recomputed axial anchor, never a
#   raycast for the city root. Missing anchors fail closed (city skipped).
# - Hierarchy (one slot per WorldCityVisualCatalog.CITY_GROUP entry: main
#   building, house, storage; created once per city, only repositioned later):
#     City_<id>                         (at tile center; upright)
#       LayoutRoot                      (deterministic hex-aligned yaw)
#         <X>Slot                       (offset XZ; Y = foundation underside)
#           <X>Building                 (scale; entrance faces city center)
#             imported GLB
# - Height per building comes from WorldCityBuildingPlacement: upright, floor
#   above the ground at the walls, foundation into the ground.
# - The group is a look, not gameplay: it does not mean the city owns three
#   buildings.
# - Visual assets come from WorldCityVisualCatalog — NOT from
#   warrior_3d_unit_experiment / ancient_village. Authored GLB textures are
#   preserved. No selection, legality, production UI, or gameplay changes.
class_name WorldCitiesView
extends Node3D

const WorldCityVisualCatalogScript = preload("res://presentation/world/world_city_visual_catalog.gd")
const BuildingPlacementScript = preload("res://presentation/world/world_city_building_placement.gd")

# Shared by every building of the group. Previous tuned scale was 0.35; keep
# exactly 80% of that value.
const MAIN_BUILDING_SCALE := 0.35 * 0.8
# Six hex-aligned yaw steps (degrees) for deterministic production facing.
const HEX_YAW_STEP_DEG := 60.0
# Authored entrance axis of every building in the group: the doorway is on +Z.
const MAIN_BUILDING_ENTRANCE_LOCAL := Vector3(0.0, 0.0, 1.0)

const LAYOUT_ROOT_NAME := "LayoutRoot"

var _tile_anchors: Dictionary = {}
var _anchors_ready := false
var _cities: Array = []
var _cities_ready := false
var _root_by_city_id: Dictionary = {}
var _name_by_city_id: Dictionary = {}
var _scene_by_path: Dictionary = {}
var _placement_by_city_id: Dictionary = {}
var _surface_sampler = null


func set_surface_sampler(sampler) -> void:
	_surface_sampler = sampler
	_reconcile()


func has_surface_sampler() -> bool:
	return _surface_sampler != null


func set_tile_anchors(anchors: Dictionary) -> void:
	_tile_anchors = anchors
	_anchors_ready = not anchors.is_empty()
	_reconcile()


func apply_snapshot_cities(cities: Array) -> void:
	_cities = cities.duplicate(true)
	_cities_ready = true
	_reconcile()


func city_count() -> int:
	return _root_by_city_id.size()


func city_ids() -> Array:
	var ids: Array = _root_by_city_id.keys()
	ids.sort()
	return ids


func root_for_city(city_id: int) -> Node3D:
	return _root_by_city_id.get(city_id) as Node3D


func name_for_city(city_id: int) -> String:
	return str(_name_by_city_id.get(city_id, ""))


func layout_root_for_city(city_id: int) -> Node3D:
	var root := root_for_city(city_id)
	if root == null:
		return null
	return root.get_node_or_null(LAYOUT_ROOT_NAME) as Node3D


# Compatibility alias — LayoutRoot is the city yaw / modular layout root.
func visual_root_for_city(city_id: int) -> Node3D:
	return layout_root_for_city(city_id)


func main_building_slot_for_city(city_id: int) -> Node3D:
	return building_slot_for_city(city_id, "main")


func main_building_for_city(city_id: int) -> Node3D:
	return building_for_city(city_id, "main")


# `building_id` is a WorldCityVisualCatalog.CITY_GROUP id: main, house, storage.
func building_slot_for_city(city_id: int, building_id: String) -> Node3D:
	var layout := layout_root_for_city(city_id)
	for spec in WorldCityVisualCatalogScript.CITY_GROUP:
		if layout != null and spec["id"] == building_id:
			return layout.get_node_or_null(str(spec["slot_name"])) as Node3D
	return null


func building_for_city(city_id: int, building_id: String) -> Node3D:
	var slot := building_slot_for_city(city_id, building_id)
	return slot.get_child(0) as Node3D if slot != null else null


# Last WorldCityBuildingPlacement result for one building, or {}.
func placement_for_city(city_id: int, building_id: String) -> Dictionary:
	return (_placement_by_city_id.get(city_id, {}) as Dictionary).get(building_id, {})


static func main_building_slot_local_offset() -> Vector3:
	return WorldCityVisualCatalogScript.CITY_GROUP[0]["slot_offset"]


static func main_building_facing_center_yaw_rad() -> float:
	return facing_center_yaw_rad(main_building_slot_local_offset())


# Layout-local Y yaw that aims the authored +Z entrance from a slot at the city
# center: rotate_y(yaw) * (0,0,1) = (sin(yaw), 0, cos(yaw)).
static func facing_center_yaw_rad(slot_offset: Vector3) -> float:
	if Vector2(slot_offset.x, slot_offset.z).length_squared() < 1e-12:
		return 0.0
	return atan2(-slot_offset.x, -slot_offset.z)


# World-XZ unit vector of the authored entrance after the MainBuilding basis.
static func entrance_facing_world_xz(main_building: Node3D) -> Vector3:
	if main_building == null:
		return Vector3.ZERO
	var basis := main_building.global_transform.basis.orthonormalized()
	var facing: Vector3 = basis * MAIN_BUILDING_ENTRANCE_LOCAL
	facing.y = 0.0
	if facing.length_squared() < 1e-12:
		return Vector3.ZERO
	return facing.normalized()


# Stable hex-aligned yaw from city id (0/60/120/180/240/300°). No randomness.
static func deterministic_city_yaw_rad(city_id: int) -> float:
	var step := posmod(city_id - 1, 6)
	return deg_to_rad(float(step) * HEX_YAW_STEP_DEG)


# Aggregate AABB of all MeshInstance3D descendants in `relative_to` local space
# (uses the child transform chain only — does not apply relative_to.scale).
# Returns {"ok": bool, "aabb": AABB}. ok=false when no mesh bounds exist.
static func aggregate_mesh_aabb_local(relative_to: Node3D) -> Dictionary:
	var first := true
	var out := AABB()
	var stack: Array = []
	for child in relative_to.get_children():
		stack.append({"node": child, "xf": Transform3D.IDENTITY})
	while not stack.is_empty():
		var entry: Dictionary = stack.pop_back()
		var node: Node = entry["node"]
		var parent_xf: Transform3D = entry["xf"]
		var xf := parent_xf
		if node is Node3D:
			xf = parent_xf * (node as Node3D).transform
		if node is MeshInstance3D:
			var mi := node as MeshInstance3D
			var local := mi.get_aabb()
			var corners: Array[Vector3] = [
				xf * local.position,
				xf * (local.position + Vector3(local.size.x, 0, 0)),
				xf * (local.position + Vector3(0, local.size.y, 0)),
				xf * (local.position + Vector3(0, 0, local.size.z)),
				xf * (local.position + Vector3(local.size.x, local.size.y, 0)),
				xf * (local.position + Vector3(local.size.x, 0, local.size.z)),
				xf * (local.position + Vector3(0, local.size.y, local.size.z)),
				xf * (local.position + local.size),
			]
			for c in corners:
				if first:
					out = AABB(c, Vector3.ZERO)
					first = false
				else:
					out = out.expand(c)
		for child2 in node.get_children():
			stack.append({"node": child2, "xf": xf})
	if first:
		return {"ok": false, "aabb": AABB()}
	return {"ok": true, "aabb": out}


func _reconcile() -> void:
	if not _anchors_ready or not _cities_ready:
		return
	var active_ids: Dictionary = {}
	for row_variant in _cities:
		if typeof(row_variant) != TYPE_DICTIONARY:
			push_error("world_cities_view: snapshot city row is not an object")
			continue
		var row: Dictionary = row_variant
		var city_id := int(row.get("id", -1))
		var pos_variant = row.get("position", null)
		if city_id < 0 or typeof(pos_variant) != TYPE_ARRAY or (pos_variant as Array).size() != 2:
			push_error("world_cities_view: malformed snapshot city row (id=%d)" % city_id)
			continue
		var pos: Array = pos_variant
		var key := Vector2i(int(pos[0]), int(pos[1]))
		if not _tile_anchors.has(key):
			push_error(
				"world_cities_view: no tile anchor for city %d at (%d, %d) — snapshot/anchor contract violation, city not rendered"
				% [city_id, key.x, key.y]
			)
			continue
		var anchor: Vector3 = _tile_anchors[key]
		var root: Node3D = _root_by_city_id.get(city_id) as Node3D
		if root == null:
			root = _create_city_root(city_id)
			if root == null:
				continue
		root.position = anchor
		# Keep the city root upright — never inherit terrain pitch/roll.
		root.rotation = Vector3.ZERO
		_apply_layout_placement(root, city_id, anchor)
		_name_by_city_id[city_id] = str(row.get("name", ""))
		active_ids[city_id] = true
	for stale_key in _root_by_city_id.keys():
		var stale_id := int(stale_key)
		if active_ids.has(stale_id):
			continue
		var stale_root: Node = _root_by_city_id[stale_id] as Node
		if stale_root != null:
			stale_root.queue_free()
		_root_by_city_id.erase(stale_id)
		_name_by_city_id.erase(stale_id)
		_placement_by_city_id.erase(stale_id)


func _apply_layout_placement(root: Node3D, city_id: int, anchor: Vector3) -> void:
	var layout := root.get_node_or_null(LAYOUT_ROOT_NAME) as Node3D
	if layout == null:
		return
	var city_yaw := deterministic_city_yaw_rad(city_id)
	layout.rotation = Vector3(0.0, city_yaw, 0.0)
	var placements := {}
	for spec in WorldCityVisualCatalogScript.CITY_GROUP:
		var slot := layout.get_node_or_null(str(spec["slot_name"])) as Node3D
		if slot == null:
			continue
		var offset: Vector3 = spec["slot_offset"]
		var placed: Dictionary = BuildingPlacementScript.solve(
			_surface_sampler,
			anchor + offset.rotated(Vector3.UP, city_yaw),
			city_yaw + facing_center_yaw_rad(offset),
			MAIN_BUILDING_SCALE,
			float(spec["floor_height"]),
			spec["walls_xz"],
			spec["foundation_xz"]
		)
		if _surface_sampler != null and int(placed["samples"]) == 0:
			push_error(
				"world_cities_view: no surface sample under %s of city %d — using center-pin height"
				% [spec["id"], city_id]
			)
		slot.position = Vector3(offset.x, float(placed["underside_y"]) - anchor.y, offset.z)
		slot.rotation = Vector3.ZERO
		placements[spec["id"]] = placed
	if placements != _placement_by_city_id.get(city_id, {}):
		_placement_by_city_id[city_id] = placements
		_log_placement(city_id, placements)


func _log_placement(city_id: int, placements: Dictionary) -> void:
	for building_id in placements:
		var p: Dictionary = placements[building_id]
		print(
			"world_cities_view: city %d %s floor=%.3f underside=%.3f ground=%.3f..%.3f%s"
			% [
				city_id, building_id, p["floor_y"], p["underside_y"], p["ground_min"], p["ground_max"],
				" — FOUNDATION TOO SHORT by %.3f" % p["gap"] if float(p["gap"]) > 0.0 else "",
			]
		)


func _create_city_root(city_id: int) -> Node3D:
	var root := Node3D.new()
	root.name = "City_%d" % city_id
	var layout_root := Node3D.new()
	layout_root.name = LAYOUT_ROOT_NAME
	layout_root.rotation = Vector3(0.0, deterministic_city_yaw_rad(city_id), 0.0)
	root.add_child(layout_root)
	for spec in WorldCityVisualCatalogScript.CITY_GROUP:
		var slot := _create_building_slot(spec, city_id)
		if slot != null:
			layout_root.add_child(slot)
	if layout_root.get_child_count() == 0:
		root.free()
		return null
	add_child(root)
	_root_by_city_id[city_id] = root
	return root


# One slot with its scaled, center-facing building whose lowest mesh point is at
# the slot origin. Null (and a visible error) when the asset cannot be placed;
# the city's other buildings still show.
func _create_building_slot(spec: Dictionary, city_id: int) -> Node3D:
	var scene := _load_building_scene(str(spec["scene_path"]))
	if scene == null:
		return null
	var building := Node3D.new()
	building.name = str(spec["building_name"])
	building.add_child(scene.instantiate())
	var bounds: Dictionary = aggregate_mesh_aabb_local(building)
	if not bounds["ok"]:
		push_error(
			"world_cities_view: %s for city %d has no MeshInstance3D AABB — refusing origin-based placement"
			% [spec["id"], city_id]
		)
		building.free()
		return null
	var offset: Vector3 = spec["slot_offset"]
	# Preserve authored GLB textures — do not apply unit matte retreatment.
	building.scale = Vector3.ONE * MAIN_BUILDING_SCALE
	building.rotation = Vector3(0.0, facing_center_yaw_rad(offset), 0.0)
	building.position = Vector3(0.0, -(bounds["aabb"] as AABB).position.y * MAIN_BUILDING_SCALE, 0.0)
	var slot := Node3D.new()
	slot.name = str(spec["slot_name"])
	slot.position = offset
	slot.add_child(building)
	return slot


func _load_building_scene(path: String) -> PackedScene:
	if not _scene_by_path.has(path):
		_scene_by_path[path] = load(path) as PackedScene if ResourceLoader.exists(path) else null
		if _scene_by_path[path] == null:
			push_error("world_cities_view: city building scene missing or unloadable: %s" % path)
	return _scene_by_path[path] as PackedScene
