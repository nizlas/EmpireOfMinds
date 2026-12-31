"""Two unit slots per tile, linked escort and capture of settlers on the world path."""

from __future__ import annotations

import re
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from app.domain import world_actions
from app.domain.content import unit_definitions
from app.domain.tile_occupancy import Occupant, has_room
from app.main import app
from app.storage import file_store
from test_world_combat_v3 import _attack, _place_adjacent_cliff, _place_smooth_chain
from test_world_found_city_v3 import _get_legal, _seed_city
from test_world_map_actions_v3 import _assert_reject, _end_turn, _move, _post, _start_world_match

# Units of a fresh match: 1 settler and 2 warrior of player 0, 3 settler and 4 warrior of player 1.


def _unit(snap: dict, unit_id: int) -> dict:
    return next(u for u in snap["units"] if u["id"] == unit_id)


def _edit(match_id: str, unit_id: int, **fields) -> None:
    """Test fixture only."""
    snap = file_store.read_snapshot(match_id)
    _unit(snap, unit_id).update(fields)
    file_store.write_snapshot(match_id, snap)


def _drop(match_id: str, *unit_ids: int) -> None:
    """Test fixture only."""
    snap = file_store.read_snapshot(match_id)
    snap["units"] = [u for u in snap["units"] if u["id"] not in unit_ids]
    file_store.write_snapshot(match_id, snap)


def _escort(actor: int, unit_id: int, active: bool = True) -> dict:
    return {
        "schema_version": 1, "action_type": "set_escort", "actor_id": actor,
        "unit_id": unit_id, "active": active,
    }


def _capture(actor: int, attacker: int, target: int) -> dict:
    return {**_attack(actor, attacker, target), "action_type": "capture_unit"}


def _found(actor: int, unit_id: int, pos) -> dict:
    return {
        "schema_version": 1, "action_type": "found_city", "actor_id": actor,
        "unit_id": unit_id, "position": list(pos),
    }


class Game:
    """One match, its tokens, and a check of the tile rules after every action."""

    def __init__(self, client: TestClient) -> None:
        self.client = client
        self.id, self.tokens, _ = _start_world_match(client)
        self.a, self.b, self.c = _place_smooth_chain(self.id)
        _edit(self.id, 1, position=list(self.a))
        _edit(self.id, 4, position=list(self.b))

    def do(self, action: dict) -> dict:
        r = _post(self.client, self.id, action, self.tokens[action["actor_id"]])
        assert r.status_code == 200 and r.json()["accepted"] is True, r.text
        snap = r.json()["snapshot"]
        assert snap == file_store.read_snapshot(self.id)
        assert snap["revision"] == r.json()["event"]["revision"]
        check_tiles(snap)
        self.event = r.json()["event"]
        return snap

    def refuse(self, action: dict, reason: str) -> None:
        before = file_store.read_snapshot(self.id), file_store.read_events(self.id)
        _assert_reject(_post(self.client, self.id, action, self.tokens[action["actor_id"]]), reason)
        assert (file_store.read_snapshot(self.id), file_store.read_events(self.id)) == before

    def rows(self, unit_id: int, actor: int = 0) -> list[dict]:
        return _get_legal(
            self.client, self.id, actor, token=self.tokens[actor], selected_unit_id=unit_id
        ).json()["actions"]

    def kinds(self, unit_id: int, actor: int = 0) -> set[str]:
        return {a["action_type"] for a in self.rows(unit_id, actor)}

    def next_own_turn(self) -> dict:
        self.do(_end_turn(0))
        return self.do(_end_turn(1))


def check_tiles(snap: dict) -> None:
    by_tile: dict[tuple, list[dict]] = {}
    for u in snap["units"]:
        by_tile.setdefault(tuple(u["position"]), []).append(u)
    for units in by_tile.values():
        slots = [unit_definitions.tile_slot(u["type_id"]) for u in units]
        assert len(set(slots)) == len(slots) and len({u["owner_id"] for u in units}) == 1, units
    for u in snap["units"]:
        if "escorted_by" in u:
            guard = _unit(snap, u["escorted_by"])
            assert (guard["position"], guard["owner_id"]) == (u["position"], u["owner_id"])


@pytest.fixture()
def game(client: TestClient) -> Game:
    return Game(client)


# ------------------------------------------------------------------ two slots


