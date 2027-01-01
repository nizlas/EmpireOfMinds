# Headless: godot --headless --path game -s res://presentation/tests/test_world_map_labels.gd
#
# Unit/city labels of the 3D match: what they say and when they disappear.
# Content only (no terrain, no pixels). The units view is a stub, so combat
# timing is stated by the test; combat_impact_shown is exercised in the real
# client only.
extends SceneTree

const LabelsScript = preload("res://presentation/world/world_map_labels.gd")
const UnitDefinitionsScript = preload("res://domain/content/unit_definitions.gd")
const CloudPlayerIdentityScript = preload("res://cloud/cloud_player_identity.gd")

var _total := 0
var _fails := 0


class StubView:
	var roots := {}
	var hit := {}

	func root_for_unit(id: int):
		return roots.get(id)

	func root_for_city(id: int):
		return roots.get(id)

	var beside := {}

	func hidden_companion(id: int) -> int:
		return beside.get(id, -1)

	func combat_impact_shown(id: int) -> bool:
		return hit.has(id)


func _snap(warrior_hp: int, current: int) -> Dictionary:
	return {
		"player_factions": {"0": "malmo", "1": "vastervik"},
		"turn_state": {"players": [0, 1], "current_index": current, "turn_number": 1},
		"units": [
			{"id": 1, "owner_id": 0, "position": [1, 1], "type_id": "settler", "current_hp": 100},
			{"id": 4, "owner_id": 1, "position": [2, 2], "type_id": "warrior", "current_hp": warrior_hp},
			{"id": 9, "owner_id": 1, "position": [3, 3], "type_id": "warrior"},
		],
		"cities": [
			{
				"id": 1, "owner_id": 0, "position": [1, 1], "name": "Capital",
				"current_project": {"project_id": "produce_unit:warrior", "progress": 1, "cost": 2},
			},
			{"id": 2, "owner_id": 1, "position": [4, 4], "name": "Northhold", "current_project": null},
		],
	}


func _by_id(rows: Array) -> Dictionary:
	var out := {}
	for r in rows:
		out[r["id"]] = r
	return out


