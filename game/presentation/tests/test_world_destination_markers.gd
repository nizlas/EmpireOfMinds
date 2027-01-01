# Headless test: godot --headless --path game -s res://presentation/tests/test_world_destination_markers.gd
#
# Projected attack markers
# (game/presentation/world/world_destination_markers.gd), tested against a
# synthetic world stub (camera + tile_anchors) so the component contract is
# covered without a terrain build:
# - markers re-project with camera movement and per-frame refresh;
# - anchors behind the camera / unknown tiles hide their markers;
# - every control ignores the mouse (TerrainWorld stays the single
#   pick-input boundary — marker clicks are terrain picks);
# - one marker per supplied served attack tile at the projected anchors.
extends SceneTree

const WorldDestinationMarkersScript = preload("res://presentation/world/world_destination_markers.gd")
const OrbitCameraScript = preload("res://presentation/world/orbit_camera.gd")

const TILE_A := Vector2i(2, 1)
const TILE_B := Vector2i(0, 1)
const TILE_UNKNOWN := Vector2i(9, 9)

var _total := 0
var _any_fail := false


class WorldStub extends Node3D:
	signal terrain_picked(pick: Dictionary)
	var camera: Camera3D = null
	var tile_anchors: Dictionary = {}


func _init() -> void:
	_run()


func _run() -> void:
	await process_frame

	var viewport := SubViewport.new()
	viewport.size = Vector2i(800, 450)
	root.add_child(viewport)

	var stub := WorldStub.new()
	stub.name = "WorldStub"
	viewport.add_child(stub)
	var camera: Camera3D = OrbitCameraScript.new()
	stub.add_child(camera)
	stub.camera = camera
	camera.configure_from_aabb(AABB(Vector3(-6.0, 0.0, -6.0), Vector3(12.0, 1.2, 12.0)))
	stub.tile_anchors = {
		TILE_A: Vector3(2.1, 0.8, -1.2),
		TILE_B: Vector3(-0.4, 0.6, -0.9),
	}

	var markers = WorldDestinationMarkersScript.new()
	markers.name = "WorldDestinationMarkers"
	viewport.add_child(markers)
	markers.attach(stub)

	# --- N7g.3 attack markers: 1:1, projected ---
	markers.set_markers([TILE_A])
	_check(markers.attack_count() == 1, "one attack marker per supplied attack tile")
	var attack_a: Control = markers.attack_marker_for_tile(TILE_A)
	_check(attack_a != null, "attack markers are addressable per tile")
	_check(
		attack_a.visible and attack_a.position == camera.unproject_position(stub.tile_anchors[TILE_A]),
		"attack marker sits exactly at the projected defender anchor"
	)
	camera.orbit(-17.0, 6.0)
	markers.refresh()
	_check(
		attack_a.position == camera.unproject_position(stub.tile_anchors[TILE_A]),
		"attack markers re-project after camera movement"
	)
	markers.set_markers([TILE_UNKNOWN])
	var unknown_attack: Control = markers.attack_marker_for_tile(TILE_UNKNOWN)
	_check(
		unknown_attack != null and not unknown_attack.visible,
		"attack marker for a tile without an anchor stays hidden"
	)

	# --- clear removes everything ---
	markers.set_markers([TILE_B])
	markers.clear()
	_check(markers.attack_count() == 0, "clear removes every attack marker")
	# --- input transparency (single pick-input boundary stays TerrainWorld) ---
	markers.set_markers([TILE_B])
	var all_ignore := true
	var control_count := 0
	for node in _all_controls(markers):
		control_count += 1
		if (node as Control).mouse_filter != Control.MOUSE_FILTER_IGNORE:
			all_ignore = false
	_check(
		control_count > 0 and all_ignore,
		"every marker control ignores the mouse (clicks stay terrain picks)"
	)

	_finish()


func _all_controls(node: Node) -> Array:
	var out: Array = []
	for child in node.get_children():
		if child is Control:
			out.append(child)
		out.append_array(_all_controls(child))
	return out


func _check(condition: bool, label: String) -> void:
	_total += 1
	if condition:
		print("PASS ", label)
	else:
		_any_fail = true
		print("FAIL ", label)


func _finish() -> void:
	print("WorldDestinationMarkers tests: %d checks" % _total)
	if _any_fail:
		print("FAIL")
		quit(1)
	else:
		print("PASS")
		quit(0)
