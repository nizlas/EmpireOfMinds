"""Pottery Workshop and Storage Hall on the world path: unlock, cost, one per city,
+1 food each, and when the bonus counts."""

from __future__ import annotations

import re
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from app.domain.content import building_definitions
from app.domain.content import city_project_definitions as cpd
from app.storage import file_store
from test_world_city_economy_v3 import _served
from test_world_found_city_v3 import _get_legal
from test_world_map_actions_v3 import _assert_reject, _post, _start_world_match
from test_world_production_v3 import _end_turn
from test_world_research_hearth_v3 import (
    _city, _event_types, _ok, _progress, _projects, _research, _round,
)
from test_world_set_city_production_v3 import _found_capital, _set_prod
from world_read import read

POTTERY, STORAGE = "build:pottery_workshop", "build:storage_hall"
CHAINS = {
    POTTERY: [("controlled_fire", 6), ("pottery_craft", 10)],
    STORAGE: [("foraging_systems", 6), ("seasonal_calendars", 10)],
}


def _learn(client, match_id, tokens, project: str) -> dict:
    """Research the project's techs by ordinary turns; it stays locked until the last."""
    for tech, cost in CHAINS[project]:
        _ok(client, match_id, _research(0, tech), tokens)
        for _ in range(cost):
            assert project not in _projects(client, match_id, tokens)
            snap = _round(client, match_id, tokens)
    return snap


def _start(client: TestClient):
    match_id, tokens, _ = _start_world_match(client)
    _found_capital(client, match_id, tokens[0])
    return match_id, tokens


@pytest.mark.parametrize("project", [POTTERY, STORAGE])
def test_tech_opens_it_and_the_bonus_counts_from_the_next_own_turn(
    client: TestClient, project: str
) -> None:
    building = project.split(":")[1]
    other = STORAGE if project == POTTERY else POTTERY
    match_id, tokens = _start(client)
    _assert_reject(
        _post(client, match_id, _set_prod(0, 1, project), tokens[0]), "city_project_not_unlocked"
    )
    snap = _learn(client, match_id, tokens, project)
    assert _city(snap)["building_ids"] == ["palace"]  # the tech gives no building
    assert other not in _projects(client, match_id, tokens)
    _assert_reject(
        _post(client, match_id, _set_prod(1, 1, project), tokens[1]), "not_current_player"
    )

    snap = _ok(client, match_id, _set_prod(0, 1, project), tokens)
    assert _city(snap)["current_project"]["cost"] == 6
    before = _served(client, match_id, tokens)
    while building not in _city(snap)["building_ids"]:
        e = _served(client, match_id, tokens)
        stored = _city(snap)["food_stored"]
        snap = _ok(client, match_id, _end_turn(0), tokens)
        # No bonus on any building turn, the finishing one included.
        gained = _city(snap)["food_stored"] - stored
        assert gained in (e["food_net"], e["food_net"] - e["growth_threshold"])
        assert e["food_income"] == 1 + sum(t["food"] for t in e["tiles"] if t["worked"])
        assert building not in _city(snap)["building_ids"]
        snap = _ok(client, match_id, _end_turn(1), tokens)
    assert _city(snap)["building_ids"] == sorted(["palace", building])
    events = [e for e in file_store.read_events(match_id) if e["action_type"] == "production_progress"]
    assert events[-1]["progress_after"] == 6

    now = _served(client, match_id, tokens)
    worked = [t for t in now["tiles"] if t["worked"]]
    assert now["food_income"] == 1 + sum(t["food"] for t in worked) + 1
    assert now["production"] == 1 + sum(t["production"] for t in worked)
    assert now["food_consumption"] == now["population"]
    assert before["production"] == 1
    stored = _city(snap)["food_stored"]
    assert stored + now["food_net"] < now["growth_threshold"]
    after = _ok(client, match_id, _end_turn(0), tokens)
    assert _city(after)["food_stored"] == stored + now["food_net"]
    after = _ok(client, match_id, _end_turn(1), tokens)  # not again on the opponent's turn
    assert _city(after)["food_stored"] == stored + now["food_net"]

    assert project not in _projects(client, match_id, tokens)
    _assert_reject(
        _post(client, match_id, _set_prod(0, 1, project), tokens[0]), "building_already_present"
    )
    assert _event_types(match_id).count("building_completed") == 1


