"""Movement points on the world path: cost, refill, attacks, founding, new units,
and that saving, reopening or a rejected action never gives points back."""

from __future__ import annotations

import re
from pathlib import Path

from fastapi.testclient import TestClient

from app.domain import movement_points
from app.domain.content import unit_definitions
from app.main import app
from app.storage import file_store
from test_world_combat_v3 import _attack, _place_smooth_chain
from test_world_found_city_v3 import _get_legal, _seed_city
from test_world_map_actions_v3 import _assert_reject, _end_turn, _move, _post, _start_world_match
from world_read import read

UNIT_TYPES = ("settler", "warrior", "bronze_armed_warrior")


def _ok(client, match_id, action, tokens) -> dict:
    r = _post(client, match_id, action, tokens[action["actor_id"]])
    assert r.status_code == 200 and r.json()["accepted"] is True, r.text
    return r.json()["snapshot"]


def _unit(snap: dict, unit_id: int) -> dict:
    return next(u for u in snap["units"] if u["id"] == unit_id)


def _left(snap: dict, unit_id: int) -> int:
    return _unit(snap, unit_id)["remaining_movement"]


def _edit_unit(match_id: str, unit_id: int, **fields) -> None:
    """Test fixture only."""
    snap = file_store.read_snapshot(match_id)
    _unit(snap, unit_id).update(fields)
    file_store.write_snapshot(match_id, snap)


def _kinds(client, match_id, tokens, unit_id: int, actor: int = 0) -> list[str]:
    body = _get_legal(client, match_id, actor, token=tokens[actor], selected_unit_id=unit_id).json()
    return [a["action_type"] for a in body["actions"]]


def test_steps_are_paid_and_only_the_owners_next_turn_refills(client: TestClient) -> None:
    match_id, tokens, data = _start_world_match(client)
    assert [_left(file_store.read_snapshot(match_id), i) for i in (1, 2, 3, 4)] == [2, 2, 2, 2]
    assert _left(_ok(client, match_id, _move(0, 2, (2, 1), (3, 1)), tokens), 2) == 1
    snap = _ok(client, match_id, _move(0, 2, (3, 1), (4, 0)), tokens)
    assert (_left(snap, 2), _left(snap, 1)) == (0, 2)  # each unit has its own
    assert _kinds(client, match_id, tokens, 2) == []

    before, events = file_store.read_snapshot(match_id), file_store.read_events(match_id)
    _assert_reject(_post(client, match_id, _move(0, 2, (4, 0), (3, 1)), tokens[0]), "movement_exhausted")
    assert file_store.read_snapshot(match_id) == before
    assert file_store.read_events(match_id) == events

    snap = _ok(client, match_id, _end_turn(0), tokens)
    assert _left(snap, 2) == 0  # still spent during the opponent's turn
    snap = _ok(client, match_id, _move(1, 4, (2, 13), (2, 12)), tokens)
    assert _left(snap, 4) == 1
    snap = _ok(client, match_id, _end_turn(1), tokens)
    assert (_left(snap, 2), _left(snap, 4)) == (2, 1)
    assert "move_unit" in _kinds(client, match_id, tokens, 2)


