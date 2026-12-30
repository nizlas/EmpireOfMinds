"""Controlled Fire -> Hearth on the world path, over HTTP with two seat tokens."""

from __future__ import annotations

from fastapi.testclient import TestClient

from app.storage import file_store
from test_world_found_city_v3 import _get_legal, _seed_city
from test_world_map_actions_v3 import _assert_reject, _post, _start_world_match
from test_world_production_v3 import _end_turn
from test_world_set_city_production_v3 import _found_capital, _set_prod


def _research(actor_id: int, science_id: str = "controlled_fire", schema: int = 1) -> dict:
    return {
        "schema_version": schema,
        "action_type": "set_current_research",
        "actor_id": actor_id,
        "science_id": science_id,
    }


def _ok(client, match_id, action, tokens) -> dict:
    r = _post(client, match_id, action, tokens[action["actor_id"]])
    assert r.status_code == 200 and r.json()["accepted"] is True, r.text
    return r.json()["snapshot"]


def _round(client, match_id, tokens, actor_id: int = 0) -> dict:
    """End actor_id's turn and the opponent's; actor_id is current again."""
    _ok(client, match_id, _end_turn(actor_id), tokens)
    return _ok(client, match_id, _end_turn(1 - actor_id), tokens)


def _progress(snap: dict, owner_id: int) -> dict:
    return next(r for r in snap["progress_state"]["by_owner"] if r["owner_id"] == owner_id)


def _projects(client, match_id, tokens, city_id: int = 1, actor_id: int = 0) -> list[str]:
    body = _get_legal(
        client, match_id, actor_id, token=tokens[actor_id], selected_city_id=city_id
    ).json()
    return [a["project_id"] for a in body["actions"]]


def _city(snap: dict, city_id: int = 1) -> dict:
    return next(c for c in snap["cities"] if c["id"] == city_id)


def _discover(client, match_id, tokens) -> dict:
    _ok(client, match_id, _research(0), tokens)
    for _ in range(6):
        snap = _round(client, match_id, tokens)
    return snap


def _event_types(match_id: str) -> list[str]:
    return [e["action_type"] for e in file_store.read_events(match_id)]


