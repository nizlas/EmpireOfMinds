# Headless: godot --headless --path game -s res://cloud/tests/test_world_give_up.gd
#
# Giving up in the 3D match client: the dialog, whom it is about, what is sent and
# the result both players read. The scene runs with stub sessions: no terrain, no
# server.
extends SceneTree

const SceneScript = preload("res://cloud/world_play/cloud_world_play.gd")
const StateScript = preload("res://cloud/world_play/world_interaction_state.gd")

var _total := 0
var _fails := 0


class StubSession:
	extends Node
	var posted := []
	var reply := {}
	var match_reply := {}
	var gets := 0

	func post_action(action: Dictionary) -> Dictionary:
		posted.append(action)
		await get_tree().process_frame
		return reply

	func get_match() -> Dictionary:
		gets += 1
		await get_tree().process_frame
		return match_reply

	func get_legal_actions(_actor: int, _unit := -1, _city := -1) -> Dictionary:
		await get_tree().process_frame
		return {}


# The play scene without its start-up: no boot flags, map or server.
class Scene:
	extends "res://cloud/world_play/cloud_world_play.gd"

	func _ready() -> void:
		_build_status_ui()

	func _render_units() -> void:
		pass

	func _render_cities() -> void:
		pass


func _init() -> void:
	_run.call_deferred()


func _snap(rev: int, current: int, winner := -1) -> Dictionary:
	var snap := {
		"revision": rev, "units": [], "cities": [],
		"turn_state": {"players": [0, 1], "current_index": current, "turn_number": 3},
	}
	if winner >= 0:
		snap["match_result"] = {"winner_id": winner, "reason": "gave_up", "revision": rev}
	return snap


func _scene(actor: int, current: int, debug := false) -> Scene:
	var scene := Scene.new()
	root.add_child(scene)
	scene.session = StubSession.new()
	scene._watch_session = StubSession.new()
	scene.add_child(scene.session)
	scene.add_child(scene._watch_session)
	scene.interaction = StateScript.new(actor)
	scene.interaction.one_pc_debug = debug
	scene._apply_authoritative_snapshot(_snap(5, current))
	return scene


func _frames(n := 6) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	await _test_cancel_changes_nothing()
	for current in [0, 1]:
		await _test_confirm(current)
	await _test_one_pc_debug_binds_the_player()
	await _test_waits_for_a_running_request()
	await _test_stale_dialog()
	await _test_winner_sees_it_in_the_own_turn()
	_test_texts()
	print("test_world_give_up: %s (%d checks)" % ["OK" if _fails == 0 else "FAILED", _total])
	quit(1 if _fails > 0 else 0)


func _test_cancel_changes_nothing() -> void:
	var scene := _scene(0, 0)
	var dialog: ConfirmationDialog = scene._give_up_dialog
	_check(scene._give_up_button.visible and scene._give_up_button.focus_mode == Control.FOCUS_NONE, "the button is there, off the keyboard")
	scene._give_up_button.pressed.emit()
	await _frames(2)
	_check(dialog.visible and dialog.dialog_text.contains("Gives up: %s\nWins: %s" % [StateScript.player_name(0), StateScript.player_name(1)]), "the dialog names who gives up: %s" % dialog.dialog_text)
	_check(dialog.gui_get_focus_owner() == dialog.get_cancel_button(), "Cancel has the focus")
	dialog.get_cancel_button().pressed.emit()
	await _frames(2)
	_check(not dialog.visible, "Cancel closes the dialog")
	scene._give_up_button.pressed.emit()
	await _frames(2)
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.physical_keycode = KEY_ESCAPE
	escape.pressed = true
	root.push_input(escape)
	await _frames(2)
	_check(not dialog.visible, "Escape closes the dialog")
	_check(scene.session.posted.is_empty() and scene.interaction.revision == 5 and not scene.interaction.is_finished(), "nothing was sent or changed")
	scene.queue_free()


func _test_confirm(current: int) -> void:
	var scene := _scene(0, current)
	scene.session.reply = {"accepted": true, "revision": 6, "event": {}, "snapshot": _snap(6, current, 1)}
	scene._give_up_button.pressed.emit()
	await _frames(2)
	var ok: Button = scene._give_up_dialog.get_ok_button()
	ok.pressed.emit()
	ok.pressed.emit()  # double click
	await _frames()
	_check(scene.session.posted == [{"schema_version": 1, "action_type": "give_up", "actor_id": 0}], "turn of %d: sent once for player 0: %s" % [current, scene.session.posted])
	_check(scene._result_panel != null and scene._result_panel.get_node("Rows/Title").text == "Defeat", "the player who gave up reads defeat")
	_check(not scene._give_up_button.visible, "no button in a finished match")
	ok.pressed.emit()
	await _frames()
	_check(scene.session.posted.size() == 1, "an old dialog sends nothing after the end")
	scene.queue_free()