def test_a_tile_takes_one_of_each_kind_and_one_owner() -> None:
    settler, warrior = Occupant(0, "settler"), Occupant(0, "warrior")
    assert has_room(settler, []) and has_room(settler, [warrior]) and has_room(warrior, [settler])
    assert not has_room(settler, [settler]) and not has_room(warrior, [warrior])
    assert not has_room(Occupant(0, "bronze_armed_warrior"), [warrior])
    assert not has_room(settler, [Occupant(1, "warrior")])
    assert not has_room(warrior, [Occupant(1, "settler")])
    assert not has_room(warrior, [settler, warrior])


def test_slots_match_the_clients_categories() -> None:
    text = (
        Path(__file__).resolve().parents[2] / "game/domain/content/unit_definitions.gd"
    ).read_text(encoding="utf-8")
    for unit_type in unit_definitions.ids():
        category = re.search(r'"unit_%s": _row\(\s*"[^"]+",\s*"[^"]+",\s*"([^"]+)"' % unit_type, text)
        assert category.group(1) == unit_definitions.tile_slot(unit_type)


def test_units_share_a_tile_but_not_two_of_a_kind(game: Game) -> None:
    _drop(game.id, 4)
    _edit(game.id, 1, position=list(game.b))
    snap = game.do(_move(0, 2, game.a, game.b))
    assert _unit(snap, 1)["position"] == _unit(snap, 2)["position"] == list(game.b)
    assert "escorted_by" not in _unit(snap, 1)  # sharing a tile is not an escort
    _edit(game.id, 2, position=list(game.a), type_id="settler")
    game.refuse(_move(0, 2, game.a, game.b), "destination_occupied")
    _edit(game.id, 2, type_id="warrior")
    _edit(game.id, 1, type_id="bronze_armed_warrior")
    game.refuse(_move(0, 2, game.a, game.b), "destination_occupied")
    _edit(game.id, 1, type_id="settler", owner_id=1)
    game.refuse(_move(0, 2, game.a, game.b), "destination_occupied")
    assert all(a.get("to") != list(game.b) for a in game.rows(2))


@pytest.mark.parametrize(
    "present, project, at_centre",
    [
        ("warrior", "settler", True), ("settler", "warrior", True),
        ("settler", "bronze_armed_warrior", True),
        ("settler", "settler", False), ("warrior", "bronze_armed_warrior", False),
    ],
)
def test_delivery_uses_the_slot_of_the_new_unit(
    game: Game, present: str, project: str, at_centre: bool
) -> None:
    _drop(game.id, 1)
    _edit(game.id, 2, position=[1, 1], type_id=present)
    _seed_city(game.id, {
        "id": 1, "owner_id": 0, "position": [1, 1], "name": "C", "building_ids": [],
        "owned_tiles": [[1, 1]],
        "current_project": {"project_id": f"produce_unit:{project}", "progress": 12, "cost": 12},
    })
    new = _unit(game.next_own_turn(), 5)
    assert new["type_id"] == project and (new["position"] == [1, 1]) is at_centre


def test_two_cities_delivering_at_once_never_double_a_slot(game: Game) -> None:
    _drop(game.id, 1, 2)
    for i, pos in enumerate(([1, 1], [2, 1])):
        _seed_city(game.id, {
            "id": 1 + i, "owner_id": 0, "position": pos, "name": "C", "building_ids": [],
            "owned_tiles": [pos],
            "current_project": {"project_id": "produce_unit:warrior", "progress": 6, "cost": 6},
        })
    snap = file_store.read_snapshot(game.id)
    snap["units"].append({**_unit(snap, 4), "id": 5, "owner_id": 0, "position": [1, 1]})
    snap["next_unit_id"] = 6
    file_store.write_snapshot(game.id, snap)
    snap = game.next_own_turn()  # check_tiles: the first delivery takes the second's centre
    assert _unit(snap, 6)["position"] == [2, 1] and _unit(snap, 7)["position"] != [2, 1]


# --------------------------------------------------------------------- escort


def test_without_a_link_the_units_move_separately(game: Game) -> None:
    _drop(game.id, 4)
    snap = game.do(_move(0, 2, game.a, game.b))
    assert _unit(snap, 1)["position"] == list(game.a) and _unit(snap, 1)["remaining_movement"] == 2


