# Headless: godot --headless --path game -s res://presentation/tests/test_world_mist_prototype.gd
#
# The mist PROTOTYPE in the real match scene: absent without its switch; with it, no
# collision, no change to light, sky, camera, snapshot or the terrain; off hides it;
# each player gets the mist over what it has not seen, and what was seen stays seen.
# Look and cost are judged in the real client.
#
# Requires the built GDExtension (from repo root): .\scripts\build-native.ps1
extends SceneTree

const MistScript = preload("res://presentation/world/world_mist_prototype.gd")
const REFERENCE_HASH := "9bbe85dbe71b6b94f1c1c69ca514ae4f133f0d3f07a37a024e705abe17fe8326"

var _total := 0
var _fails := 0


# The production scene without its network boot.
class Match extends "res://cloud/world_play/cloud_world_play.gd":
	func _ready() -> void:
		_build_status_ui()


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	OS.set_environment(MistScript.SWITCH, "")
	var scene := Match.new()
	root.add_child(scene)
	var snapshot := {
		"match_id": "m", "schema_version": 3, "match_kind": "world_map", "revision": 1,
		"map": {"map_id": "handdrawn_test_map_full_01", "schema_version": 1, "content_hash": REFERENCE_HASH},
		"turn_state": {"players": [0, 1], "current_index": 0, "turn_number": 1},
		"units": [], "cities": [],
	}
	_check(scene.bootstrap_from_snapshot(snapshot), "the match scene builds")
	_check(not scene.has_node("MistPrototype"), "no mist without its switch")

	var before := _state(scene)
	var mist := MistScript.new()
	scene.add_child(mist)
	mist.attach(scene.world)
	_check(_state(scene) == before, "light, sky, camera, terrain and snapshot are as before")
	_check(mist.find_children("*", "CollisionObject3D", true, false).is_empty(), "nothing can catch a map click")
	_check(mist.shows(), "the mist shows")

	await _key(MistScript.TOGGLE_KEY)
	mist._process(10.0)
	_check(not mist.shows(), "off hides it")
	await _key(MistScript.TOGGLE_KEY)
	mist._process(10.0)
	_check(mist.shows(), "on shows it again")

	_check(mist._effect.half, "half resolution is the start")
	await _key(MistScript.DETAIL_KEY)
	_check(not mist._effect.half, "and can be compared with full")
	# Each player has what its own units and cities have seen.
	var start := [_unit(1, 0, [1, 1]), _unit(2, 0, [2, 1]), _unit(3, 1, [2, 13])]
	mist.follow(0, {"units": start, "cities": []})
	var first: Array = mist.seen_tiles(0)
	_check(Vector2i(4, 0) in first and Vector2i(1, 3) in first and not Vector2i(5, 1) in first, "a unit sees two steps around it")
	_check(not Vector2i(2, 13) in first and mist.seen_tiles(1).is_empty(), "and nothing of the other player's")
	mist._process(0.5)
	_check(mist._change > 0.0 and mist._change < 1.0, "the mist draws back gradually")
	mist._process(100.0)
	_check(_mist_over(mist, Vector2i(2, 1)) < 0.0 and _mist_over(mist, Vector2i(2, 9)) > 3.0, "clear where seen, mist elsewhere")
	mist.follow(0, {"units": [_unit(1, 0, [1, 1]), _unit(2, 0, [3, 2])], "cities": []})
	_check(Vector2i(5, 1) in mist.seen_tiles(0) and first.all(func(t): return t in mist.seen_tiles(0)), "a step shows more, and what was seen stays seen")
	# (1, 10) lies under the plateau of (0, 10) and (1, 9), and has (0, 11) beside it.
	var low: Array = mist.tiles_in_sight(Vector2i(1, 10), 2)
	_check(not Vector2i(0, 10) in low and not Vector2i(1, 9) in low and Vector2i(0, 11) in low, "from below the plateau is not seen")
	var high: Array = mist.tiles_in_sight(Vector2i(0, 10), 2)
	_check(Vector2i(1, 10) in high and Vector2i(0, 11) in high and Vector2i(1, 11) in high, "from above the low land is")
	mist.follow(2, {"units": [_unit(5, 2, [1, 10])], "cities": []})
	mist._process(100.0)
	_check(_mist_over(mist, Vector2i(1, 9)) > 2.5 and _mist_over(mist, Vector2i(1, 10)) < 0.0, "and lies under its mist, with clear land at its foot")
	mist.follow(1, {"units": start, "cities": []})
	mist._process(100.0)
	_check(_mist_over(mist, Vector2i(2, 1)) > 3.0 and _mist_over(mist, Vector2i(2, 13)) < 0.0, "the other player's turn shows its own view")
	mist.follow(0, {"units": start, "cities": []})
	mist._process(100.0)
	_check(_mist_over(mist, Vector2i(5, 1)) < 1.0, "and the first player's comes back as it was")

	# What was seen is there again in a new window, for this match only.
	var id := "test_mist_%d" % Time.get_ticks_usec()
	mist.follow(0, {"match_id": id, "units": [_unit(1, 0, [1, 1])], "cities": []})
	mist.follow(0, {"match_id": id, "units": [_unit(1, 0, [3, 2])], "cities": []})
	mist.follow(1, {"match_id": id, "units": [_unit(3, 1, [2, 13])], "cities": []})
	var again := MistScript.new()
	scene.add_child(again)
	again.attach(scene.world)
	again.follow(0, {"match_id": id, "units": [_unit(1, 0, [3, 2])], "cities": []})
	_check(Vector2i(0, 1) in again.seen_tiles(0) and again.seen_tiles(0).size() == mist.seen_tiles(0).size(), "a new window remembers what was seen")
	_check(again.seen_tiles(1).size() == mist.seen_tiles(1).size() and not Vector2i(2, 13) in again.seen_tiles(0), "for each player apart")
	# A server's own memory decides, and is not mixed with the one kept here.
	again.follow(0, {"match_id": id + "c", "units": [_unit(1, 0, [3, 2])], "cities": [], "knowledge": [
		{"player_id": 0, "seen": [[5, 5], [5, 6]], "last_seen": []}, {"player_id": 1, "seen": [[2, 9]], "last_seen": []}]})
	_check(again.seen_tiles(0) == [Vector2i(5, 5), Vector2i(5, 6)], "what the server remembers is used as it is")
	_check(not FileAccess.file_exists(MistScript.memory_path(id + "c")), "and not kept here")
	# Every tile where things are glimpsed lies well into the veil, which starts at its edge, also one
	# with seen land all around it; no seen tile does.
	var known: Array = again.tiles_in_sight(Vector2i(2, 11), 2)
	known.erase(Vector2i(2, 12))
	var edge := {}
	for tile in known:
		for delta in MistScript.Ts08TerrainMath.NEIGHBOR_DELTAS:
			if scene.world.world_map.has_tile_coord(tile + delta) and not tile + delta in known:
				edge[tile + delta] = true
	var pairs := func(tiles): return tiles.map(func(t): return [t.x, t.y])
	again.follow(0, {"match_id": id + "d", "units": [], "cities": [], "knowledge": [
		{"player_id": 0, "seen": pairs.call(known), "glimpsed": pairs.call(edge.keys()), "last_seen": []}]})
	again._process(100.0)
	_check(edge.size() > 8 and edge.keys().all(func(t): return _mist_over(again, t) >= 0.4), "each glimpsed tile lies in half mist")
	_check(known.all(func(t): return _mist_over(again, t) < 0.0), "and no seen tile")
	again.follow(0, {"match_id": id + "b", "units": [_unit(1, 0, [3, 2])], "cities": []})
	_check(not Vector2i(0, 1) in again.seen_tiles(0), "another match has its own")
	for each in [id, id + "b"]:
		DirAccess.remove_absolute(MistScript.memory_path(each))
	again.free()
	mist.follow(0, {"units": start, "cities": []})

	await _key(MistScript.REVEAL_KEY)
	mist._process(100.0)
	_check(_mist_over(mist, Vector2i(2, 9)) < 0.0, "all of the map can be shown")
	await _key(MistScript.RESET_KEY)
	mist._process(100.0)
	_check(_mist_over(mist, Vector2i(2, 9)) > 3.0, "and what the player has seen again")
	print("test_world_mist_prototype: %s (%d checks)" % ["OK" if _fails == 0 else "FAILED", _total])
	quit(1 if _fails > 0 else 0)


