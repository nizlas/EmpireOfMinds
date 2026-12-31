"""Wounded units fight weaker: the shared rule, a whole exchange, and the strength
the server shows for the selected unit."""

from __future__ import annotations

import pytest
from fastapi.testclient import TestClient

from app.domain import combat_rules, world_actions
from app.domain.combat_rules import combat_strength, wounded_deduction
from app.main import app
from app.storage import file_store
from test_world_combat_v3 import _attack, _place_adjacent_smooth
from test_world_found_city_v3 import _get_legal
from test_world_map_actions_v3 import _assert_reject, _end_turn, _post, _start_world_match


def _edit_unit(match_id: str, unit_id: int, **fields) -> None:
    """Test fixture only."""
    snap = file_store.read_snapshot(match_id)
    next(u for u in snap["units"] if u["id"] == unit_id).update(fields)
    file_store.write_snapshot(match_id, snap)


def _shown(client, match_id, tokens, unit_id: int, actor: int = 0):
    return _get_legal(
        client, match_id, actor, token=tokens[actor], selected_unit_id=unit_id
    ).json()["unit_combat"]


@pytest.mark.parametrize(
    "hp, max_hp, wounded",
    [
        (100, 100, 0), (91, 100, 0), (90, 100, 1), (81, 100, 1), (80, 100, 2),
        (51, 100, 4), (50, 100, 5), (10, 100, 9), (1, 100, 9),
        (150, 150, 0), (136, 150, 0), (135, 150, 1), (75, 150, 5), (1, 150, 9), (30, 60, 5),
    ],
)
def test_deduction_follows_the_share_of_max_hp(hp: int, max_hp: int, wounded: int) -> None:
    assert wounded_deduction(hp, max_hp) == wounded
    s = combat_strength(20, hp, max_hp)
    assert (s.base, s.wounded, s.effective) == (20, wounded, 20 - wounded)


def test_floor_bonus_and_units_that_cannot_fight() -> None:
    assert [combat_strength(5, hp, 100).effective for hp in (100, 70, 60, 50, 1)] == [5, 2, 1, 1, 1]
    assert combat_strength(20, 50, 100, bonus=10).effective == 25
    assert combat_strength(0, 100, 100) is None and combat_strength(0, 1, 100, bonus=10) is None
    assert combat_rules.combat_strength_for_type("settler", 50) is None


@pytest.mark.parametrize(
    "kind, hp, foe_hp, strengths, losses",
    [
        # attacker type and HP, Warrior defender's HP -> strengths used, HP lost by each
        ("warrior", 100, 100, (20, 20), (30, 30)),
        ("warrior", 50, 100, (15, 20), (37, 25)),
        ("warrior", 100, 50, (20, 15), (25, 37)),
        ("warrior", 10, 100, (11, 20), (10, 21)),  # 43 in return, but only 10 HP to lose
        ("bronze_armed_warrior", 100, 100, (30, 20), (20, 45)),
        ("bronze_armed_warrior", 50, 100, (25, 20), (25, 37)),
        ("bronze_armed_warrior", 10, 100, (21, 20), (10, 31)),
        ("bronze_armed_warrior", 100, 50, (30, 15), (0, 50)),  # kills: nothing in return
    ],
)
def test_exchange_uses_the_hp_before_the_attack(
    client: TestClient, kind: str, hp: int, foe_hp: int,
    strengths: tuple[int, int], losses: tuple[int, int],
) -> None:
    match_id, tokens, _ = _start_world_match(client)
    a_pos, d_pos = _place_adjacent_smooth(match_id)
    _edit_unit(match_id, 2, type_id=kind, current_hp=hp)
    _edit_unit(match_id, 4, current_hp=foe_hp)
    body = _post(client, match_id, _attack(0, 2, 4), tokens[0]).json()
    assert body["accepted"] is True
    ev = body["event"]
    assert (ev["attacker_strength"], ev["defender_strength"]) == strengths
    assert (ev["attacker_damage_taken"], ev["defender_damage_taken"]) == losses
    assert (ev["attacker_hp_after"], ev["defender_hp_after"]) == (hp - losses[0], foe_hp - losses[1])
    killed = ev["defender_killed"]
    assert killed is (foe_hp == losses[1]) and ev["retaliated"] is not killed
    assert ev["attacker_killed"] is (hp == losses[0])

    units = {u["id"]: u for u in body["snapshot"]["units"]}
    assert all(u["current_hp"] > 0 for u in units.values())
    if ev["attacker_killed"]:
        assert 2 not in units and units[4]["position"] == list(d_pos)
        return
    assert units[2]["position"] == list(d_pos if killed else a_pos)
    assert units[2]["remaining_movement"] == 0 and units[2]["has_attacked"] is True
    reason = "unknown_defender" if killed else "attacker_already_attacked"
    _assert_reject(_post(client, match_id, _attack(0, 2, 4), tokens[0]), reason)


def test_served_strength_follows_damage_and_reopening(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _place_adjacent_smooth(match_id)
    assert _shown(client, match_id, tokens, 2) == {
        "unit_id": 2, "current_hp": 100, "strength": 20, "base": 20, "wounded": 0,
    }
    assert _shown(client, match_id, tokens, 1) is None  # a settler has no strength
    _post(client, match_id, _attack(0, 2, 4), tokens[0])
    want = {"unit_id": 2, "current_hp": 70, "strength": 17, "base": 20, "wounded": 3}
    assert _shown(client, match_id, tokens, 2) == want
    with TestClient(app) as again:
        assert _shown(again, match_id, tokens, 2) == want
    _post(client, match_id, _end_turn(0), tokens[0])
    ev = _post(client, match_id, _attack(1, 4, 2), tokens[1]).json()["event"]
    assert (ev["attacker_strength"], ev["defender_strength"]) == (17, 17)  # what was shown


def test_settlers_still_neither_attack_nor_are_attacked(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _place_adjacent_smooth(match_id)
    _edit_unit(match_id, 2, type_id="settler", current_hp=50)
    assert world_actions.unit_combat_strength({"type_id": "settler", "current_hp": 50}) is None
    _assert_reject(_post(client, match_id, _attack(0, 2, 4), tokens[0]), "attacker_not_warrior")
    _edit_unit(match_id, 2, type_id="warrior")
    _edit_unit(match_id, 4, type_id="settler")
    _assert_reject(_post(client, match_id, _attack(0, 2, 4), tokens[0]), "defender_not_warrior")
