# Headless: godot --headless --path game -s res://cloud/tests/test_world_city_economy.gd
#
# First city economy in the real match scene: firs exactly on logical forest and on
# the terrain, the served numbers in the city panel, worked and locked tiles, and
# picking tiles while managing citizens.
#
# Requires the built GDExtension (from repo root): .\scripts\build-native.ps1
extends SceneTree

const LoaderScript = preload("res://domain/world/map_content_loader.gd")
const WorldMapScript = preload("res://domain/world/world_map.gd")
const CloudClientScript = preload("res://cloud/cloud_client.gd")
const State = preload("res://cloud/world_play/world_interaction_state.gd")
const CAPITAL := [[1, 1], [2, 1], [2, 0], [1, 0], [0, 1], [0, 2], [1, 2]]

var _total := 0
var _fails := 0


# The production scene without its network boot.
class Match extends "res://cloud/world_play/cloud_world_play.gd":
	func _ready() -> void:
		_build_status_ui()


func _init() -> void:
	call_deferred("_run")


func _snapshot(revision: int, cities: Array) -> Dictionary:
	var identity = LoaderScript.load_world_map_by_id("handdrawn_test_map_full_01").identity
	return {
		"match_id": "m", "schema_version": 3, "match_kind": "world_map", "revision": revision,
		"map": identity.to_dict(),
		"turn_state": {"players": [0, 1], "current_index": 0, "turn_number": 1},
		"units": [{"id": 2, "owner_id": 0, "position": [2, 1], "type_id": "warrior", "current_hp": 100, "has_attacked": false}],
		"cities": cities,
	}


func _tile_row(q: int, r: int, forest: bool, worked: bool, locked: bool) -> Dictionary:
	return {
		"tile": [q, r], "ground_cover": "forest" if forest else "open",
		"food": 1 if forest else 2, "production": 1 if forest else 0, "worked": worked, "locked": locked,
		"pick": {"schema_version": 1, "action_type": "set_city_locked_tiles", "actor_id": 0, "city_id": 1, "tiles": [[q, r]]},
	}


func _serve(state, revision: int) -> bool:
	return state.accept_selection_legal_actions(state.begin_selection_fetch(), {
		"actor_id": 0, "revision": revision, "is_current_player": true,
		"selected_unit_id": null, "selected_city_id": 1, "actions": [],
		"city_economy": {
			"city_id": 1, "population": 2, "unemployed": 0,
			"food_income": 4, "food_consumption": 2, "food_net": 2, "food_stored": 5, "growth_threshold": 24,
			"production": 3, "production_center": 1, "production_tiles": 1, "production_buildings": 1,
			"tiles": [_tile_row(1, 0, true, true, true), _tile_row(2, 1, false, true, false), _tile_row(0, 1, false, false, false)],
		},
	})


func _pick(tile: Vector2i) -> Dictionary:
	return {"kind": "tile", "tile": tile}


