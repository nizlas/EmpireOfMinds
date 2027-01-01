# Headless: godot --headless --path game -s res://cloud/tests/test_world_ground_overlay.gd
#
# Territory borders, selected-city area and hex grid in the real match scene on
# the real reference terrain: the outline is the union per player, lies on the
# owned side and on the terrain's own surface, and goes down a cliff between two
# owned tiles on the shown rock; the movement area is the served tiles; the grid
# toggles by button and G without touching the map, the turn or the borders.
#
# The ground is drawn a little shifted near cliffs and the map's edge
# (world_rock_walls.gd). Every overlay point must be a point of the ground that is
# shown; it is then checked at that point's own place on the exact hex map.
#
# Requires the built GDExtension (from repo root): .\scripts\build-native.ps1
extends SceneTree

const OverlayScript = preload("res://presentation/world/world_ground_overlay.gd")
const HexWorldProjectionScript = preload("res://domain/world/hex_world_projection.gd")
const WorldMapScript = preload("res://domain/world/world_map.gd")
const REFERENCE_HASH := "9bbe85dbe71b6b94f1c1c69ca514ae4f133f0d3f07a37a024e705abe17fe8326"

# As the server hands them out on the reference map; 1 and 2 touch.
const CAPITAL := [[1, 1], [2, 1], [2, 0], [1, 0], [0, 1], [0, 2], [1, 2]]
const SECOND := [[3, 1], [4, 0], [3, 0], [2, 2], [3, 2], [4, 1]]
const ENEMY := [[2, 14], [3, 14], [3, 13], [2, 13]]

var _total := 0
var _fails := 0
var _home := {}  # point of the shown ground -> its place on the hex map


# The production scene without its network boot.
class Match extends "res://cloud/world_play/cloud_world_play.gd":
	func _ready() -> void:
		_build_status_ui()


func _init() -> void:
	call_deferred("_run")


func _snapshot(cities: Array) -> Dictionary:
	return {
		"match_id": "m", "schema_version": 3, "match_kind": "world_map", "revision": 1,
		"map": {"map_id": "handdrawn_test_map_full_01", "schema_version": 1, "content_hash": REFERENCE_HASH},
		"turn_state": {"players": [0, 1], "current_index": 0, "turn_number": 1},
		"units": [], "cities": cities,
	}


func _city(id: int, owner_id: int, tiles) -> Dictionary:
	var row := {"id": id, "owner_id": owner_id, "position": [1, 1] if tiles == null else tiles[0], "name": "C%d" % id, "current_project": null}
	if tiles != null:
		row["owned_tiles"] = tiles
	return row