def test_no_capital_or_no_choice_gives_nothing(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _ok(client, match_id, _research(0), tokens)
    snap = _round(client, match_id, tokens)  # chosen, but no capital yet
    assert _progress(snap, 0)["science_progress"] == {}

    match_id, tokens, _ = _start_world_match(client)
    _found_capital(client, match_id, tokens[0])
    for _ in range(3):
        snap = _round(client, match_id, tokens)  # capital, but no choice
    assert _progress(snap, 0)["science_progress"] == {}
    _ok(client, match_id, _research(0), tokens)
    snap = _round(client, match_id, tokens)
    assert _progress(snap, 0)["science_progress"] == {"controlled_fire": 1}  # nothing was saved up


def test_full_chain_and_opponent_is_untouched(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _found_capital(client, match_id, tokens[0])
    assert _projects(client, match_id, tokens) == ["produce_unit:settler", "produce_unit:warrior"]
    _assert_reject(
        _post(client, match_id, _set_prod(0, 1, "build:hearth"), tokens[0]),
        "city_project_not_unlocked",
    )

    _ok(client, match_id, _research(0), tokens)
    for n in range(1, 6):
        snap = _round(client, match_id, tokens)
        assert _progress(snap, 0)["science_progress"] == {"controlled_fire": n}
        assert "build:hearth" not in _projects(client, match_id, tokens)
    after_own = _ok(client, match_id, _end_turn(0), tokens)  # the sixth contribution
    assert _progress(after_own, 0)["completed_progress_ids"] == ["controlled_fire"]
    assert _progress(after_own, 0)["current_research_id"] == ""
    snap = _ok(client, match_id, _end_turn(1), tokens)
    assert _event_types(match_id).count("science_progress") == 6
    assert _event_types(match_id).count("science_completed") == 1
    assert "build:hearth" in _projects(client, match_id, tokens)

    _ok(client, match_id, _set_prod(0, 1, "build:hearth"), tokens)
    for n in range(1, 6):
        snap = _round(client, match_id, tokens)
        assert _city(snap)["current_project"]["progress"] == n
    assert _city(snap)["building_ids"] == ["palace"]
    snap = _round(client, match_id, tokens)
    assert _city(snap)["building_ids"] == ["hearth", "palace"]
    assert _city(snap)["current_project"] is None
    assert _event_types(match_id).count("building_completed") == 1

    # Three contributions of 2 now complete a Warrior; it stands next own turn.
    units_before = len(snap["units"])
    _ok(client, match_id, _set_prod(0, 1, "produce_unit:warrior"), tokens)
    for _ in range(3):
        snap = _round(client, match_id, tokens)
    assert len(snap["units"]) == units_before + 1
    last = [e for e in file_store.read_events(match_id) if e["action_type"] == "production_progress"][-1]
    assert (last["progress_before"], last["progress_after"]) == (4, 6)

    assert "build:hearth" not in _projects(client, match_id, tokens)
    _assert_reject(
        _post(client, match_id, _set_prod(0, 1, "build:hearth"), tokens[0]),
        "building_already_present",
    )
    other = _progress(snap, 1)
    assert (other["completed_progress_ids"], other["science_progress"]) == ([], {})
    assert ("building", "hearth") not in {
        (t["target_type"], t["target_id"]) for t in other["unlocked_targets"]
    }


def test_second_city_gets_the_tech_but_not_the_bonus_or_income(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _found_capital(client, match_id, tokens[0])
    _seed_city(
        match_id,
        {"id": 2, "owner_id": 0, "position": [3, 3], "name": "Settlement 2",
         "current_project": None, "building_ids": []},
        next_city_id=3,
    )
    snap = _discover(client, match_id, tokens)  # six rounds: two cities give no extra income
    assert _event_types(match_id).count("science_progress") == 6
    _ok(client, match_id, _set_prod(0, 1, "build:hearth"), tokens)
    for _ in range(6):
        snap = _round(client, match_id, tokens)
    _ok(client, match_id, _set_prod(0, 2, "produce_unit:warrior"), tokens)
    snap = _round(client, match_id, tokens)
    assert _city(snap, 2)["current_project"]["progress"] == 1  # no Hearth here
    _ok(client, match_id, _set_prod(0, 2, "build:hearth"), tokens)
    for _ in range(6):
        snap = _round(client, match_id, tokens)
    assert _city(snap, 2)["building_ids"] == ["hearth"]


def test_rejections_write_nothing(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _found_capital(client, match_id, tokens[0])
    before, events = file_store.read_snapshot(match_id), file_store.read_events(match_id)
    for action, token, reason in [
        (_research(0, schema=2), tokens[0], "unsupported_schema_version"),
        ({**_research(0), "science_id": None}, tokens[0], "malformed_action"),
        (_research(1), tokens[1], "not_current_player"),
        (_research(0), tokens[1], "seat_not_allowed"),
        (_research(0, "dragon_lore"), tokens[0], "unknown_science"),
        (_research(0, "pottery_craft"), tokens[0], "prerequisites_not_met"),
    ]:
        _assert_reject(_post(client, match_id, action, token), reason)
        assert file_store.read_snapshot(match_id) == before
        assert file_store.read_events(match_id) == events
    _ok(client, match_id, _research(0), tokens)
    _assert_reject(_post(client, match_id, _research(0), tokens[0]), "research_already_set")


def test_reads_never_advance_and_both_seats_see_the_same(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _found_capital(client, match_id, tokens[0])
    summary = _get_legal(client, match_id, 0, token=tokens[0]).json()
    starts = ["foraging_systems", "stone_tools", "controlled_fire", "oral_surveying"]
    assert summary["research_actions"] == [_research(0, s) for s in starts]
    _ok(client, match_id, _research(0), tokens)
    snap = _round(client, match_id, tokens)
    for _ in range(3):  # polling / reconnect
        assert client.get(f"/v1/matches/{match_id}").json()["snapshot"] == snap
        for actor in (0, 1):
            _get_legal(client, match_id, actor, token=tokens[actor])
    assert file_store.read_snapshot(match_id) == snap
    assert _get_legal(client, match_id, 0, token=tokens[0]).json()["research_actions"] == [
        _research(0, s) for s in starts if s != "controlled_fire"
    ]


def test_match_saved_before_research_keeps_working(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _found_capital(client, match_id, tokens[0])
    old = file_store.read_snapshot(match_id)
    del old["progress_state"]
    for c in old["cities"]:
        del c["building_ids"]
    file_store.write_snapshot(match_id, old)

    assert client.get(f"/v1/matches/{match_id}").json()["snapshot"] == old  # reading rewrites nothing
    assert _projects(client, match_id, tokens) == ["produce_unit:settler", "produce_unit:warrior"]
    snap = _discover(client, match_id, tokens)
    assert _progress(snap, 0)["completed_progress_ids"] == ["controlled_fire"]
    assert _city(snap)["building_ids"] == ["palace"]
    assert [u["id"] for u in snap["units"]] == [u["id"] for u in old["units"]]
