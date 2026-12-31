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
    snap = _ok(client, match_id, _move(0, 2, (3, 1), (3, 0)), tokens)
    assert (_left(snap, 2), _left(snap, 1)) == (0, 2)  # each unit has its own
    assert _kinds(client, match_id, tokens, 2) == []

    before, events = file_store.read_snapshot(match_id), file_store.read_events(match_id)
    _assert_reject(_post(client, match_id, _move(0, 2, (3, 0), (2, 0)), tokens[0]), "movement_exhausted")
    assert file_store.read_snapshot(match_id) == before
    assert file_store.read_events(match_id) == events

    snap = _ok(client, match_id, _end_turn(0), tokens)
    assert _left(snap, 2) == 0  # still spent during the opponent's turn
    snap = _ok(client, match_id, _move(1, 4, (2, 13), (3, 13)), tokens)
    assert _left(snap, 4) == 1
    snap = _ok(client, match_id, _end_turn(1), tokens)
    assert (_left(snap, 2), _left(snap, 4)) == (2, 1)
    assert "move_unit" in _kinds(client, match_id, tokens, 2)


def test_reads_and_a_restarted_server_give_nothing_back(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    snap = _ok(client, match_id, _move(0, 2, (2, 1), (3, 1)), tokens)
    with TestClient(app) as again:
        for _ in range(2):
            assert again.get(f"/v1/matches/{match_id}").json()["snapshot"] == snap
            _kinds(again, match_id, tokens, 2)
        snap = _ok(again, match_id, _move(0, 2, (3, 1), (3, 0)), tokens)
        assert _left(snap, 2) == 0
        _assert_reject(
            _post(again, match_id, _move(0, 2, (3, 0), (2, 0)), tokens[0]), "movement_exhausted"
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
    assert client.get(f"/v1/matches/{match_id}").json()["snapshot"] == old  # reading rewrites nothing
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