func _test_one_pc_debug_binds_the_player() -> void:
	var scene := _scene(0, 1, true)
	scene._give_up_button.pressed.emit()
	await _frames(2)
	_check(scene._give_up_dialog.dialog_text.contains("Gives up: %s" % StateScript.player_name(1)), "the controlled player is named")
	scene._apply_authoritative_snapshot(_snap(6, 0))
	_check(not scene._give_up_dialog.visible, "the question closes when another player is controlled")
	scene._give_up_dialog.get_ok_button().pressed.emit()
	await _frames()
	_check(scene.session.posted.is_empty(), "and its answer applies to nobody")
	scene.queue_free()


func _test_waits_for_a_running_request() -> void:
	var scene := _scene(0, 1)
	scene._request_busy = true
	scene._give_up_button.pressed.emit()
	scene._give_up_dialog.get_ok_button().pressed.emit()
	await _frames(3)
	_check(scene.session.posted.is_empty(), "waits while a request is running")
	scene._request_busy = false
	await _frames(3)
	_check(scene.session.posted.size() == 1 and scene.session.posted[0]["actor_id"] == 0, "then sends the choice")
	scene.queue_free()


func _test_stale_dialog() -> void:
	var scene := _scene(0, 1)
	scene._give_up_button.pressed.emit()
	await _frames(2)
	scene._apply_authoritative_snapshot(_snap(6, 1, 0))
	_check(not scene._give_up_dialog.visible, "the dialog closes when the match ends")
	scene._give_up_dialog.get_ok_button().pressed.emit()
	scene._on_give_up_confirmed(0)
	await _frames()
	_check(scene.session.posted.is_empty() and scene._result_panel.get_node("Rows/Title").text == "Victory!", "the stored result stands")
	scene.queue_free()


func _test_winner_sees_it_in_the_own_turn() -> void:
	var scene := _scene(1, 1)
	var watch: StubSession = scene._watch_session
	watch.match_reply = {"snapshot": _snap(6, 1)}
	await scene._on_poll_timeout()
	_check(watch.gets == 1 and scene.session.gets == 0 and scene.interaction.revision == 5, "looks on its own connection, a running match is left alone")
	watch.match_reply = {"snapshot": _snap(6, 1, 1)}
	scene._request_busy = true
	await scene._on_poll_timeout()
	_check(watch.gets == 1, "not while an own request is running")
	scene._request_busy = false
	await scene._on_poll_timeout()
	_check(scene.interaction.is_finished() and scene._result_panel.get_node("Rows/Title").text == "Victory!", "the winner sees the end during the own turn")
	await scene._on_poll_timeout()
	_check(watch.gets == 2, "no more looking after the end")
	var debug := _scene(0, 0, true)
	await debug._on_poll_timeout()
	_check(debug._watch_session.gets == 0, "one-PC debug does not look")
	scene.queue_free()
	debug.queue_free()


func _test_texts() -> void:
	var state = StateScript.new(0)
	state.apply_snapshot(_snap(6, 0, 1))
	var loser: String = StateScript.player_name(0)
	_check(state.match_result_text() == {"title": "Defeat", "reason": "%s gave up." % loser}, "the loser's text")
	state.my_actor_id = 1
	_check(state.match_result_text() == {"title": "Victory!", "reason": "%s gave up." % loser}, "the winner's text")
	var snap := _snap(7, 0, 1)
	snap["match_result"]["reason"] = "exoplanet_expedition"
	state.apply_snapshot(snap)
	_check(state.match_result_text()["reason"].ends_with("Exoplanet Expedition first."), "research victory keeps its text")
	snap["match_result"]["reason"] = "last_player_standing"
	state.apply_snapshot(snap)
	_check(state.match_result_text()["reason"].ends_with("is the last player left in the match."), "military victory keeps its text")
	_check(not state.can_give_up(), "no giving up in a finished match")


func _check(cond: bool, msg: String) -> void:
	_total += 1
	if not cond:
		_fails += 1
		print("FAIL: " + msg)