@pytest.mark.parametrize("mover, other", [(1, 2), (2, 1)])
def test_a_linked_pair_moves_together_and_both_pay(game: Game, mover: int, other: int) -> None:
    _drop(game.id, 4)
    snap = game.do(_escort(0, other))
    assert _unit(snap, 1)["escorted_by"] == 2 and "escorted_by" not in _unit(snap, 2)
    snap = game.do(_move(0, mover, game.a, game.b))
    assert game.event["escort_partner_id"] == other
    for i in (1, 2):
        assert (_unit(snap, i)["position"], _unit(snap, i)["remaining_movement"]) == (list(game.b), 1)
    snap = game.do(_move(0, other, game.b, game.c))
    assert [_unit(snap, i)["remaining_movement"] for i in (1, 2)] == [0, 0]
    game.refuse(_move(0, mover, game.c, game.b), "movement_exhausted")


@pytest.mark.parametrize("spent, fresh", [(1, 2), (2, 1)])
def test_the_one_with_least_movement_limits_the_pair(game: Game, spent: int, fresh: int) -> None:
    _drop(game.id, 4)
    _edit(game.id, spent, remaining_movement=0)
    snap = game.do(_escort(0, 1))
    assert _unit(snap, spent)["remaining_movement"] == 0  # linking gives nothing back
    game.refuse(_move(0, fresh, game.a, game.b), "escort_movement_exhausted")
    assert game.kinds(fresh) - {"found_city"} == {"set_escort"}
    snap = game.do(_escort(0, 1, False))
    assert "escorted_by" not in _unit(snap, 1) and _unit(snap, spent)["remaining_movement"] == 0
    snap = game.do(_move(0, fresh, game.a, game.b))
    assert _unit(snap, spent)["position"] == list(game.a)


def test_the_target_tile_needs_room_for_both(game: Game) -> None:
    for blocker in ("settler", "warrior"):
        _edit(game.id, 4, owner_id=0, type_id=blocker)
        game.do(_escort(0, 1))
        for mover in (1, 2):
            game.refuse(_move(0, mover, game.a, game.b), "destination_occupied")
        game.do(_escort(0, 1, False))


def test_a_cliff_stops_the_pair(game: Game) -> None:
    _place_adjacent_cliff(game.id)
    a, b = _unit(file_store.read_snapshot(game.id), 2)["position"], _unit(file_store.read_snapshot(game.id), 4)["position"]
    _drop(game.id, 4)
    _edit(game.id, 1, position=a)
    game.do(_escort(0, 2))
    game.refuse(_move(0, 1, a, b), "destination_cliff_blocked")


def test_linking_is_refused_when_it_makes_no_sense(game: Game) -> None:
    game.refuse(_escort(0, 1, False), "escort_already_set")
    game.refuse(_escort(0, 3), "unit_not_owned_by_player")
    game.refuse(_escort(0, 99), "unknown_unit")
    game.refuse(_escort(1, 4), "not_current_player")
    game.refuse({**_escort(0, 1), "active": 1}, "malformed_action")
    game.do(_escort(0, 1))
    game.refuse(_escort(0, 2), "escort_already_set")
    _edit(game.id, 1, position=list(game.c))
    game.refuse(_escort(0, 2), "no_unit_to_escort")


def test_link_is_saved_and_survives_turns(game: Game) -> None:
    before = game.do(_escort(0, 1))
    with TestClient(app) as again:
        assert again.get(f"/v1/matches/{game.id}").json()["snapshot"] == before
        game.client = again
        assert [a["active"] for a in game.rows(2) if a["action_type"] == "set_escort"] == [False]
        assert _unit(game.next_own_turn(), 1)["escorted_by"] == 2


def test_founding_ends_the_link_and_needs_no_movement(game: Game) -> None:
    game.do(_escort(0, 1))
    _edit(game.id, 1, remaining_movement=0)
    snap = game.do(_found(0, 1, game.a))
    assert [u["id"] for u in snap["units"]] == [2, 3, 4]
    assert _unit(snap, 2)["position"] == list(game.a)
    assert "set_escort" not in game.kinds(2) and "move_unit" in game.kinds(2)


# --------------------------------------------------------------------- combat