func _unit(id: int, owner_id: int, at: Array) -> Dictionary:
	return {"id": id, "owner_id": owner_id, "type_id": "warrior", "position": at}


# Distance outside the seen land at a tile's middle, as drawn when the change is over.
func _mist_over(mist, tile: Vector2i) -> float:
	var at := Vector2i(((MistScript.HexWorldProjection.axial_to_world_xz(tile.x, tile.y) - mist._from) / MistScript.CELL).round())
	return mist._after[at.y * mist._size.x + at.x]


func _state(scene) -> Array:
	var world = scene.world
	var out := [scene.snapshot.duplicate(true), world.camera.transform, world.camera.fov, world.camera.far, world.camera._max_distance, world.get_node("TopSurface").mesh]
	for node in world.get_node("TerrainLighting").get_children():
		for property in node.get_property_list():
			if property["usage"] & PROPERTY_USAGE_STORAGE:
				out.append(node.get(property["name"]))
		if node is WorldEnvironment:
			for property in node.environment.get_property_list():
				if property["usage"] & PROPERTY_USAGE_STORAGE:
					out.append(node.environment.get(property["name"]))
	return out


func _key(code: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = pressed
		root.push_input(event, true)
	await process_frame


func _check(ok: bool, what: String) -> void:
	_total += 1
	if not ok:
		_fails += 1
		printerr("FAIL: %s" % what)
