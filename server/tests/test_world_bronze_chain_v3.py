"""Stone Tools -> Basic Mining -> Bronze Alloying -> Bronze-Armed Warrior on the
world path, over HTTP with two seat tokens."""

from __future__ import annotations

from fastapi.testclient import TestClient

from app.domain.map_content_loader import load_world_map
from app.storage import file_store
from test_world_found_city_v3 import _get_legal
from test_world_map_actions_v3 import _assert_reject, _post, _start_world_match
from test_world_research_hearth_v3 import _ok, _progress, _projects, _research, _round
from test_world_set_city_production_v3 import _found_capital, _set_prod
from world_read import read

BRONZE = "produce_unit:bronze_armed_warrior"
CHAIN = [("stone_tools", 6), ("basic_mining", 10), ("bronze_alloying", 18)]


def _choices(client, match_id, tokens) -> list[str]:
    body = _get_legal(client, match_id, 0, token=tokens[0]).json()
    return [a["science_id"] for a in body["research_actions"]]


def test_chain_needs_its_order_and_delivers_the_unit(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _found_capital(client, match_id, tokens[0])
    for locked in ("basic_mining", "bronze_alloying"):
        _assert_reject(_post(client, match_id, _research(0, locked), tokens[0]), "prerequisites_not_met")

    opened = {"stone_tools": "basic_mining", "basic_mining": "bronze_alloying"}
    for science_id, cost in CHAIN:
        _assert_reject(_post(client, match_id, _set_prod(0, 1, BRONZE), tokens[0]), "city_project_not_unlocked")
        assert BRONZE not in _projects(client, match_id, tokens)
        assert science_id in _choices(client, match_id, tokens)
        _ok(client, match_id, _research(0, science_id), tokens)
        for _ in range(cost - 1):
            snap = _round(client, match_id, tokens)
        assert science_id not in _progress(snap, 0)["completed_progress_ids"]
        snap = _round(client, match_id, tokens)
        assert science_id in _progress(snap, 0)["completed_progress_ids"]
        if science_id in opened:
            assert opened[science_id] in _choices(client, match_id, tokens)

    # Warrior and Settler stay available, no Armory is needed, and the
    # opponent has unlocked nothing.
    assert set(_projects(client, match_id, tokens)) == {
        BRONZE, "produce_unit:settler", "produce_unit:warrior"
    }
    assert BRONZE not in {t["target_id"] for t in _progress(snap, 1)["unlocked_targets"]}

    known = {u["id"] for u in snap["units"]}
    snap = _ok(client, match_id, _set_prod(0, 1, BRONZE), tokens)
    assert snap["cities"][0]["current_project"]["cost"] == 12
    snap["cities"][0]["current_project"]["progress"] = 9
    snap["cities"][0]["population"] = 1  # one worker on open ground: 1 per turn
    file_store.write_snapshot(match_id, snap)
    for _ in range(2):
        snap = _round(client, match_id, tokens)
        assert {u["id"] for u in snap["units"]} == known
    snap = _round(client, match_id, tokens)
    new = [u for u in snap["units"] if u["id"] not in known]
    assert [(u["type_id"], u["owner_id"], u["current_hp"]) for u in new] == [
        ("bronze_armed_warrior", 0, 100)
    ]
    # A reconnecting client reads the same stored research and unit.
    again = read(client, match_id).json()["snapshot"]
    assert again == file_store.read_snapshot(match_id) == snap


def test_bronze_armed_warrior_fights_with_its_own_strength(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    snap = file_store.read_snapshot(match_id)
    mine = next(u for u in snap["units"] if u["owner_id"] == 0 and u["type_id"] == "warrior")
    enemy = next(u for u in snap["units"] if u["owner_id"] == 1 and u["type_id"] == "warrior")
    body = _get_legal(client, match_id, 0, token=tokens[0], selected_unit_id=mine["id"]).json()
    wm = load_world_map(snap["map"]["map_id"])
    level = wm.tile_elevation(*mine["position"])
    enemy["position"] = next(
        a["to"] for a in body["actions"]
        if a["action_type"] == "move_unit" and wm.tile_elevation(*a["to"]) == level
    )
    mine["type_id"] = "bronze_armed_warrior"
    file_store.write_snapshot(match_id, snap)
    after = _ok(client, match_id, {
        "schema_version": 1, "action_type": "attack_unit", "actor_id": 0,
        "attacker_id": mine["id"], "defender_id": enemy["id"],
    }, tokens)
    hp = {u["id"]: u["current_hp"] for u in after["units"]}
    assert (hp[enemy["id"]], hp[mine["id"]]) == (55, 80)  # 30 vs 20: deals 45, takes 20