def test_defender_survives_and_the_pair_stays(game: Game) -> None:
    game.do(_escort(0, 1))
    snap = game.do(_attack(0, 2, 4))
    assert (game.event["attacker_strength"], game.event["defender_strength"]) == (20, 20)
    assert _unit(snap, 1)["escorted_by"] == 2 and _unit(snap, 1)["current_hp"] == 100
    assert [_unit(snap, i)["position"] for i in (1, 2, 4)] == [list(game.a), list(game.a), list(game.b)]
    assert [_unit(snap, i)["remaining_movement"] for i in (1, 2)] == [2, 0]
    # Neither changing the selected unit nor the link gives another action.
    assert game.kinds(2) == {"set_escort"}
    game.refuse(_move(0, 1, game.a, game.b), "destination_occupied")
    game.do(_escort(0, 1, False))
    game.do(_escort(0, 2))
    game.refuse(_attack(0, 2, 4), "attacker_already_attacked")


def test_dying_attacker_leaves_its_escort_behind_unlinked(game: Game) -> None:
    game.do(_escort(0, 1))
    _edit(game.id, 2, current_hp=5)
    snap = game.do(_attack(0, 2, 4))
    assert game.event["attacker_killed"] is True
    assert _unit(snap, 1)["position"] == list(game.a) and "escorted_by" not in _unit(snap, 1)
    assert _unit(snap, 1)["remaining_movement"] == 2


@pytest.mark.parametrize("from_city", [False, True])
def test_winning_pair_takes_the_tile_together(game: Game, from_city: bool) -> None:
    if from_city:
        _seed_city(game.id, {
            "id": 1, "owner_id": 0, "position": list(game.a), "name": "C", "building_ids": [],
            "owned_tiles": [list(game.a)], "current_project": None,
        })
    game.do(_escort(0, 1))
    _edit(game.id, 4, current_hp=1)
    snap = game.do(_attack(0, 2, 4))
    for i in (1, 2):
        assert (_unit(snap, i)["position"], _unit(snap, i)["remaining_movement"]) == (list(game.b), 0)
    assert _unit(snap, 1)["escorted_by"] == 2 and "just_captured" not in _unit(snap, 1)
    assert "captured_unit_ids" not in game.event


def test_unlinked_companion_stays_when_the_attacker_advances(game: Game) -> None:
    _edit(game.id, 4, current_hp=1)
    snap = game.do(_attack(0, 2, 4))
    assert _unit(snap, 2)["position"] == list(game.b) and _unit(snap, 1)["position"] == list(game.a)


@pytest.mark.parametrize("action", [_attack(0, 2, 4), _capture(0, 2, 4)])
def test_attack_is_refused_before_damage_if_the_escort_cannot_follow(game: Game, action: dict) -> None:
    if action["action_type"] == "capture_unit":
        _edit(game.id, 4, type_id="settler")
    game.do(_escort(0, 1))
    _edit(game.id, 1, remaining_movement=0)
    game.refuse(action, "escort_movement_exhausted")
    assert game.kinds(2) == {"set_escort"}
    game.do(_escort(0, 1, False))
    assert action in game.rows(2)
    game.do(action)


def test_plain_combat_is_unchanged(game: Game) -> None:
    _edit(game.id, 1, position=list(game.c))
    snap = game.do(_attack(0, 2, 4))
    assert [_unit(snap, i)["current_hp"] for i in (2, 4)] == [70, 70]
    assert "captured_unit_ids" not in game.event


# -------------------------------------------------------------------- capture


def _settler_on_b(game: Game, guarded: bool, guard_hp: int = 1) -> None:
    """Enemy settler 3 on b, with warrior 4 there or out of the way."""
    _edit(game.id, 3, position=list(game.b), current_hp=60)
    if guarded:
        _edit(game.id, 4, current_hp=guard_hp)
    else:
        _drop(game.id, 4)


def _assert_captured(game: Game, snap: dict, pos) -> None:
    got = _unit(snap, 3)
    assert got == {
        **got, "owner_id": 0, "position": list(pos), "remaining_movement": 0,
        "just_captured": True, "current_hp": 60,
    }
    assert "escorted_by" not in got and game.event["captured_unit_ids"] == [3]
    game.refuse(_found(0, 3, pos), "unit_just_captured")
    assert "found_city" not in game.kinds(3)


