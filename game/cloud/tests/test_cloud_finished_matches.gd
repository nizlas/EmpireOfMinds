# Headless: godot --headless --path game -s res://cloud/tests/test_cloud_finished_matches.gd
#
# Finished matches in the start menu: their own list with the stored result, a
# selection that follows its match when rows move, and start flags that stay off
# after the player has gone back to the menu. No server.
extends SceneTree

const BootIntentScript = preload("res://cloud/boot_intent.gd")
const FrontDoorScript = preload("res://cloud/cloud_front_door.gd")
const ClientScript = preload("res://cloud/cloud_client.gd")
const ParsersScript = preload("res://cloud/cloud_staging_parsers.gd")

const URL := "http://127.0.0.1:1"

var _total := 0
var _fails := 0


func _init() -> void:
	_run.call_deferred()


func _check(cond: bool, what: String) -> void:
	_total += 1
	if not cond:
		_fails += 1
		print("FAIL: " + what)


func _row(id: String, status: String) -> Dictionary:
	var row := {
		"match_id": id, "display_name": "Match " + id, "status": status, "revision": 5, "match_kind": "world_map",
		"seats": [{"actor_id": 0, "claimed": true, "faction_id": "malmo"}, {"actor_id": 1, "claimed": true, "faction_id": ""}],
	}
	if status == "finished":
		row["match_result"] = {"winner_id": 0, "reason": "exoplanet_expedition", "revision": 5}
	return row


func _views(statuses: Dictionary) -> Array:
	var creds := {
		"m_a": {"match_id": "m_a", "server_url": URL, "seat_token": "st_x", "actor_id": 0},
		"m_b": {"match_id": "m_b", "server_url": URL, "seat_token": "st_y", "actor_id": 1},
		"m_c": {"match_id": "m_c", "server_url": URL, "host_token": "ht_z"},
	}
	var rows := []
	for id in statuses:
		rows.append(_row(id, statuses[id]))
	return ClientScript.build_resume_rows_from_lobby(rows, creds, URL)


func _run() -> void:
	var views := _views({"m_a": "finished", "m_b": "finished", "m_c": "finished", "m_other": "finished"})
	_check(views.size() == 3, "only matches with an own credential are listed")
	var texts := views.map(func(v: Dictionary) -> String: return ParsersScript.finished_row_text(v))
	_check(texts[0] == "Match m_a - Victory" and texts[1] == "Match m_b - Defeat", "each seat reads its own result: %s" % [texts])
	_check(texts[2] == "Match m_c - winner: Malmöfubikkarna", "without a seat the winner is named: %s" % texts[2])
	_check(not str(texts).contains("st_") and not str(texts).contains("ht_"), "no credential in the text")

	var door = FrontDoorScript.new()
	root.add_child(door)
	await process_frame
	door._stop_front_door_polling()
	var list: ItemList = door.find_child("FinishedList", true, false)
	var open: Button = door.find_child("OpenFinishedButton", true, false)
	_check(list != null and open.disabled, "the category exists, nothing is selected")
	door._finished_rows = _views({"m_a": "finished", "m_b": "finished"})
	door._server_lobby_load_failed = false
	door._render_finished_list()
	list.item_selected.emit(1)
	_check(list.item_count == 2 and not open.disabled, "a finished match can be selected")
	_check(door._index_of_match_id(_views({"m_c": "finished", "m_a": "finished", "m_b": "finished"}), door._selected_match_id(door._finished_rows, 1)) == 2, "the selection follows the match, not the position")

	OS.set_environment("EOM_CLOUD_CLIENT", "1")
	_check(BootIntentScript.should_skip_front_door_for_env(), "start flags open a match at start")
	BootIntentScript.env_boot_dismissed = true
	BootIntentScript.clear()
	_check(not BootIntentScript.should_skip_front_door_for_env(), "but not again after going back to the menu")
	print("test_cloud_finished_matches: %s (%d checks)" % ["OK" if _fails == 0 else "FAILED", _total])
	quit(1 if _fails > 0 else 0)
