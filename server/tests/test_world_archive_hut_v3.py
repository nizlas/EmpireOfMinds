"""Archive Hut on the world path: unlock, cost, one per city, +2 research each, and
that overflow, switching research and the victory work as before."""

from __future__ import annotations

import re
from pathlib import Path

from fastapi.testclient import TestClient

from app.domain.content import building_definitions
from app.domain.content import city_project_definitions as cpd
from app.domain.content import progress_definitions as pd
from app.domain.progress_state import ProgressState
from app.domain.progress_unlock_resolver import complete_progress
from app.main import app
from app.storage import file_store
from test_world_found_city_v3 import _get_legal
from test_world_map_actions_v3 import _assert_reject, _post, _start_world_match
from test_world_production_v3 import _end_turn
from test_world_research_hearth_v3 import (
    _city, _event_types, _ok, _progress, _projects, _research, _round,
)
from test_world_set_city_production_v3 import _found_capital, _set_prod
from world_read import read

ARCHIVE = "build:archive_hut"
CHAIN = [
    "controlled_fire", "pottery_craft", "mudbrick_construction", "counting_marks",
    "glyphic_records",
]


def _start(client: TestClient):
    match_id, tokens, _ = _start_world_match(client)
    _found_capital(client, match_id, tokens[0])
    return match_id, tokens


def _seed_techs(match_id: str, techs: list[str]) -> None:
    """Test fixture only: player 0 has completed `techs`, through the real unlock rule."""
    snap = file_store.read_snapshot(match_id)
    ps = ProgressState.from_snapshot_dict(snap["progress_state"])
    for tech in techs:
        ps = complete_progress(ps, 0, tech)["progress_state"]
    snap["progress_state"] = ps.to_snapshot_dict()
    file_store.write_snapshot(match_id, snap)


def _seed_archive(match_id: str, city_id: int = 1) -> None:
    snap = file_store.read_snapshot(match_id)
    city = _city(snap, city_id)
    city["building_ids"] = sorted([*city["building_ids"], "archive_hut"])
    file_store.write_snapshot(match_id, snap)


def _rate(client, match_id, tokens, actor: int = 0) -> int:
    return _get_legal(client, match_id, actor, token=tokens[actor]).json()["research_per_turn"]


def _done(snap: dict, tech: str, owner: int = 0) -> int:
    return _progress(snap, owner)["science_progress"].get(tech, 0)


def test_unlock_build_and_first_turn_with_the_bonus(client: TestClient) -> None:
    match_id, tokens = _start(client)
    _assert_reject(
        _post(client, match_id, _set_prod(0, 1, ARCHIVE), tokens[0]), "city_project_not_unlocked"
    )
    for tech in CHAIN:  # ordinary turns at ordinary costs
        snap = _ok(client, match_id, _research(0, tech), tokens)
        for _ in range(pd.cost(tech)):
            assert ARCHIVE not in _projects(client, match_id, tokens)
            snap = _round(client, match_id, tokens)
    assert snap["turn_state"]["turn_number"] == 1 + 62
    assert ARCHIVE in _projects(client, match_id, tokens)
    assert _city(snap)["building_ids"] == ["palace"]  # the tech gives no building
    assert _rate(client, match_id, tokens) == 1

    snap = _ok(client, match_id, _set_prod(0, 1, ARCHIVE), tokens)
    assert _city(snap)["current_project"]["cost"] == 12
    _ok(client, match_id, _research(0, "stone_tools"), tokens)
    while "archive_hut" not in _city(snap)["building_ids"]:
        assert _rate(client, match_id, tokens) == 1
        if _progress(snap, 0)["current_research_id"] == "":
            _ok(client, match_id, _get_legal(
                client, match_id, 0, token=tokens[0]).json()["research_actions"][0], tokens)
        snap = _round(client, match_id, tokens)
        # No bonus on any building turn, the finishing one included.
        deltas = [e["delta"] for e in file_store.read_events(match_id) if e["action_type"] == "science_progress"]
        assert set(deltas) == {1}
    assert _event_types(match_id).count("building_completed") == 1

    assert _rate(client, match_id, tokens) == 3
    if _progress(snap, 0)["current_research_id"] == "":
        snap = _ok(client, match_id, _get_legal(
            client, match_id, 0, token=tokens[0]).json()["research_actions"][0], tokens)
    tech = _progress(snap, 0)["current_research_id"]
    before = _done(snap, tech)
    snap = _ok(client, match_id, _end_turn(0), tokens)
    assert _done(snap, tech) == before + 3
    snap = _ok(client, match_id, _end_turn(1), tokens)
    assert _done(snap, tech) == before + 3  # nothing on the opponent's turn

    assert ARCHIVE not in _projects(client, match_id, tokens)
    _assert_reject(
        _post(client, match_id, _set_prod(0, 1, ARCHIVE), tokens[0]), "building_already_present"
    )