@pytest.mark.parametrize("guarded", [False, True])
@pytest.mark.parametrize("escorting", [False, True])
def test_capture_with_and_without_guard_and_own_escort(
    game: Game, guarded: bool, escorting: bool
) -> None:
    _settler_on_b(game, guarded)
    if guarded:
        _edit(game.id, 3, escorted_by=4)
    if escorting:
        game.do(_escort(0, 1))
    else:
        _drop(game.id, 1)
    action = _attack(0, 2, 4) if guarded else _capture(0, 2, 3)
    assert [a for a in game.rows(2) if "defender_id" in a] == [action]
    snap = game.do(action)
    attacker = _unit(snap, 2)
    assert (attacker["position"], attacker["remaining_movement"], attacker["has_attacked"]) == (
        list(game.b), 0, True)
    assert attacker["current_hp"] == 100
    if escorting:
        own = _unit(snap, 1)
        assert (own["position"], own["remaining_movement"], own["escorted_by"]) == (list(game.b), 0, 2)
    _assert_captured(game, snap, game.a if escorting else game.b)

    # Saved with the match; free to act from the owner's next turn.
    with TestClient(app) as again:
        game.client = again
        game.refuse(_found(0, 3, _unit(snap, 3)["position"]), "unit_just_captured")
        assert _unit(game.do(_end_turn(0)), 3)["just_captured"] is True
        snap = game.do(_end_turn(1))
        assert "just_captured" not in _unit(snap, 3) and _unit(snap, 3)["remaining_movement"] == 2
        snap = game.do(_found(0, 3, _unit(snap, 3)["position"]))
        assert snap["cities"][0]["owner_id"] == 0


def test_failed_attack_captures_nothing(game: Game) -> None:
    _settler_on_b(game, guarded=True, guard_hp=100)
    _edit(game.id, 3, escorted_by=4)
    game.refuse(_capture(0, 2, 3), "target_is_protected")
    snap = game.do(_attack(0, 2, 4))
    assert _unit(snap, 3)["owner_id"] == 1 and _unit(snap, 3)["escorted_by"] == 4


def test_what_cannot_capture_or_be_captured(game: Game) -> None:
    _settler_on_b(game, guarded=False)
    game.refuse(_attack(0, 2, 3), "defender_not_warrior")
    game.refuse(_capture(0, 1, 3), "attacker_not_warrior")
    game.refuse(_capture(0, 2, 1), "cannot_attack_own_unit")
    game.refuse(_capture(0, 2, 99), "unknown_defender")
    _edit(game.id, 2, remaining_movement=0)
    game.refuse(_capture(0, 2, 3), "movement_exhausted")
    _edit(game.id, 2, remaining_movement=2, has_attacked=True)
    game.refuse(_capture(0, 2, 3), "attacker_already_attacked")
    _edit(game.id, 2, has_attacked=False)
    _edit(game.id, 3, position=[2, 14])
    game.refuse(_capture(0, 2, 3), "defender_not_adjacent")
    _edit(game.id, 3, position=list(game.b), type_id="warrior")
    game.refuse(_capture(0, 2, 3), "target_cannot_be_captured")


def test_capture_does_not_cross_a_cliff(game: Game) -> None:
    _place_adjacent_cliff(game.id)
    _edit(game.id, 4, type_id="settler")
    game.refuse(_capture(0, 2, 4), "attack_cliff_blocked")
    assert "capture_unit" not in game.kinds(2)


def test_recaptured_settler_waits_again(game: Game) -> None:
    _edit(game.id, 3, position=list(game.c))
    _edit(game.id, 1, position=list(game.b))
    _edit(game.id, 2, position=[1, 1])
    _edit(game.id, 4, position=list(game.a))
    game.do(_end_turn(0))
    snap = game.do(_capture(1, 4, 1))
    assert _unit(snap, 1)["owner_id"] == 1 and _unit(snap, 1)["just_captured"] is True


def test_capture_on_a_city_tile_leaves_the_city_alone(game: Game) -> None:
    _settler_on_b(game, guarded=False)
    city = {
        "id": 1, "owner_id": 1, "position": list(game.b), "name": "C", "building_ids": ["palace"],
        "owned_tiles": [list(game.b)], "current_project": None,
    }
    _seed_city(game.id, city)
    before = file_store.read_snapshot(game.id)["cities"]
    assert game.do(_capture(0, 2, 3))["cities"] == before


def test_unit_rows_without_the_new_fields_still_work(game: Game) -> None:
    """Older matches store neither field; nothing is written until it is used."""
    stored = file_store.read_snapshot(game.id)["units"]
    assert not any("escorted_by" in u or "just_captured" in u for u in stored)
    assert world_actions.escort_partner(file_store.read_snapshot(game.id), stored[0]) is None