func _run() -> void:
	root.size = Vector2i(1600, 960)
	_test_outline()
	var scene := Match.new()
	root.add_child(scene)
	_check(scene.bootstrap_from_snapshot(_snapshot([])), "the match scene builds")
	var shown: PackedVector3Array = scene.world.get_node("TopSurface").mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for i in shown.size():
		_home[shown[i]] = scene.world.geometry.top_positions[i]
	_check(_home.size() == shown.size(), "every point of the shown ground has one place on the map")
	var overlay = scene.ground_overlay
	var border: MeshInstance3D = overlay.get_node("RealmBorders")
	var area: MeshInstance3D = overlay.get_node("SelectedCityArea")
	_check(border.mesh == null and area.mesh == null, "no city: no border")
	scene._apply_authoritative_snapshot(_snapshot([_city(9, 0, null)]))
	_check(border.mesh == null, "a city without served territory gets no invented border")

	var cities := [_city(1, 0, CAPITAL), _city(2, 0, SECOND), _city(3, 1, ENEMY)]
	scene._apply_authoritative_snapshot(_snapshot(cities))
	_test_border(scene.world, border.mesh)

	# Seen land of a foreign city that itself is not seen: in its owner's colour.
	var view := _snapshot(cities.slice(0, 2))
	view["knowledge"] = [{"player_id": 0, "seen": [], "last_seen": [
		{"tile": [2, 13], "owner_id": 1, "city_id": 3}, {"tile": [1, 1], "owner_id": 0, "city_id": 1}]}]
	scene._apply_authoritative_snapshot(view)
	_check(_hexes(border.mesh).has(Vector2i(2, 13)) and overlay._tiles_by_owner[1] == [Vector2i(2, 13)], "seen land of an unseen city has its border")
	_check(overlay._tiles_by_owner[0].size() == CAPITAL.size() + SECOND.size(), "and no tile counts twice")
	# (2, 12) is seen and free, (2, 14) is not seen: the border is drawn toward the first only.
	view["knowledge"][0]["seen"] = [[2, 13], [2, 12]]
	scene._apply_authoritative_snapshot(view)
	var line: Array = border.mesh.surface_get_arrays(0)
	for side in [[2, true, "has its line"], [5, false, "is left open"]]:
		var edge := OverlayScript.edge_segment(Vector2i(2, 13), side[0])
		var away := _nearest_uv(_homes(border.mesh), line[Mesh.ARRAY_TEX_UV], (edge[0] + edge[1]) * 0.5)
		_check((away < 0.001) == side[1], "a foreign border toward %s land %s" % ["seen" if side[1] else "unseen", side[2]])
	# What the server tells of the border further on: (2, 14) belongs to it, (3, 13) not.
	view["knowledge"][0]["border_beyond"] = [{"tile": [2, 14], "owner_id": 1}, {"tile": [3, 13], "owner_id": null}]
	scene._apply_authoritative_snapshot(view)
	_check(overlay._tiles_by_owner[1] == [Vector2i(2, 13), Vector2i(2, 14)], "the realm goes on into the unseen land")
	var true_line := {Vector2i(2, 13): [0, 2], Vector2i(2, 14): [1]}
	_check(overlay._without_unseen(OverlayScript.outline_edges(overlay._tiles_by_owner[1])) == true_line, "its border is drawn where both sides are known")
	_check(not overlay._hex_index.has(Vector2i(2, 16)) and overlay._without_unseen({Vector2i(2, 15): [5]}) == {Vector2i(2, 15): [5]}, "the end of the map is known")
	scene._apply_authoritative_snapshot(_snapshot(cities))

	scene.interaction.select_city(2)
	scene._refresh_interaction_ui()
	var border_before = border.mesh
	_check(_hexes(area.mesh) == _tiles(SECOND), "the selected city's area is its own tiles only")
	scene.interaction.clear_selection()
	scene._refresh_interaction_ui()
	_check(area.mesh == null and border.mesh == border_before, "deselecting clears the area, not the border")

	_test_cliff_lines(scene, overlay)
	_test_movement_area(scene, overlay)
	_test_selection(overlay)
	await _test_grid(scene, overlay, border)
	print("test_world_ground_overlay: %s (%d checks)" % ["OK" if _fails == 0 else "FAILED", _total])
	quit(1 if _fails > 0 else 0)


func _test_outline() -> void:
	var one := OverlayScript.outline_edges(_tiles(CAPITAL))
	_check(not one.has(Vector2i(1, 1)) and _edge_count(one) == 18, "one full city: 18 outer edges, none at the centre")
	var both := OverlayScript.outline_edges(_tiles(CAPITAL) + _tiles(SECOND))
	var apart := 18 + _edge_count(OverlayScript.outline_edges(_tiles(SECOND)))
	_check(_edge_count(both) < apart, "edges between two own cities disappear")


# Every border triangle is a terrain triangle inside an owned hex, and the
# drawn line reaches exactly the outline.
func _test_border(world, mesh: ArrayMesh) -> void:
	var arrays := mesh.surface_get_arrays(0)
	var vertices := _homes(mesh)
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var terrain := {}
	for t in range(0, world.geometry.top_triangles.size(), 3):
		terrain[_triangle_key(world.geometry.top_positions, world.geometry.top_triangles, t)] = true
	var on_terrain := true
	for t in range(0, vertices.size(), 3):
		on_terrain = on_terrain and terrain.has("%v%v%v" % [vertices[t], vertices[t + 1], vertices[t + 2]])
	_check(on_terrain, "the border lies on the terrain's own triangles")
	var realm := _tiles(CAPITAL) + _tiles(SECOND)
	var hexes := _hexes(mesh)
	_check(hexes.all(func(h): return h in realm or h in _tiles(ENEMY)), "the border stays on the owned side")
	_check(not Vector2i(1, 1) in hexes, "nothing is drawn around an inner hex")
	# Shared edge of the two own cities: its middle has no line.
	var shared := OverlayScript.edge_segment(Vector2i(2, 1), 0)
	var middle := (shared[0] + shared[1]) * 0.5
	var outer := OverlayScript.edge_segment(Vector2i(1, 0), 2)
	var outer_middle := (outer[0] + outer[1]) * 0.5
	_check(_nearest_uv(vertices, uv, middle) > 0.2, "no border between two own cities")
	_check(_nearest_uv(vertices, uv, outer_middle) < 0.001, "the line starts exactly on the outer hex edge")


