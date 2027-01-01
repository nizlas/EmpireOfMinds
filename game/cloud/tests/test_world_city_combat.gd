# Headless: godot --headless --path game -s res://cloud/tests/test_world_city_combat.gd
#
# City combat in the 3D match client: the served city attack as a target, HP and
# defence on the banners, the line about an attack and the military result text.
# No terrain build, no networking.
extends SceneTree

const StateScript = preload("res://cloud/world_play/world_interaction_state.gd")
const LabelsScript = preload("res://presentation/world/world_map_labels.gd")

const HIT := {"schema_version": 1, "action_type": "attack_city", "actor_id": 0, "attacker_id": 2, "city_id": 7}

var _total := 0
var _fails := 0


class StubCities:
	var node := Node3D.new()

	func root_for_city(_id: int):
		return node


func _snap(rev: int, current: int, extra := {}) -> Dictionary:
	var snap := {
		"revision": rev,
		"turn_state": {"players": [0, 1], "current_index": current, "turn_number": 3},
		"units": [{"id": 2, "owner_id": 0, "position": [0, 0], "type_id": "warrior", "current_hp": 100, "remaining_movement": 2}],
		"cities": [
			{"id": 7, "owner_id": 1, "position": [1, 0], "name": "North", "current_project": null, "current_hp": 120},
			{"id": 8, "owner_id": 0, "position": [5, 0], "name": "South", "current_project": null},
		],
	}
	snap.merge(extra, true)
	return snap


func _init() -> void:
	var state = StateScript.new(0)
	state.apply_snapshot(_snap(1, 0))
	state.accept_summary_legal_actions(state.begin_summary_fetch(), {
		"revision": 1, "actor_id": 0, "is_current_player": true, "selected_unit_id": null, "actions": [],
		"city_combat": [
			{"city_id": 7, "current_hp": 120, "max_hp": 150, "strength": 30, "base": 20, "garrison": 10},
			{"city_id": 8, "current_hp": 150, "max_hp": 150, "strength": 20, "base": 20, "garrison": 0},
		],
	})
	state.select_unit(2)
	state.accept_selection_legal_actions(state.begin_selection_fetch(), {
		"revision": 1, "actor_id": 0, "is_current_player": true, "selected_unit_id": 2, "selected_city_id": null, "actions": [HIT],
		"attack_strengths": [{"target": [1.0, 0.0], "attack": 20.0, "base": 20.0, "height": 5.0, "wounded": 5.0, "defence": 15.0}],
	})
	var city_tile := Vector2i(1, 0)
	var hint: Dictionary = state.attack_hint(city_tile)
	_check(hint == {"unit_id": -1, "city_id": 7, "text": "Attack 20 (20 + 5 height − 5 wounded); defence against retaliation 15"}, "pointing at the city tells the attack's strengths")
	_check(state.attack_hint(Vector2i(5, 0)).is_empty(), "a tile that is no target tells nothing")
	_check(state.attack_target_tiles() == [city_tile], "the enemy city is a marked target")
	_check(state.classify_pick({"kind": "tile", "tile": city_tile}) == {"kind": "submit_attack", "action": HIT}, "picking it submits the served row")

	var labels = LabelsScript.new()
	labels.attach(null, null, StubCities.new())
	var texts: Dictionary = state.city_defence_texts()
	labels.set_state(_snap(1, 0), 0, 2, null, "", texts)
	var rows := {}
	for row in labels.city_labels():
		rows[row["id"]] = row
	_check(rows[7]["hp"] == 120 and rows[7]["defence"] == "Defence 30 (20 + 10 garrison)", "a foreign city shows HP and its garrison's share")
	_check(rows[8]["hp"] == 150 and rows[8]["defence"] == "Defence 20", "a city saved without HP counts as undamaged")
	_check(rows[7]["attack"] == "", "no attack line before the player points at a target")
	labels.set_attack_hint(hint)
	for row in labels.city_labels():
		_check(row["attack"] == (hint["text"] if row["id"] == 7 else ""), "only the target's banner carries the line")
	_check(rows[7]["production"] == "", "a foreign city's production stays hidden")
	state.apply_snapshot(_snap(2, 1))
	_check(state.attack_hint(city_tile).is_empty(), "no attack line in the opponent's turn")
	_check(state.city_defence_texts().is_empty(), "defence is not shown stale in the opponent's turn")
	labels.free()

	var event := {
		"city_name": "North", "city_captured": false, "city_damage_taken": 20, "city_hp_after": 100,
		"attacker_killed": false, "attacker_damage_taken": 45,
	}
	_check(StateScript.city_attack_text(event) == "North lost 20 HP (100 left). The attacker lost 45 HP.", "the attack line tells the HP really lost")
	event["attacker_killed"] = true
	_check(StateScript.city_attack_text(event).ends_with("The attacker was killed."), "the line tells when the attacker dies")
	event["city_captured"] = true
	_check(StateScript.city_attack_text(event) == "North captured!", "the line tells of a capture")

	state.apply_snapshot(_snap(3, 0, {"match_result": {"winner_id": 0, "reason": "last_player_standing", "revision": 3}}))
	var text: Dictionary = state.match_result_text()
	_check(text["title"] == "Victory!" and text["reason"].ends_with("is the last player left in the match."), "military victory has its own text")
	state.my_actor_id = 1
	_check(state.match_result_text()["title"] == "Defeat", "the loser reads defeat")
	print("test_world_city_combat: %s (%d checks)" % ["OK" if _fails == 0 else "FAILED", _total])
	quit(1 if _fails > 0 else 0)


func _check(cond: bool, msg: String) -> void:
	_total += 1
	if not cond:
		_fails += 1
		print("FAIL: " + msg)
