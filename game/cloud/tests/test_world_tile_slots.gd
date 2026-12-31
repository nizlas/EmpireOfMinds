# Headless: godot --headless --path game -s res://cloud/tests/test_world_tile_slots.gd
#
# Two own units on one tile in the 3D match: which one a pick means, which model
# and which banner symbols show, the served escort and capture rows, and that
# choosing a unit is local. No terrain build, no networking.
extends SceneTree

const StateScript = preload("res://cloud/world_play/world_interaction_state.gd")
const UnitsViewScript = preload("res://presentation/world/world_units_view.gd")
const LabelsScript = preload("res://presentation/world/world_map_labels.gd")
const UnitDefinitionsScript = preload("res://domain/content/unit_definitions.gd")

const A := Vector2i(0, 0)
const B := Vector2i(1, 0)
const ANCHORS := {A: Vector3.ZERO, B: Vector3(2.0, 0.0, 0.0), Vector2i(2, 0): Vector3(4.0, 0.0, 0.0)}

var _total := 0
var _fails := 0


func _unit(id: int, owner_id: int, type_id: String, tile: Vector2i, extra := {}) -> Dictionary:
	var row := {
		"id": id, "owner_id": owner_id, "position": [tile.x, tile.y], "type_id": type_id,
		"current_hp": 100, "has_attacked": false, "remaining_movement": 2,
	}
	row.merge(extra, true)
	return row


func _snap(units: Array, rev := 1) -> Dictionary:
	return {
		"revision": rev, "units": units, "cities": [],
		"turn_state": {"players": [0, 1], "current_index": 0, "turn_number": 1},
	}


func _tile_pick(tile: Vector2i) -> Dictionary:
	return {"kind": "tile", "tile": tile}


func _serve(state, unit_id: int, actions: Array) -> void:
	state.select_unit(unit_id)
	var serial: int = state.begin_selection_fetch()
	state.accept_selection_legal_actions(serial, {
		"revision": state.revision, "actor_id": 0, "is_current_player": true,
		"selected_unit_id": unit_id, "selected_city_id": null, "actions": actions,
	})


func _init() -> void:
	_run()


func _run() -> void:
	await process_frame
	_interaction()
	_view_and_labels()
	print("test_world_tile_slots: %s (%d checks)" % ["OK" if _fails == 0 else "FAILED", _total])
	quit(1 if _fails > 0 else 0)


func _interaction() -> void:
	var state = StateScript.new(0)
	var settler := _unit(1, 0, "settler", A)
	var warrior := _unit(2, 0, "warrior", A)
	var enemy := _unit(3, 1, "settler", B)
	state.apply_snapshot(_snap([settler, warrior, enemy]))
	_check(state.classify_pick(_tile_pick(A)) == {"kind": "select_unit", "unit_id": 2}, "a tile pick means the military unit")
	_check(state.can_select_own_unit(1) and state.can_select_own_unit(2), "both symbols can choose")
	_check(not state.can_select_own_unit(3), "a foreign unit cannot be chosen")
	state.select_unit(1)
	_check(state.classify_pick(_tile_pick(A))["kind"] == "none", "picking the tile again keeps the chosen settler")
	_check(not state.can_select_own_unit(1), "the chosen one needs no choosing")
	_check(state.escort_partner(settler).is_empty() and not state.selected_unit_status_line().contains("Escort"), "sharing a tile is no escort")

	var link := {"schema_version": 1, "action_type": "set_escort", "actor_id": 0, "unit_id": 2, "active": true}
	var capture := {"schema_version": 1, "action_type": "capture_unit", "actor_id": 0, "attacker_id": 2, "defender_id": 3}
	_serve(state, 2, [capture, link])
	_check(state.escort_row() == link, "the served escort row is kept as served")
	_check(state.attack_target_tiles() == [B], "a settler that can be captured is a marked target")
	_check(state.classify_pick(_tile_pick(B)) == {"kind": "submit_attack", "action": capture}, "picking it submits the served capture row")
	state.select_unit(1)
	_check(state.escort_row().is_empty() and state.attack_target_tiles().is_empty(), "another choice drops the first unit's actions")

	settler["escorted_by"] = 2
	warrior["remaining_movement"] = 1
	state.apply_snapshot(_snap([settler, warrior, enemy], 2))
	_check(state.escort_partner(settler)["id"] == 2 and state.escort_partner(warrior)["id"] == 1, "the link is read from both sides")
	_check(state.selected_unit_status_line().contains("Escort: moves together with warrior 2 — Moves 1/2"), "the status names the partner and its movement")
	state.enter_arrival_gate(1, 2)
	_check(not state.can_select_own_unit(2), "no choosing while a unit is walking")
	state.clear_arrival_gate()
	settler["just_captured"] = true
	state.apply_snapshot(_snap([settler, warrior], 3))
	_check(state.selected_unit_status_line().contains("Captured this turn"), "the status explains a captured settler's wait")
	_check(UnitDefinitionsScript.takes_civilian_slot("settler") and not UnitDefinitionsScript.takes_civilian_slot("bronze_armed_warrior"), "slots follow the unit category")


