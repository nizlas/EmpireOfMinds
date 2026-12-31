# Headless: godot --headless --path game -s res://cloud/tests/test_world_tech_tree_overview.gd
#
# Tech Tree button of the 3D match: opens the existing overlay with the own
# player's research status on every card, closes with Close and Esc, and keeps mouse and keys from the
# camera while open. Uses the real scene's UI with the real orbit camera and no
# terrain; events go through the viewport like a player's.
extends SceneTree

const WorldPlayScript = preload("res://cloud/world_play/cloud_world_play.gd")
const OrbitCameraScript = preload("res://presentation/world/orbit_camera.gd")
const OverviewScript = preload("res://cloud/world_play/world_tech_tree_overview.gd")
const InteractionStateScript = preload("res://cloud/world_play/world_interaction_state.gd")
const ProductionPanelScript = preload("res://cloud/world_play/world_city_production_panel.gd")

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
	var notice: Label = overlay.get_node("Notice/Rows/NoticeText")
	_check(notice.text == OverviewScript.NOTICE_TEXT and notice.is_visible_in_tree(), "the notice is visible")
	var effects := {}
	for id in overlay.tech_ids():
		effects[id] = overlay.tech_item_for_id(id).get_node("Research/Effect").text
	_check(effects.values().count(OverviewScript.PLANNED_TEXT) == 15, "15 cards say their effects are planned")
	_check(effects["controlled_fire"] == "In the game: Hearth" and effects["exoplanet_expedition"] == "In the game: wins the match", "working effects are named")
	_check(effects["pottery_craft"] == "In the game: Pottery Workshop" and effects["seasonal_calendars"] == "In the game: Storage Hall", "the food buildings are named on their techs")
	_check(effects["glyphic_records"] == "In the game: Archive Hut", "Archive Hut is named on its tech")
	await _test_research(overview, overlay)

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


# Own status on the Controlled Fire card, and the exact served row on click.
func _test_research(overview, overlay) -> void:
	var button: Button = overlay.tech_item_for_id("controlled_fire").get_node("Research/ResearchButton")
	var status: Label = overlay.get_node("Notice/Rows/ResearchStatus")
	var chosen := []
	overview.research_chosen.connect(func(id: String) -> void: chosen.append(id))
	var state = InteractionStateScript.new(0)
	var row := {"schema_version": 1, "action_type": "set_current_research", "actor_id": 0, "science_id": "controlled_fire"}
	state.apply_snapshot(_snap(1, 0, "", 0, [], "controlled_fire", 4))
	overview.refresh(state, false)
	_check(status.text == "Choose research: Foraging Systems, Stone Tools, Controlled Fire, Oral Surveying", "no choice lists the possible techs: %s" % status.text)
	_check(button.disabled and state.research_row("controlled_fire").is_empty(), "no choice before the server serves it")
	var serial: int = state.begin_summary_fetch()
	var served := {"actor_id": 0, "revision": 1, "is_current_player": true, "selected_unit_id": null,
		"actions": [{"schema_version": 1, "action_type": "end_turn", "actor_id": 0}], "research_actions": [row], "research_per_turn": 3}
	_check(state.accept_summary_legal_actions(serial, served), "the summary response is accepted")
	overview.refresh(state, false)
	_check(not button.disabled and button.text == "Research 0/6", "choosable: %s" % button.text)
	_check(status.text.begins_with("Choose research (+3 per turn): Foraging Systems"), "the server's research rate is shown: %s" % status.text)
	await process_frame
	await _click(button.get_global_rect().get_center())
	_check(chosen == ["controlled_fire"] and state.research_row("controlled_fire") == row, "a click reports the tech with its exact served row")

	state.apply_snapshot(_snap(2, 1, "controlled_fire", 3, [], "", 0))
	overview.refresh(state, false)
	_check(button.disabled and button.text == "Researching 3/6", "own progress during the opponent's turn: %s" % button.text)
	_check(status.text == "Researching: Controlled Fire 3/6 (+3 per turn)", "status line: %s" % status.text)
	state.apply_snapshot(_snap(3, 0, "", 6, ["controlled_fire"], "", 0))
	overview.refresh(state, false)
	_check(button.disabled and button.text == "Discovered" and status.text.begins_with("Choose research (+3 per turn): ") and "Pottery Craft" in status.text, "the discovery opens Pottery Craft: %s" % status.text)
	var texts := func() -> Array:
		overview.refresh(state, false)
		return ["stone_tools", "basic_mining", "bronze_alloying"].map(func(id: String) -> String:
			return overlay.tech_item_for_id(id).get_node("Research/ResearchButton").text)
	_check(texts.call() == ["Available 0/6", "Requires Stone Tools", "Requires Basic Mining"], "locked techs name what they require: %s" % [texts.call()])
	state.apply_snapshot(_snap(4, 0, "", 0, ["stone_tools"], "", 0))
	_check(texts.call() == ["Discovered", "Available 0/10", "Requires Basic Mining"], "the next tech opens: %s" % [texts.call()])
	state.apply_snapshot(_snap(5, 0, "", 0, ["fishing_methods", "simple_levers", "wheelwrighting"], "", 0))
	overview.refresh(state, false)
	var expedition: Button = overlay.tech_item_for_id("exoplanet_expedition").get_node("Research/ResearchButton")
	_check(expedition.text == "Requires Glyphic Records", "three of four are not enough: %s" % expedition.text)
	_test_result(overview, status)

	# One-PC debug follows the controlled player; an old match has no research data.
	var debug = InteractionStateScript.new(0)
	debug.one_pc_debug = true
	debug.apply_snapshot(_snap(4, 1, "controlled_fire", 3, [], "", 0))
	_check(debug.my_actor_id == 1 and debug.research_status_line() == "Choose research" and debug.research_per_turn() == -1, "one-PC debug shows the controlled player's research")
	var old := _snap(7, 0, "", 0, [], "", 0)
	old.erase("progress_state")
	old["cities"][0].erase("building_ids")
	state.apply_snapshot(old)
	_check(state.research_status_line() == "Choose research (+3 per turn)", "an old match reads as not started")
	state.select_city(1)
	_check(state.selected_city_economy_text() == "Built: none", "city without Hearth, before the economy is served")
	var built := _snap(8, 0, "", 6, ["controlled_fire"], "", 0)
	built["cities"][0]["building_ids"] = ["hearth", "palace"]
	state.apply_snapshot(built)
	_check(state.selected_city_economy_text() == "Built: Hearth", "city with Hearth: %s" % state.selected_city_economy_text())
	built["revision"] = 9
	built["cities"][0]["building_ids"] = ["archive_hut", "palace"]
	state.apply_snapshot(built)
	_check(state.selected_city_economy_text() == "Built: Archive Hut", "city with Archive Hut: %s" % state.selected_city_economy_text())
	_check(ProductionPanelScript.display_text_for_project_id("build:archive_hut") == "Build Archive Hut (cost 12, +2 research)", "menu row names cost and effect")