func _init() -> void:
	var units := StubView.new()
	var cities := StubView.new()
	for id in [1, 4, 9]:
		units.roots[id] = Node3D.new()
	for id in [1, 2]:
		cities.roots[id] = Node3D.new()
	var labels = LabelsScript.new()
	labels.attach(null, units, cities)
	var canvas: Control = labels.get_node("LabelCanvas")
	_check(canvas.mouse_filter == Control.MOUSE_FILTER_IGNORE, "labels let clicks through")

	# Owner colour belongs to the owner, on units and cities, across a turn change.
	CloudPlayerIdentityScript.apply_from_snapshot(_snap(100, 0))
	labels.set_state(_snap(100, 0), 0, -1)
	var u0 := _by_id(labels.unit_labels())
	var c0 := _by_id(labels.city_labels())
	labels.set_state(_snap(100, 1), 1, -1)
	var u1 := _by_id(labels.unit_labels())
	var c1 := _by_id(labels.city_labels())
	_check(u0[1]["color"] == c0[1]["color"] and u0[4]["color"] == c0[2]["color"], "same owner, same colour on unit and city")
	_check(u0[1]["color"] != u0[4]["color"], "players have different colours")
	for id in [1, 4]:
		_check(u0[id]["color"] == u1[id]["color"], "unit %d keeps its colour over the turn change" % id)
	_check(c0[1]["color"] == c1[1]["color"], "city keeps its colour over the turn change")

	# Production only for the viewer's own cities; display names, not ids.
	_check(c0[1]["production"] == "Warrior 1/2" and c0[2]["production"] == "", "player 0 sees only its own production")
	_check(c1[2]["production"] == "No production" and c1[1]["production"] == "", "player 1 sees only its own production")
	_check(c0[1]["name"] == "Capital" and c1[1]["name"] == "Capital", "city names show for both players")
	_check(LabelsScript.production_text({"project_id": "mystery:x", "progress": 1, "cost": 3}) == "Production 1/3", "unknown project id is never shown")

	# HP: exact numbers only when selected, max from the definitions, no guess.
	# What is only glimpsed at the edge of the mist has no label.
	var misty := _snap(100, 0)
	misty["units"][1] = {"id": 4, "owner_id": 1, "position": [2, 2], "type_id": "warrior", "glimpsed": true}
	misty["cities"][1] = {"id": 2, "owner_id": 1, "position": [4, 4], "building_ids": [], "glimpsed": true}
	labels.set_state(misty, 0, -1)
	_check(_by_id(labels.unit_labels()).keys() == [1, 9], "a glimpsed unit has no label")
	_check(_by_id(labels.city_labels()).keys() == [1], "a glimpsed city has no label")

	labels.set_state(_snap(35, 1), 1, 4)
	var hurt := _by_id(labels.unit_labels())
	_check(hurt[4]["hp"] == 35 and hurt[4]["max_hp"] == UnitDefinitionsScript.max_hp_for_type("warrior"), "damaged unit shows its current and defined max HP")
	_check(hurt[4]["text"] == "Warrior 35/%d" % hurt[4]["max_hp"], "selected unit shows exact HP")
	_check(hurt[1]["text"] == "", "unselected unit shows no numbers")
	var moved := _snap(35, 1)
	for row in moved["units"]:
		row["remaining_movement"] = 1
	labels.set_state(moved, 1, 4)
	_check(_by_id(labels.unit_labels())[4]["text"] == "Warrior 35/%d  Moves 1/2" % hurt[4]["max_hp"], "selected unit shows its movement points left")
	var plain: Rect2 = labels._unit_rect(_by_id(labels.unit_labels())[4], {"screen": Vector2.ZERO, "scale": 1.0})
	labels.set_state(moved, 1, 4, null, "Strength 14 (20 − 6 wounded)")
	var strong := _by_id(labels.unit_labels())
	_check(strong[4]["detail"] == "Strength 14 (20 − 6 wounded)" and strong[1]["detail"] == "", "only the selected unit shows its strength")
	_check(labels._unit_rect(strong[4], {"screen": Vector2.ZERO, "scale": 1.0}).size.y > plain.size.y, "the strength gets its own line")
	labels.set_state(moved, 0, 1, null, "Strength 20")
	labels.set_attack_hint({"unit_id": 4, "city_id": -1, "text": "Attack 25 (20 + 5 height); defence against retaliation 20"})
	var aimed := _by_id(labels.unit_labels())
	_check(aimed[4]["text"] == "Warrior 35/%d" % hurt[4]["max_hp"] and str(aimed[4]["detail"]).begins_with("Attack 25"), "the target pointed at shows the attack's strengths")
	_check(aimed[1]["detail"] == "Strength 20", "the attacker's own strength does not include the height")
	labels.set_attack_hint({})
	_check(_by_id(labels.unit_labels())[4]["text"] == "", "the line goes when the pointer leaves")
	labels.set_state(_snap(35, 1), 1, 4)
	_check(hurt[9]["hp"] == -1, "a unit without HP data gets no invented HP")

	# Combat: old HP until the blow lands, then the result; a killed unit's label goes.
	var after := _snap(35, 1)
	after["units"].remove_at(0)
	labels.set_state(_snap(100, 1), 1, -1, after)
	_check(_by_id(labels.unit_labels())[4]["hp"] == 100, "HP waits for the blow")
	units.hit = {4: true, 1: true}
	var landed := _by_id(labels.unit_labels())
	_check(landed[4]["hp"] == 35, "HP drops when the blow lands")
	_check(not landed.has(1), "a killed unit loses its label while it falls")

	# No visual, no label.
	units.hit = {}
	units.roots.erase(4)
	cities.roots.erase(2)
	labels.set_state(_snap(100, 1), 1, -1)
	_check(not _by_id(labels.unit_labels()).has(4) and not _by_id(labels.city_labels()).has(2), "removed unit/city has no label")

	print("test_world_map_labels: %s (%d checks)" % ["OK" if _fails == 0 else "FAILED", _total])
	quit(1 if _fails > 0 else 0)


func _check(cond: bool, msg: String) -> void:
	_total += 1
	if not cond:
		_fails += 1
		print("FAIL: " + msg)