def test_both_and_hearth_in_one_city_survive_a_reconnect(client: TestClient) -> None:
    match_id, tokens = _start(client)
    _ok(client, match_id, _end_turn(0), tokens)
    settler = next(
        u for u in file_store.read_snapshot(match_id)["units"]
        if u["owner_id"] == 1 and u["type_id"] == "settler"
    )
    _ok(client, match_id, {
        "schema_version": 1, "action_type": "found_city", "actor_id": 1,
        "unit_id": settler["id"], "position": settler["position"],
    }, tokens)
    _ok(client, match_id, _end_turn(1), tokens)
    _learn(client, match_id, tokens, POTTERY)
    snap = _learn(client, match_id, tokens, STORAGE)
    base = _served(client, match_id, tokens)
    for project in (STORAGE, POTTERY, "build:hearth"):
        _ok(client, match_id, _set_prod(0, 1, project), tokens)
        while project.split(":")[1] not in _city(snap)["building_ids"]:
            snap = _round(client, match_id, tokens)
    assert _city(snap)["building_ids"] == ["hearth", "palace", "pottery_workshop", "storage_hall"]

    e = _served(client, match_id, tokens)
    worked = [t for t in e["tiles"] if t["worked"]]
    assert e["population"] >= base["population"]
    assert e["food_income"] == 1 + sum(t["food"] for t in worked) + 2
    assert e["production"] == 1 + sum(t["production"] for t in worked) + 1  # Hearth only

    # A reconnecting client reads the same techs, buildings and yields from disk.
    assert read(client, match_id).json()["snapshot"] == snap
    assert file_store.read_snapshot(match_id) == snap
    assert _served(client, match_id, tokens) == e
    done = _progress(snap, 0)["completed_progress_ids"]
    assert {"pottery_craft", "seasonal_calendars"} <= set(done)

    assert _city(snap, 2)["building_ids"] == ["palace"]
    _ok(client, match_id, _end_turn(0), tokens)
    theirs = _get_legal(client, match_id, 1, token=tokens[1], selected_city_id=2)
    their_economy = theirs.json()["city_economy"]
    assert their_economy["food_income"] == 1 + sum(
        t["food"] for t in their_economy["tiles"] if t["worked"]
    )
    assert not {POTTERY, STORAGE} & set(_projects(client, match_id, tokens, 2, 1))
    _assert_reject(
        _post(client, match_id, _set_prod(1, 2, POTTERY), tokens[1]), "city_project_not_unlocked"
    )
    _assert_reject(
        _post(client, match_id, _set_prod(1, 1, POTTERY), tokens[1]), "city_not_owned_by_player"
    )
    opponent = _progress(snap, 1)
    assert opponent["completed_progress_ids"] == []
    assert not {"pottery_workshop", "storage_hall", "kiln"} & {
        t["target_id"] for t in opponent["unlocked_targets"]
    }


def test_client_and_server_definitions_agree() -> None:
    content = Path(__file__).resolve().parents[2] / "game/domain/content"
    projects = (content / "city_project_definitions.gd").read_text(encoding="utf-8")
    progress = (content / "progress_definitions.gd").read_text(encoding="utf-8")
    for project, chain in CHAINS.items():
        role = cpd.get_definition(project)["role"]
        cost = re.search(r'"cost": (\d+),\s*"role": "%s"' % role, projects)
        assert int(cost.group(1)) == cpd.cost(project) == 6
        building = cpd.produces_building_id(project)
        row = progress.split(f'"id": "{chain[-1][0]}"')[1].split('"systemic_effects"')[0]
        assert f'"target_id": "{building}"' in row
        assert building_definitions.yield_effects(building) == {
            "food": 1, "production": 0, "science": 0, "coin": 0,
        }