# Only the server's stored result ends the match; each seat reads its own side.
func _test_result(overview, status: Label) -> void:
	var snap := _snap(6, 1, "", 0, [], "", 0)
	snap["match_result"] = {"winner_id": 0, "reason": "exoplanet_expedition", "revision": 6}
	var titles := []
	for seat in [0, 1]:
		var state = InteractionStateScript.new(seat)
		state.apply_snapshot(snap)
		titles.append(state.match_result_text()["title"])
		_check("Player 0) completed Exoplanet Expedition first." in state.match_result_text()["reason"], "the reason names the winner")
		_check(not state.can_submit_end_turn() and not state.should_poll(false) and state.status_text() == "Match over", "seat %d: nothing more to do" % seat)
		overview.refresh(state, false)
		_check("Exoplanet Expedition" in status.text, "the tree shows the result")
		var button: Button = overview._buttons["stone_tools"]
		_check(button.disabled and button.text == "Not discovered", "nothing is offered after the end: %s" % button.text)
	_check(titles == ["Victory!", "Defeat"], "victory and defeat: %s" % [titles])
	var debug = InteractionStateScript.new(0)
	debug.one_pc_debug = true
	for current in [0, 1]:
		snap["turn_state"]["current_index"] = current
		debug.apply_snapshot(snap)
		_check("(Player 0) wins!" in debug.match_result_text()["title"], "one-PC names the winner: %s" % debug.match_result_text()["title"])
	debug.apply_snapshot(_snap(7, 0, "", 0, [], "", 0))
	_check(not debug.is_finished() and debug.match_result_text().is_empty(), "a match without a result is running")


# Player 0 has a capital; player 1 has `other` research, which must never show.
func _snap(rev: int, current: int, research: String, progress: int, done: Array, other: String, other_progress: int) -> Dictionary:
	return {
		"revision": rev, "units": [],
		"turn_state": {"players": [0, 1], "current_index": current, "turn_number": 1},
		"cities": [{"id": 1, "owner_id": 0, "position": [1, 1], "name": "Capital", "current_project": null, "building_ids": ["palace"]}],
		"progress_state": {"by_owner": [
			{"owner_id": 0, "current_research_id": research, "science_progress": {"controlled_fire": progress}, "completed_progress_ids": done},
			{"owner_id": 1, "current_research_id": other, "science_progress": {"controlled_fire": other_progress}, "completed_progress_ids": []},
		]},
	}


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