# A realm with a cliff inside it: at each place where the outline passes from the
# upper to the lower tile the line runs from one ground to the other, on the rock.
func _test_cliff_lines(scene, overlay) -> void:
	var tiles := _tiles([[4, 6], [5, 6], [5, 5], [4, 5], [3, 6], [3, 7], [4, 7]])
	var walls: Dictionary = scene.world.surroundings.cliffs["walls"]
	var corners := OverlayScript.outline_cliff_corners(tiles, walls)
	_check(corners.size() == 4, "the realm's outline crosses a cliff in four places (%d)" % corners.size())
	var rock := {}
	for p in scene.world.get_node("RockCliffs").mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		rock[p] = true
	for both_sides in [true, false]:
		var down: Array = overlay._cliff_lines(tiles, both_sides)
		_check(Array(down[0]).all(func(p): return rock.has(p)), "the line down a cliff lies on the shown rock")
		for found in corners:
			# Sides of drawn triangles that lie on the corner itself, as [low, high].
			var sides := []
			for t in range(0, down[0].size(), 3):
				var at := PackedFloat32Array()
				for i in range(t, t + 3):
					if down[1][i].x < 0.001 and Vector2(down[0][i].x, down[0][i].z).distance_to(found[1]) < 0.3:
						at.append(down[0][i].y)
				if at.size() > 1:
					at.sort()
					sides.append([at[0], at[-1]])
			sides.sort()
			var heights := [found[0][0], found[0][1]].map(func(t): return _ground_near(scene.world, t, found[1]))
			var reached: float = heights.min()
			for side in sides:
				if side[0] <= reached + 0.0001:
					reached = maxf(reached, side[1])
			_check(
				reached >= heights.max() - 0.0001,
				"the line runs unbroken from the upper ground to the lower at %s" % found[1]
			)
	_check(OverlayScript.outline_cliff_corners(scene.world.world_map.tile_coords(), walls).all(
		func(found): return not scene.world.world_map.has_tile_coord(found[0][2])), "no line down a cliff inside the realm")


# Height of the shown ground of `tile` at one of its corners.
func _ground_near(world, tile: Vector2i, corner: Vector2) -> float:
	var first: int = world.world_map.tile_coords().find(tile) * OverlayScript.TRIANGLES_PER_HEX * 3
	var best := Vector3.INF
	var height := 0.0
	for i in range(first, first + OverlayScript.TRIANGLES_PER_HEX * 3):
		var node: int = world.geometry.top_triangles[i]
		var p: Vector3 = world.geometry.top_positions[node]
		if Vector2(p.x, p.z).distance_to(corner) < Vector2(best.x, best.z).distance_to(corner):
			best = p
			height = world.surroundings.cliffs["drawn"][node].y
	return height


func _test_movement_area(scene, overlay) -> void:
	_check(overlay.get_node_or_null("MapEdge") == null, "no line along the map's edge")
	var layer: MeshInstance3D = overlay.get_node("MovementArea")
	_check(layer.mesh == null, "no movement area without a selected unit")
	overlay.set_movement_area(_tiles(CAPITAL))
	_check(_hexes(layer.mesh) == _tiles(CAPITAL.slice(1)), "the line stays on the area's outer tiles")
	overlay.set_movement_area([])
	_check(layer.mesh == null, "the area goes away with the selection")


func _test_selection(overlay) -> void:
	var layer: MeshInstance3D = overlay.get_node("SelectionRing")
	_check(layer.mesh == null, "no ring without a selection")
	overlay.set_selected_tile(_tiles(CAPITAL)[0])
	_check(_hexes(layer.mesh) == [_tiles(CAPITAL)[0]], "the ring lies on the selected tile's own ground")
	overlay._process(1.0)
	_check(layer.material_override.get_shader_parameter("ring_shown") == 1.0, "and lights up")
	overlay.set_selected_tile(_tiles(CAPITAL)[1])
	_check(layer.material_override.get_shader_parameter("ring_shown") == 0.0, "anew on another tile")
	var target: MeshInstance3D = overlay.get_node("TargetRing")
	_check(target.mesh == null, "no target ring until one is pointed at")
	overlay.set_target_tile(_tiles(CAPITAL)[2])
	_check(_hexes(target.mesh) == [_tiles(CAPITAL)[2]] and _hexes(layer.mesh) == [_tiles(CAPITAL)[1]], "the target has its own ring")
	overlay.set_target_tile(null)
	_check(target.mesh == null and layer.mesh != null, "which goes away alone")
	overlay.set_selected_tile(null)
	_check(layer.mesh == null, "the ring goes away with the selection")