def test_a_later_city_can_build_its_own_and_only_the_owner_gains(client: TestClient) -> None:
    match_id, tokens = _start(client)
    _seed_techs(match_id, CHAIN)
    _seed_archive(match_id)
    # A settler of player 0 founds a second city after the discovery.
    snap = file_store.read_snapshot(match_id)
    snap["units"].append({"id": snap["next_unit_id"], "owner_id": 0, "position": [4, 7],
                          "type_id": "settler", "current_hp": 100, "has_attacked": False})
    settler = snap["next_unit_id"]
    snap["next_unit_id"] += 1
    file_store.write_snapshot(match_id, snap)
    snap = _ok(client, match_id, {
        "schema_version": 1, "action_type": "found_city", "actor_id": 0,
        "unit_id": settler, "position": [4, 7],
    }, tokens)
    new_id = max(c["id"] for c in snap["cities"])
    assert _city(snap, new_id)["building_ids"] == []
    assert ARCHIVE in _projects(client, match_id, tokens, new_id)
    assert _rate(client, match_id, tokens) == 3  # a city without an archive adds nothing

    snap = _ok(client, match_id, _set_prod(0, new_id, ARCHIVE), tokens)
    while "archive_hut" not in _city(snap, new_id)["building_ids"]:
        assert _rate(client, match_id, tokens) == 3
        snap = _round(client, match_id, tokens)
    assert _rate(client, match_id, tokens) == 5
    _ok(client, match_id, _research(0, "stone_tools"), tokens)
    snap = _ok(client, match_id, _end_turn(0), tokens)
    assert _done(snap, "stone_tools") == 5

    # The opponent founds a capital: their own palace only, nothing unlocked.
    settler = next(u for u in snap["units"] if u["owner_id"] == 1 and u["type_id"] == "settler")
    snap = _ok(client, match_id, {
        "schema_version": 1, "action_type": "found_city", "actor_id": 1,
        "unit_id": settler["id"], "position": settler["position"],
    }, tokens)
    theirs = next(c["id"] for c in snap["cities"] if c["owner_id"] == 1)
    assert _rate(client, match_id, tokens, 1) == 1
    _assert_reject(
        _post(client, match_id, _set_prod(1, theirs, ARCHIVE), tokens[1]), "city_project_not_unlocked"
    )
    _assert_reject(
        _post(client, match_id, _set_prod(1, new_id, ARCHIVE), tokens[1]), "city_not_owned_by_player"
    )
    snap = _ok(client, match_id, _end_turn(1), tokens)

    with TestClient(app) as again:  # a restarted server and a reconnecting seat
        assert read(again, match_id).json()["snapshot"] == snap
        assert _rate(again, match_id, tokens) == 5
        assert ARCHIVE not in _projects(again, match_id, tokens, new_id)


def test_overflow_switching_and_no_choice_are_unchanged(client: TestClient) -> None:
    match_id, tokens = _start(client)
    _seed_techs(match_id, [*CHAIN, "stone_tools"])
    _seed_archive(match_id)
    snap = _round(client, match_id, tokens)
    assert _progress(snap, 0)["science_progress"] == {}  # no choice, nothing saved

    _ok(client, match_id, _research(0, "basic_mining"), tokens)  # cost 10
    _round(client, match_id, tokens)
    _ok(client, match_id, _research(0, "foraging_systems"), tokens)
    snap = _round(client, match_id, tokens)
    assert (_done(snap, "basic_mining"), _done(snap, "foraging_systems")) == (3, 3)
    _ok(client, match_id, _research(0, "basic_mining"), tokens)
    for _ in range(3):
        snap = _round(client, match_id, tokens)
    assert "basic_mining" in _progress(snap, 0)["completed_progress_ids"]
    done = [e for e in file_store.read_events(match_id) if e["action_type"] == "science_completed"]
    assert (done[-1]["total"], done[-1]["cost"]) == (12, 10)
    _ok(client, match_id, _research(0, "timber_working"), tokens)
    snap = _round(client, match_id, tokens)
    assert _done(snap, "timber_working") == 3  # the 2 left over are lost
    assert _done(snap, "foraging_systems") == 3


def test_victory_with_an_archive(client: TestClient) -> None:
    match_id, tokens = _start(client)
    _seed_techs(match_id, [i for i in pd.ids() if i != pd.VICTORY_SCIENCE_ID])
    _seed_archive(match_id)
    _ok(client, match_id, _research(0, pd.VICTORY_SCIENCE_ID), tokens)
    for _ in range(9):
        snap = _round(client, match_id, tokens)
        assert "match_result" not in snap
    won = _ok(client, match_id, _end_turn(0), tokens)
    assert won["match_result"]["winner_id"] == 0
    assert _event_types(match_id).count("match_finished") == 1
    body = _get_legal(client, match_id, 0, token=tokens[0]).json()
    assert body["actions"] == [] and "research_per_turn" not in body


def test_client_and_server_definitions_agree() -> None:
    content = Path(__file__).resolve().parents[2] / "game/domain/content"
    texts = {
        name: (content / f"{name}_definitions.gd").read_text(encoding="utf-8")
        for name in ("city_project", "progress", "building")
    }
    role = cpd.get_definition(ARCHIVE)["role"]
    cost = re.search(r'"cost": (\d+),\s*"role": "%s"' % role, texts["city_project"])
    assert int(cost.group(1)) == cpd.cost(ARCHIVE) == 12
    row = texts["progress"].split('"id": "glyphic_records"')[1].split('"systemic_effects"')[0]
    assert '"target_id": "archive_hut"' in row
    assert pd.get_definition("glyphic_records")["concrete_unlocks"] == [
        {"target_type": "building", "target_id": "archive_hut"}
    ]
    assert building_definitions.yield_effects("archive_hut") == {
        "food": 0, "production": 0, "science": 2, "coin": 0,
    }
    row = texts["building"].split('"display_name": "Archive Hut"')[1].split("}")[0]
    assert '"food": 0, "production": 0, "science": 2, "coin": 0' in row