def test_reads_and_a_restarted_server_give_nothing_back(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    snap = _ok(client, match_id, _move(0, 2, (2, 1), (3, 1)), tokens)
    with TestClient(app) as again:
        for _ in range(2):
            assert read(again, match_id).json()["snapshot"] == snap
            _kinds(again, match_id, tokens, 2)
        snap = _ok(again, match_id, _move(0, 2, (3, 1), (4, 0)), tokens)
        assert _left(snap, 2) == 0
        _assert_reject(
            _post(again, match_id, _move(0, 2, (4, 0), (3, 1)), tokens[0]), "movement_exhausted"
        )


def test_a_blocked_step_costs_nothing(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _edit_unit(match_id, 2, position=[-7, 14])  # a cliff towards (-6, 14)
    before = file_store.read_snapshot(match_id)
    r = _post(client, match_id, _move(0, 2, (-7, 14), (-6, 14)), tokens[0])
    _assert_reject(r, "destination_cliff_blocked")
    assert file_store.read_snapshot(match_id) == before


def test_attack_needs_a_point_and_spends_the_rest(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    a, b, c = _place_smooth_chain(match_id)  # own warrior at a, enemy at c
    _edit_unit(match_id, 2, position=list(b), remaining_movement=0)
    assert _kinds(client, match_id, tokens, 2) == []
    _assert_reject(_post(client, match_id, _attack(0, 2, 4), tokens[0]), "movement_exhausted")

    _edit_unit(match_id, 2, position=list(a), remaining_movement=2)
    _ok(client, match_id, _move(0, 2, a, b), tokens)
    assert "attack_unit" in _kinds(client, match_id, tokens, 2)
    snap = _ok(client, match_id, _attack(0, 2, 4), tokens)
    assert _left(snap, 2) == 0 and _unit(snap, 4)["remaining_movement"] == 2  # defending is free
    _assert_reject(_post(client, match_id, _attack(0, 2, 4), tokens[0]), "attacker_already_attacked")
    _assert_reject(_post(client, match_id, _move(0, 2, b, a), tokens[0]), "unit_already_attacked")

    _ok(client, match_id, _end_turn(0), tokens)
    snap = _ok(client, match_id, _end_turn(1), tokens)
    assert _left(snap, 2) == 2 and _unit(snap, 2)["has_attacked"] is False
    _edit_unit(match_id, 4, current_hp=1)
    snap = _ok(client, match_id, _attack(0, 2, 4), tokens)  # from full: the rest is lost too
    assert _unit(snap, 2)["position"] == list(c) and _left(snap, 2) == 0  # taking the tile is no step


def test_founding_needs_no_point_and_new_units_start_full(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _edit_unit(match_id, 1, remaining_movement=0)
    assert _kinds(client, match_id, tokens, 1) == ["found_city"]
    snap = _ok(client, match_id, {
        "schema_version": 1, "action_type": "found_city", "actor_id": 0,
        "unit_id": 1, "position": [1, 1],
    }, tokens)
    assert all(u["id"] != 1 for u in snap["units"])
    for i, project in enumerate(["produce_unit:bronze_armed_warrior", "produce_unit:settler"]):
        _seed_city(match_id, {
            "id": 10 + i, "owner_id": 0, "position": [3, 3 + 3 * i], "name": f"S{i}",
            "building_ids": [], "owned_tiles": [[3, 3 + 3 * i]],
            "current_project": {"project_id": project, "progress": 12, "cost": 12},
        })
    _ok(client, match_id, _end_turn(0), tokens)
    snap = _ok(client, match_id, _end_turn(1), tokens)
    new = {u["type_id"]: u["remaining_movement"] for u in snap["units"] if u["id"] > 4}
    assert new == {"bronze_armed_warrior": 2, "settler": 2}


def test_match_saved_before_movement_points_keeps_working(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    old = file_store.read_snapshot(match_id)
    for u in old["units"]:
        del u["remaining_movement"]
    file_store.write_snapshot(match_id, old)
    assert read(client, match_id).json()["snapshot"] == old  # reading rewrites nothing
    snap = _ok(client, match_id, _move(0, 2, (2, 1), (3, 1)), tokens)
    assert _left(snap, 2) == 1 and "remaining_movement" not in _unit(snap, 1)
    _edit_unit(match_id, 1, type_id="warrior", has_attacked=True)
    assert _kinds(client, match_id, tokens, 1) == []
    snap = _ok(client, match_id, _end_turn(0), tokens)
    assert (_left(snap, 3), _left(snap, 4)) == (2, 2)


def test_budgets_come_from_definitions_shared_with_the_client() -> None:
    text = (
        Path(__file__).resolve().parents[2] / "game/domain/content/unit_definitions.gd"
    ).read_text(encoding="utf-8")
    for unit_type in UNIT_TYPES:
        row = re.search(
            r'"unit_%s": _row\(\s*"[^"]+",\s*"[^"]+",\s*"[^"]+",\s*\d+,\s*\d+,\s*(\d+),' % unit_type, text
        )
        assert int(row.group(1)) == movement_points.full(unit_type) == 2
        assert unit_definitions.max_movement_for_type(unit_type) == 2


def _rows(client, match_id, tokens, unit_id: int) -> tuple[set, list]:
    """Where the unit can step now, and how far it reaches this turn."""
    body = _get_legal(client, match_id, 0, token=tokens[0], selected_unit_id=unit_id).json()
    return {tuple(a["to"]) for a in body["actions"] if "to" in a}, body["reachable_tiles"]


# Around (2, 1): (2, 0), (3, 0) and (1, 0) are forest, (1, 1), (3, 1), (4, 0) open.
def test_a_step_into_forest_costs_two(client: TestClient) -> None:
    assert (movement_points.step_cost(False), movement_points.step_cost(True)) == (1, 2)
    match_id, tokens, _ = _start_world_match(client)
    snap = _ok(client, match_id, _move(0, 2, (2, 1), (2, 0)), tokens)
    assert _left(snap, 2) == 0

    _edit_unit(match_id, 2, position=[2, 1], remaining_movement=1)
    steps, _ = _rows(client, match_id, tokens, 2)
    assert (2, 0) not in steps and (3, 1) in steps
    before = file_store.read_snapshot(match_id)
    _assert_reject(_post(client, match_id, _move(0, 2, (2, 1), (2, 0)), tokens[0]), "not_enough_movement")
    assert file_store.read_snapshot(match_id) == before

    # Leaving forest costs what the open tile costs.
    _edit_unit(match_id, 2, position=[2, 0], remaining_movement=1)
    assert _left(_ok(client, match_id, _move(0, 2, (2, 0), (2, 1)), tokens), 2) == 0


def test_a_linked_pair_needs_two_points_each_for_forest(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _edit_unit(match_id, 1, position=[2, 1], escorted_by=2, remaining_movement=1)
    _assert_reject(
        _post(client, match_id, _move(0, 2, (2, 1), (2, 0)), tokens[0]), "escort_movement_exhausted"
    )
    _edit_unit(match_id, 1, remaining_movement=2)
    snap = _ok(client, match_id, _move(0, 2, (2, 1), (2, 0)), tokens)
    assert (_left(snap, 1), _left(snap, 2)) == (0, 0)


def test_an_own_city_in_forest_costs_one(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _seed_city(match_id, {
        "id": 10, "owner_id": 0, "position": [2, 0], "name": "S", "building_ids": [],
        "owned_tiles": [[2, 0]],
    })
    assert _left(_ok(client, match_id, _move(0, 2, (2, 1), (2, 0)), tokens), 2) == 1


def test_attacking_into_forest_still_needs_one_point(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _edit_unit(match_id, 1, position=[2, 1], escorted_by=2, remaining_movement=1)
    _edit_unit(match_id, 2, remaining_movement=1)
    _edit_unit(match_id, 4, position=[2, 0], current_hp=1)
    snap = _ok(client, match_id, _attack(0, 2, 4), tokens)
    assert _unit(snap, 2)["position"] == _unit(snap, 1)["position"] == [2, 0]


def test_reachable_tiles_follow_the_steps(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _edit_unit(match_id, 1, position=[-3, 6])
    _, reach = _rows(client, match_id, tokens, 2)
    assert [2, 1] not in reach and reach == sorted(reach)
    for near in ([2, 0], [3, 0], [3, 1], [4, 0], [1, 1], [0, 1]):
        assert near in reach  # forest beside it, open ground two steps away
    for far in ([1, 0], [3, 2], [4, 1]):
        assert far not in reach  # forest as the second step, and a cliff
    # Who stands there does not change how far the points last, only where one can go.
    _edit_unit(match_id, 4, position=[3, 1])
    steps, same = _rows(client, match_id, tokens, 2)
    assert same == reach and not {(3, 1), (4, 0)} & steps
    _seed_city(match_id, {
        "id": 10, "owner_id": 1, "position": [3, 1], "name": "S", "building_ids": [],
        "owned_tiles": [[3, 1]],
    })
    assert _rows(client, match_id, tokens, 2)[1] == reach
    snap = file_store.read_snapshot(match_id)
    file_store.write_snapshot(match_id, {**snap, "cities": []})

    _edit_unit(match_id, 2, remaining_movement=1)
    steps, reach = _rows(client, match_id, tokens, 2)
    assert sorted(steps | {(3, 1)}) == [tuple(t) for t in reach] and [2, 0] not in reach
    _edit_unit(match_id, 2, remaining_movement=0)
    before = file_store.read_snapshot(match_id)
    assert _rows(client, match_id, tokens, 2) == (set(), [])
    assert file_store.read_snapshot(match_id) == before  # asking changes nothing


def test_every_tile_shown_as_reachable_can_be_reached(client: TestClient) -> None:
    """Plays one legal step after another from all over the map."""
    from app.domain import world_actions
    from app.domain.map_content_loader import load_world_map

    match_id, _, _ = _start_world_match(client)
    wm = load_world_map(file_store.read_snapshot(match_id)["map"]["map_id"])
    for start in wm.tile_coords()[::5]:
        snap = file_store.read_snapshot(match_id)
        snap["units"] = [{**_unit(snap, 2), "position": list(start), "remaining_movement": 2}]

        def onward(at: dict, seen: set) -> set:
            here = tuple(at["units"][0]["position"])
            for to in wm.tile_coords():
                act = _move(0, 2, here, to)
                if world_actions.validate_move_unit_pre_map(at, act)["ok"] and (
                    world_actions.validate_move_unit_destination(wm, at, act)["ok"]
                ):
                    seen.add(to)
                    onward(world_actions.apply_move_unit(wm, at, act), seen)
            return seen

        assert set(world_actions.reachable_tiles(wm, snap, 2)) == onward(snap, set()) - {start}


def _way(path, unit_id=2, actor=0) -> dict:
    return {**_move(actor, unit_id, path[0], path[-1]), "path": [list(t) for t in path[1:]]}


def test_a_whole_way_is_one_action_with_the_steps_rules(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    body = _get_legal(client, match_id, 0, token=tokens[0], selected_unit_id=2).json()
    rows = {tuple(a["to"]): a for a in body["actions"] if a["action_type"] == "move_unit"}
    assert sorted(rows) == [tuple(t) for t in body["reachable_tiles"]]
    assert "path" not in rows[(3, 1)] and len(rows[(4, 0)]["path"]) == 2

    # Step by step in one match, all at once in another: the same outcome.
    other, other_tokens, _ = _start_world_match(client)
    row = rows[(4, 0)]
    at = (2, 1)
    for to in row["path"]:
        slow = _ok(client, other, _move(0, 2, at, to), other_tokens)
        at = tuple(to)
    r = _post(client, match_id, row, tokens[0]).json()
    assert r["accepted"] and r["snapshot"]["units"] == slow["units"]
    assert r["snapshot"]["knowledge"] == slow["knowledge"]  # what was seen on the way too
    assert r["snapshot"]["revision"] == 1 and r["event"]["path"] == row["path"]
    assert (r["event"]["from"], r["event"]["to"]) == ([2, 1], [4, 0])


def test_a_way_is_refused_whole(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    before = file_store.read_snapshot(match_id)
    for action, reason in (
        (_way([(2, 1), (3, 1), (4, 0), (5, 0)]), "movement_exhausted"),
        (_way([(2, 1), (4, 0)]), "destination_not_adjacent"),
        (_way([(2, 1), (3, 1), (2, 1), (3, 1)]), "movement_exhausted"),
        ({**_way([(2, 1), (3, 1), (4, 0)]), "to": [3, 1]}, "malformed_action"),
        ({**_move(0, 2, (2, 1), (3, 1)), "path": []}, "malformed_action"),
        ({**_move(0, 2, (2, 1), (3, 1)), "path": [[3, True]]}, "malformed_action"),
        ({**_move(0, 2, (2, 1), (3, 1)), "path": "x"}, "malformed_action"),
    ):
        _assert_reject(_post(client, match_id, action, tokens[0]), reason)
    assert file_store.read_snapshot(match_id) == before


def test_a_pair_walks_the_way_together(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _edit_unit(match_id, 1, position=[2, 1], escorted_by=2)
    r = _post(client, match_id, _way([(2, 1), (3, 1), (4, 0)]), tokens[0]).json()
    snap = r["snapshot"]
    assert _unit(snap, 1)["position"] == _unit(snap, 2)["position"] == [4, 0]
    assert _left(snap, 1) == _left(snap, 2) == 0 and r["event"]["escort_partner_id"] == 1


def test_something_unseen_in_the_way_stops_the_unit_before_it(client: TestClient, monkeypatch) -> None:
    """The refusal of the whole way must not give away what is out of sight."""
    from app.domain import player_knowledge

    match_id, tokens, _ = _start_world_match(client)
    _edit_unit(match_id, 4, position=[4, 0])
    sight = player_knowledge.visible_to
    monkeypatch.setattr(player_knowledge, "visible_to", lambda *a: sight(*a) - {(4, 0)})
    r = _post(client, match_id, _way([(2, 1), (3, 1), (4, 0)]), tokens[0]).json()
    assert r["accepted"] and (r["event"]["to"], r["event"]["path"]) == ([3, 1], [[3, 1]])
    assert _unit(r["snapshot"], 2)["position"] == [3, 1] and _left(r["snapshot"], 2) == 1