func _test_grid(scene, overlay, border: MeshInstance3D) -> void:
	var button: Button = scene.get_node("WorldPlayStatus/GridButton")
	var grid: MeshInstance3D = overlay.get_node("HexGrid")
	var picks := []
	scene.world.terrain_picked.connect(func(p): picks.append(p))
	var top_mesh = scene.world.get_node("TopSurface").mesh
	_check(not grid.visible and grid.mesh == null, "the grid is off from the start")
	_check(button.tooltip_text.contains("(G)"), "the tooltip names the shortcut")

	for pressed in [true, false]:
		var click := InputEventMouseButton.new()
		click.position = button.get_global_rect().get_center()
		click.global_position = click.position
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = pressed
		root.push_input(click, true)
	await physics_frame
	await physics_frame
	_check(grid.visible and picks.is_empty(), "the button shows the grid and picks no tile")
	var grid_mesh = grid.mesh
	_test_cliff(scene.world, grid_mesh)
	await _key(KEY_G)
	_check(not grid.visible and not button.button_pressed and border.visible, "G hides the grid, the border stays")
	await _key(KEY_G)
	_check(grid.visible and grid.mesh == grid_mesh, "G shows the same grid again without a rebuild")
	_check(scene.world.get_node("TopSurface").mesh == top_mesh, "the terrain is untouched")
	await _key(KEY_G, true)
	_check(grid.visible, "Ctrl+G does nothing")

	var field := LineEdit.new()
	root.add_child(field)
	field.grab_focus()
	field.edit()
	await _key(KEY_G)
	_check(grid.visible, "typing in a text field does not toggle")
	field.queue_free()
	await process_frame
	scene._tech_tree_overview.open()
	await _key(KEY_G)
	_check(grid.visible, "the open tech tree keeps the key")
	scene._tech_tree_overview.close()
	_check(overlay.find_children("*", "CollisionObject3D", true, false).is_empty(), "nothing can catch a map click")


# At the middle of a cliff edge the grid lies on both sides at their own height,
# and no grid triangle is steeper than the terrain by spanning the gap.
func _test_cliff(world, mesh: ArrayMesh) -> void:
	var vertices := _homes(mesh)
	var terrain := {}
	for p in world.geometry.top_positions:
		terrain[p] = true
	var all_on := true
	for v in vertices:
		all_on = all_on and terrain.has(v)
	_check(all_on, "every grid point is a terrain surface point")
	for edge in world.world_map.all_edges():
		if edge.transition != WorldMapScript.EDGE_CLIFF:
			continue
		var direction := OverlayScript.Ts08TerrainMathScript.NEIGHBOR_DELTAS.find(edge.tile_b - edge.tile_a)
		var s := OverlayScript.edge_segment(edge.tile_a, direction)
		var middle := (s[0] + s[1]) * 0.5
		var heights := {}
		for v in vertices:
			if Vector2(v.x, v.z).distance_to(middle) < 0.001:
				heights[v.y] = true
		_check(heights.size() == 2, "a cliff edge has one line per side, each at its own height")
		return


func _key(code: Key, ctrl := false) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.unicode = 0 if ctrl else int(code) + 32  # the typed letter
		event.pressed = pressed
		event.ctrl_pressed = ctrl
		root.push_input(event, true)
	await process_frame


func _tiles(raw: Array) -> Array:
	var out: Array = raw.map(func(t): return Vector2i(t[0], t[1]))
	out.sort()
	return out


func _hexes(mesh: ArrayMesh) -> Array:
	var vertices := _homes(mesh)
	var seen := {}
	for t in range(0, vertices.size(), 3):
		var c := (vertices[t] + vertices[t + 1] + vertices[t + 2]) / 3.0
		seen[HexWorldProjectionScript.world_xz_to_axial(c.x, c.z)] = true
	var out := seen.keys()
	out.sort()
	return out


# The overlay's points at their places on the hex map; a point that is not on the
# shown ground goes far away and fails the checks.
func _homes(mesh: ArrayMesh) -> PackedVector3Array:
	var out := PackedVector3Array()
	for v in mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
		out.append(_home.get(v, Vector3(1e6, 1e6, 1e6)))
	return out


func _edge_count(outline: Dictionary) -> int:
	return outline.values().reduce(func(sum, edges): return sum + edges.size(), 0)


func _nearest_uv(vertices: PackedVector3Array, uv: PackedVector2Array, at: Vector2) -> float:
	var best := INF
	for i in vertices.size():
		if Vector2(vertices[i].x, vertices[i].z).distance_to(at) < 0.001:
			best = minf(best, uv[i].x)
	return best


func _triangle_key(positions: PackedVector3Array, triangles: PackedInt32Array, t: int) -> String:
	return "%v%v%v" % [positions[triangles[t]], positions[triangles[t + 1]], positions[triangles[t + 2]]]


func _check(ok: bool, what: String) -> void:
	_total += 1
	if not ok:
		_fails += 1
		print("FAIL: ", what)