func _run() -> void:
	root.size = Vector2i(1600, 960)
	var scene := Match.new()
	scene._boot_actor_id = 0
	root.add_child(scene)
	_check(scene.bootstrap_from_snapshot(_snapshot(1, [])), "the match scene builds")
	_test_forest(scene)

	var city := {"id": 1, "owner_id": 0, "position": [1, 1], "name": "Capital", "current_project": null,
		"building_ids": ["hearth", "palace"], "owned_tiles": CAPITAL, "population": 2, "food_stored": 5, "locked_tiles": [[1, 0]]}
	scene._apply_authoritative_snapshot(_snapshot(2, [city]))
	var state = scene.interaction
	state.select_city(1)
	scene._refresh_interaction_ui()
	var panel = scene._production_panel
	var manage: Button = panel.get_node("ManageCitizensButton")
	_check(manage.disabled and state.city_economy().is_empty(), "nothing is invented before the server has answered")
	_check(_serve(state, 2), "the served economy is accepted")
	scene._refresh_interaction_ui()
	var text: String = panel.get_node("ProductionStatusLabel").text
	for part in [
		"Population: 2 (0 without work)", "Food per turn: 4 - 2 eaten = +2", "Food stored: 5/24, grows in 10 turns",
		"Production per turn: 3 (centre 1, tiles 1, buildings 1)", "Built: Hearth",
	]:
		_check(text.contains(part), "panel shows '%s' in: %s" % [part, text])
	_check(scene.city_tiles_view._tiles.size() == 3, "the tiles are marked while the city is selected")

	# Without managing, a pick works as before.
	_check(state.classify_pick(_pick(Vector2i(2, 1)))["kind"] == State.PICK_SELECT_UNIT, "normal pick selects the unit")
	manage.button_pressed = true
	_check(state.managing_citizens and panel.get_node("ManageCitizensHint").visible, "the button starts managing")
	var directive: Dictionary = state.classify_pick(_pick(Vector2i(2, 1)))
	_check(directive["kind"] == State.PICK_SUBMIT_CITY_TILE, "managing: a city tile is picked, also under a unit")
	_check(directive["action"]["tiles"] == [[2, 1]], "it submits exactly the served action")
	# JSON numbers arrive as floats; the server takes only whole numbers.
	var posted: Dictionary = CloudClientScript.normalize_api_action_for_post(JSON.parse_string(JSON.stringify(directive["action"])))
	_check(JSON.stringify(posted) == JSON.stringify(directive["action"]), "and posts whole numbers: %s" % JSON.stringify(posted))
	_check(state.classify_pick(_pick(Vector2i(1, 1)))["kind"] == State.PICK_NONE, "the centre does nothing")

	# After an accepted choice the mode stays; until new rows arrive nothing is submitted.
	scene._apply_authoritative_snapshot(_snapshot(3, [city]))
	_check(state.managing_citizens and not state.city_economy().is_empty(), "the mode and the shown numbers stay")
	_check(state.classify_pick(_pick(Vector2i(0, 1)))["kind"] == State.PICK_NONE, "a stale tile action is never submitted")
	_check(_serve(state, 3), "new rows are accepted")
	_check(state.classify_pick(_pick(Vector2i(0, 1)))["kind"] == State.PICK_SUBMIT_CITY_TILE, "and can be picked")
	_check(state.classify_pick(_pick(Vector2i(6, 6)))["kind"] == State.PICK_CLEAR, "outside the city a pick works as usual")
	state.clear_selection()
	scene._refresh_interaction_ui()
	_check(not state.managing_citizens and scene.city_tiles_view._tiles.is_empty(), "deselecting ends managing and clears the marks")

	if _fails == 0:
		print("PASS %d/%d" % [_total, _total])
	quit(1 if _fails > 0 else 0)


func _test_forest(scene) -> void:
	var map = scene.world.world_map
	var forest = scene.forest_view
	var geometry = scene.world.geometry
	var ground := {}
	for p in geometry.top_positions:
		ground[p.snapped(Vector3.ONE * 0.001)] = true
	var wrong := 0
	var off_ground := 0
	var total := 0
	for tile in map.tile_coords():
		var trees: Array = forest.trees_on(tile)
		total += trees.size()
		if (map.tile_at(tile.x, tile.y).ground_cover == WorldMapScript.GROUND_FOREST) == trees.is_empty():
			wrong += 1
		for t in trees:
			if not ground.has((t.origin + Vector3.UP * forest.SINK).snapped(Vector3.ONE * 0.001)):
				off_ground += 1
	_check(wrong == 0 and total > 0, "firs stand exactly on logical forest")
	_check(off_ground == 0, "every fir stands on the terrain surface")
	_check(forest.multimesh.instance_count == total and forest.get_child_count() == 0, "one mesh, no collision")
	forest.set_cities([{"position": [1, 0]}])
	_check(forest.trees_on(Vector2i(1, 0)).is_empty(), "a city tile is left bare")
	_check(map.tile_at(1, 0).ground_cover == WorldMapScript.GROUND_FOREST, "its logical forest is unchanged")


func _check(ok: bool, message: String) -> void:
	_total += 1
	if not ok:
		_fails += 1
		push_error(message)
		print("FAIL: ", message)
