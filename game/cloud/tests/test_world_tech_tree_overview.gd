# Headless: godot --headless --path game -s res://cloud/tests/test_world_tech_tree_overview.gd
#
# Tech Tree button of the 3D match: opens the existing overlay as a labelled
# design overview, closes with Close and Esc, and keeps mouse and keys from the
# camera while open. Uses the real scene's UI with the real orbit camera and no
# terrain; events go through the viewport like a player's.
extends SceneTree

const WorldPlayScript = preload("res://cloud/world_play/cloud_world_play.gd")
const OrbitCameraScript = preload("res://presentation/world/orbit_camera.gd")
const OverviewScript = preload("res://cloud/world_play/world_tech_tree_overview.gd")

var _total := 0
var _fails := 0
var _camera = null


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	root.size = Vector2i(1600, 960)
	_camera = OrbitCameraScript.new()
	root.add_child(_camera)
	_camera.configure_from_aabb(AABB(Vector3.ZERO, Vector3(20, 1, 20)))
	# Only the UI part of the scene: its _ready would boot a match.
	var scene = WorldPlayScript.new()
	scene._build_status_ui()
	var status: CanvasLayer = scene.get_node("WorldPlayStatus")
	var overview = scene.get_node("WorldTechTreeOverview")
	scene.remove_child(status)
	scene.remove_child(overview)
	root.add_child(status)
	root.add_child(overview)
	await process_frame
	var button: Button = status.get_node("TechTreeButton")
	_check(button.text == "Tech Tree", "button is named Tech Tree")
	_check(not overview.is_open(), "starts closed")
	_check(await _camera_reacts(), "map control works before opening")

	await _click(button.get_global_rect().get_center())
	_check(overview.is_open(), "the button opens the tree")
	var overlay = overview.get_node("TechTreePreviewOverlay")
	_check(overlay.tech_ids().size() == 21, "all 21 designed techs are shown")
	var notice: Label = overlay.get_node("DesignNotice/DesignNoticeLabel")
	_check(notice.text == OverviewScript.NOTICE_TEXT and notice.is_visible_in_tree(), "the overview notice is visible")
	var tagged := []
	for id in overlay.tech_ids():
		if overlay.tech_item_for_id(id).has_node("DesignOnlyTag"):
			tagged.append(id)
	tagged.sort()
	_check(tagged == ["exoplanet_expedition", "fishing_methods"], "only the two techs without decided cost are tagged: %s" % [tagged])

	_check(not await _camera_reacts(), "drag, wheel and keys do not reach the map while open")
	await _key(KEY_ESCAPE)
	_check(not overview.is_open(), "Esc closes")
	_check(await _camera_reacts(), "map control works after Esc")

	await _click(button.get_global_rect().get_center())
	var close: Button = overlay.find_child("CloseButton", true, false)
	_check(close != null and close.is_visible_in_tree(), "a visible Close button exists")
	await _click(close.get_global_rect().get_center())
	_check(not overview.is_open(), "Close closes")
	_check(await _camera_reacts(), "map control works after Close")

	print("test_world_tech_tree_overview: %s (%d checks)" % ["OK" if _fails == 0 else "FAILED", _total])
	scene.free()
	quit(1 if _fails > 0 else 0)


# True when every gesture moved the camera, false when none did; a mix fails.
func _camera_reacts() -> bool:
	var moved := []
	var before: Dictionary = _camera.camera_state()
	var from := Vector2(700, 500)
	_mouse_button(from, MOUSE_BUTTON_LEFT, true)
	var motion := InputEventMouseMotion.new()
	motion.position = from + Vector2(60, 0)
	motion.relative = Vector2(60, 0)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(motion, true)
	_mouse_button(motion.position, MOUSE_BUTTON_LEFT, false)
	await process_frame
	moved.append(_camera.camera_state() != before)
	# Also at the very edge, outside the tree's scroll area.
	for at in [from, Vector2(700, 2)]:
		before = _camera.camera_state()
		_mouse_button(at, MOUSE_BUTTON_WHEEL_UP, true)
		await process_frame
		moved.append(_camera.camera_state() != before)
	before = _camera.camera_state()
	await _key(KEY_2)
	moved.append(_camera.camera_state() != before)
	_camera.reset_view()
	_check(moved.count(moved[0]) == moved.size(), "all map gestures agree: %s" % [moved])
	return moved[0]


func _click(at: Vector2) -> void:
	_mouse_button(at, MOUSE_BUTTON_LEFT, true)
	_mouse_button(at, MOUSE_BUTTON_LEFT, false)
	await process_frame


func _mouse_button(at: Vector2, index: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.position = at
	event.global_position = at
	event.button_index = index
	event.pressed = pressed
	root.push_input(event, true)


func _key(code: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = pressed
		root.push_input(event, true)
	await process_frame


func _check(cond: bool, msg: String) -> void:
	_total += 1
	if not cond:
		_fails += 1
		print("FAIL: " + msg)
