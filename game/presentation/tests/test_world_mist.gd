# Headless: godot --headless --path game -s res://presentation/tests/test_world_mist.gd
#
# The mist in the real match scene: no collision, no change to light, sky, camera or the
# terrain; each player gets the mist over what the server says it has not seen, half
# mist where things are glimpsed, and dimmed land where it remembers but does not see
# now; a finished match is open. Look and cost are judged in the real client.
#
# Requires the built GDExtension (from repo root): .\scripts\build-native.ps1
extends SceneTree

const MistScript = preload("res://presentation/world/world_mist.gd")
const REFERENCE_HASH := "9bbe85dbe71b6b94f1c1c69ca514ae4f133f0d3f07a37a024e705abe17fe8326"

var _total := 0
var _fails := 0
var _mist = null


# The production scene without its network boot.
class Match extends "res://cloud/world_play/cloud_world_play.gd":
	func _ready() -> void:
		_build_status_ui()


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var scene := Match.new()
	root.add_child(scene)
	var start := _around(Vector2i(2, 2), 2)
	var snapshot := {
		"match_id": "m", "schema_version": 3, "match_kind": "world_map", "revision": 1,
		"map": {"map_id": "handdrawn_test_map_full_01", "schema_version": 1, "content_hash": REFERENCE_HASH},
		"turn_state": {"players": [0, 1], "current_index": 0, "turn_number": 1},
		"units": [], "cities": [], "knowledge": [_row(0, start, [], start)],
	}
	_check(scene.bootstrap_from_snapshot(snapshot), "the match scene builds")
	_mist = scene.mist
	_check(_mist != null and scene.world.camera.compositor.compositor_effects == [_mist._effect], "an ordinary match has the mist")
	_check(_mist.find_children("*", "CollisionObject3D", true, false).is_empty(), "nothing can catch a map click")
	_check(_mist.find_children("*", "Control", true, false).is_empty(), "and it has no buttons")

	var before := _state(scene)
	var again := MistScript.new()
	scene.add_child(again)
	again.attach(scene.world)
	_check(_state(scene) == before, "light, sky, camera and terrain are as before")
	again.free()

	_mist.follow(0, {"match_id": "a", "knowledge": [_row(0, start, [], start)]})
	_mist._process(0.5)
	_check(_mist._change > 0.0 and _mist._change < 1.0, "the mist draws back gradually")
	_mist._process(100.0)
	_check(_over(Vector2i(2, 2)) < 0.0 and _over(Vector2i(2, 9)) > 3.0, "clear where seen, mist elsewhere")
	_check(_dim(Vector2i(2, 2)) == 0.0 and _dim(Vector2i(2, 9)) == 0.0, "nothing is dimmed yet")

	# The unit has gone on: what it left is dimmed, and has no mist.
	var now := _around(Vector2i(2, 6), 2)
	var both := start + now.filter(func(t): return not t in start)
	var left := start.filter(func(t): return not t in now)
	_mist.follow(0, {"match_id": "a", "knowledge": [_row(0, both, [], now)]})
	_mist._process(100.0)
	_check(left.size() > 5 and left.all(func(t): return _dim(t) > 0.9 and _over(t) < 0.0), "remembered land is dimmed without mist")
	_check(now.all(func(t): return _dim(t) < 0.1), "land in sight is not")
	# Only what is in sight changes.
	_mist.follow(0, {"match_id": "a", "knowledge": [_row(0, both, [], both)]})
	_mist._process(100.0)
	_check(both.all(func(t): return _dim(t) < 0.1), "seen again it is as before")

	# Each glimpsed tile lies in half mist, also one with seen land all around it.
	var known := _around(Vector2i(2, 11), 2)
	known.erase(Vector2i(2, 12))
	var edge := {}
	for tile in known:
		for delta in MistScript.Ts08TerrainMath.NEIGHBOR_DELTAS:
			if scene.world.world_map.has_tile_coord(tile + delta) and not tile + delta in known:
				edge[tile + delta] = true
	_mist.follow(0, {"match_id": "b", "knowledge": [_row(0, known, edge.keys(), known)]})
	_mist._process(100.0)
	_check(_mist._seen[0].size() == known.size(), "another match has its own")
	_check(edge.size() > 8 and edge.keys().all(func(t): return _over(t) >= 0.4 and _over(t) < 2.0), "each glimpsed tile lies in half mist")
	_check(known.all(func(t): return _over(t) < 0.0), "and no seen tile")
	_mist.follow(0, {"match_id": "c", "knowledge": [_row(0, known, [], known)]})
	_mist._process(100.0)
	_check(edge.keys().all(func(t): return _over(t) > 2.5), "where nothing is glimpsed the mist is dense at once")

	# The view follows the player.
	_mist.follow(1, {"match_id": "c", "knowledge": [_row(0, known, [], known)]})
	_check(_mist._viewer == 0, "another player's knowledge is never used")
	_mist.follow(1, {"match_id": "c", "knowledge": [_row(1, start, [], start)]})
	_mist._process(100.0)
	_check(_over(Vector2i(2, 2)) < 0.0 and _over(Vector2i(2, 11)) > 2.5, "the other player's turn shows its own view")
	_mist.follow(0, {"match_id": "c", "knowledge": [_row(0, known, [], known)]})
	_mist._process(100.0)
	_check(_over(Vector2i(2, 2)) > 2.5 and _over(Vector2i(2, 11)) < 0.0, "and the first player's comes back as it was")

	for open in [{"match_id": "c", "knowledge": [_row(0, known, [], now)], "match_result": {"winner_id": 1}}, {"match_id": "d"}]:
		_mist.follow(0, open)
		_mist._process(100.0)
		_check(scene.world.tile_anchors.keys().all(func(t): return _over(t) < 0.0 and _dim(t) == 0.0), "the whole map is open: %s" % [open.keys()])
	print("test_world_mist: %s (%d checks)" % ["OK" if _fails == 0 else "FAILED", _total])
	quit(1 if _fails > 0 else 0)


func _around(at: Vector2i, steps: int) -> Array:
	var out := []
	for q in range(-steps, steps + 1):
		for r in range(maxi(-steps, -q - steps), mini(steps, steps - q) + 1):
			if at.x + q >= 0 and at.y + r >= 0:
				out.append(at + Vector2i(q, r))
	return out


func _row(player: int, seen: Array, glimpsed: Array, in_sight: Array) -> Dictionary:
	var pairs := func(tiles): return tiles.map(func(t): return [t.x, t.y])
	return {"player_id": player, "seen": pairs.call(seen), "glimpsed": pairs.call(glimpsed), "in_sight": pairs.call(in_sight), "last_seen": [], "border_beyond": []}


func _at(values: PackedFloat32Array, tile: Vector2i) -> float:
	var at := Vector2i(((MistScript.HexWorldProjection.axial_to_world_xz(tile.x, tile.y) - _mist._from) / MistScript.CELL).round())
	return values[at.y * _mist._size.x + at.x]


# Distance outside the seen land at a tile's middle, as drawn when the change is over.
func _over(tile: Vector2i) -> float:
	return _at(_mist._after, tile)


func _dim(tile: Vector2i) -> float:
	return _at(_mist._dim_after, tile)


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


func _check(ok: bool, what: String) -> void:
	_total += 1
	if not ok:
		_fails += 1
		printerr("FAIL: %s" % what)