func _view_and_labels() -> void:
	var view = UnitsViewScript.new()
	root.add_child(view)
	view.set_process(false)
	view.set_tile_anchors(ANCHORS)
	var labels = LabelsScript.new()
	labels.attach(null, view, null)
	var settler := _unit(1, 0, "settler", A)
	var warrior := _unit(2, 0, "warrior", B, {"remaining_movement": 1})
	view.apply_snapshot_units([settler, warrior])
	_check(_shown(view) == [1, 2], "units on their own tiles are both shown")

	# The settler walks to the warrior: both visible until it has arrived.
	settler["position"] = [B.x, B.y]
	view.apply_snapshot_units([settler, warrior])
	_check(_shown(view) == [1, 2] and view.hidden_companion(2) == -1, "nobody vanishes while the other is walking up")
	view.advance_locomotion(60.0)
	view.set_selected_unit(-1)
	_check(_shown(view) == [2], "the military unit is the one shown")
	view.set_selected_unit(1)
	_check(_shown(view) == [1], "choosing the settler shows the settler")

	var snap := _snap([settler, warrior])
	labels.set_state(snap, 0, 1)
	var rows: Array = labels.unit_labels()
	_check(rows.size() == 1 and rows[0]["id"] == 1 and rows[0]["text"] == "Settler 100/100  Moves 2/2", "one banner, for the chosen unit")
	_check(_symbols(rows) == [[2, false, true], [1, true, true]], "both symbols stay, the chosen one marked")
	view.set_selected_unit(-1)
	labels.set_state(snap, 0, -1)
	_check(_symbols(labels.unit_labels()) == [[2, false, true], [1, false, true]], "same symbols, same order, when the warrior is shown")
	_check(labels.unit_labels()[0]["linked"] == false, "no chain without a link")
	settler["escorted_by"] = 2
	snap = _snap([settler, warrior])
	view.apply_snapshot_units(snap["units"])
	labels.set_state(snap, 1, -1)
	_check(labels.unit_labels()[0]["id"] == 2 and labels.unit_labels()[0]["linked"], "the opponent sees the military unit and the chain")
	_check(_symbols(labels.unit_labels()) == [[2, false, false], [1, false, false]], "the opponent's symbols are not buttons")

	# A linked pair walks as one, whichever is shown.
	settler["position"] = [2, 0]
	warrior["position"] = [2, 0]
	view.apply_snapshot_units([settler, warrior])
	_check(_shown(view) == [2] and view.is_unit_moving(2), "a linked pair walks as one")
	view.apply_snapshot_units([settler])
	_check(_shown(view) == [1] and view.hidden_companion(1) == -1, "the settler appears when its guard is gone")
	view.free()
	labels.free()


func _shown(view) -> Array:
	return view.unit_ids().filter(func(id): return view.root_for_unit(id).visible)


func _symbols(rows: Array) -> Array:
	return rows[0]["symbols"].map(func(s): return [s["id"], s["selected"], s["own"]])


func _check(cond: bool, msg: String) -> void:
	_total += 1
	if not cond:
		_fails += 1
		print("FAIL: " + msg)
