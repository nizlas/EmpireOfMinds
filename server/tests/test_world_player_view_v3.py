"""What each player is really sent about a running world match.

The main check is that hidden things leave no trace: two matches that differ only in
what a player cannot know give that player the same answers, byte for byte.
"""

from __future__ import annotations

import copy
import json

import pytest
from fastapi.testclient import TestClient

from app.domain import player_knowledge, player_view, world_legal_actions, world_sight
from app.domain.map_content_loader import load_world_map
from app.domain.world_match import DEFAULT_WORLD_MAP_ID
from app.storage import file_store
from test_world_combat_v3 import _attack
from test_world_found_city_v3 import _seed_city
from test_world_map_actions_v3 import _assert_reject, _end_turn, _move, _post, _start_world_match
from test_world_movement_points_v3 import _edit_unit
from test_world_sight_v3 import _city
from world_read import read

AS_PLAYERS_SEE = True
MAP = load_world_map(DEFAULT_WORLD_MAP_ID)


def _get(client: TestClient, match_id: str, token: str | None, what: str = "", **params):
    headers = {"X-Empire-Seat-Token": token} if token else {}
    return client.get(f"/v1/matches/{match_id}{what}", params=params, headers=headers)


def _view(client: TestClient, match_id: str, tokens: dict, player: int) -> dict:
    r = _get(client, match_id, tokens[player])
    assert r.status_code == 200, r.text
    return r.json()["snapshot"]


def _ids(view: dict, kind: str = "units") -> list[int]:
    return [row["id"] for row in view[kind]]


def _answers(client: TestClient, match_id: str, token: str, player: int) -> str:
    """Everything the player can read, as sent."""
    out = [_get(client, match_id, token).text, _get(client, match_id, token, "/events").text]
    own = [u["id"] for u in json.loads(out[0])["snapshot"]["units"] if u["owner_id"] == player]
    for unit_id in [None, *own, 99]:
        params = {} if unit_id is None else {"selected_unit_id": unit_id}
        out.append(_get(client, match_id, token, "/legal-actions", actor_id=player, **params).text)
    for city_id in (5, 6):
        out.append(
            _get(client, match_id, token, "/legal-actions", actor_id=player, selected_city_id=city_id).text
        )
    return "\n".join(out)


def _with_enemy_city(match_id: str) -> None:
    """Player 1's city 5 by (2, 12), out of player 0's sight, and player 0's city 6."""
    _seed_city(match_id, _city(5, 1, (2, 12)))
    snap = file_store.read_snapshot(match_id)
    snap["cities"].append(_city(6, 0, (1, 1)))
    file_store.write_snapshot(match_id, snap)


def test_a_player_gets_only_what_it_knows(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _with_enemy_city(match_id)
    whole = file_store.read_snapshot(match_id)
    for player, units, city in ((0, [1, 2], 6), (1, [3, 4], 5)):
        view = _view(client, match_id, tokens, player)
        assert _ids(view) == units and _ids(view, "cities") == [city]
        assert view["cities"][0] == next(c for c in whole["cities"] if c["id"] == city)  # own: all
        assert [r["player_id"] for r in view["knowledge"]] == [player]
        assert [r["owner_id"] for r in view["progress_state"]["by_owner"]] == [player]
        assert not {"next_unit_id", "next_city_id"} & set(view)
        assert view["revision"] == whole["revision"] and view["turn_state"] == whole["turn_state"]


def test_hidden_differences_leave_no_trace(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _with_enemy_city(match_id)
    before = _answers(client, match_id, tokens[0], 0)
    snap = file_store.read_snapshot(match_id)
    enemy = snap["cities"][0]
    enemy.update(
        name="Elsewhere", current_hp=3, building_ids=["hearth"], food_stored=7, population=4,
        current_project={"project_id": "produce_unit:warrior", "progress": 1, "cost": 6},
    )
    enemy["owned_tiles"] = enemy["owned_tiles"][:3]
    for unit in snap["units"]:
        if unit["owner_id"] == 1:
            unit.update(position=[1, 12], current_hp=5, remaining_movement=0, has_attacked=True)
    snap["units"].append({**snap["units"][-1], "id": 77, "position": [0, 13]})
    snap.update(next_unit_id=78, next_city_id=40)
    snap["progress_state"]["by_owner"][1]["completed_progress_ids"] = ["controlled_fire"]
    snap["knowledge"][1] = {"player_id": 1, "seen": [[1, 1]], "last_seen": []}
    file_store.write_snapshot(match_id, snap)
    assert _answers(client, match_id, tokens[0], 0) == before
    # The other player does see the difference.
    assert 77 in _ids(_view(client, match_id, tokens, 1))


def test_a_glimpsed_city_tells_only_how_it_looks(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _seed_city(match_id, _city(5, 1, (2, 14)))
    _edit_unit(match_id, 2, position=[2, 11])
    _edit_unit(match_id, 4, position=[2, 15])
    _edit_unit(match_id, 3, position=[1, 15])
    before = _answers(client, match_id, tokens[0], 0)
    view = json.loads(before.splitlines()[0])["snapshot"]
    assert [set(c) for c in view["cities"]] == [
        {"id", "owner_id", "position", "building_ids", "glimpsed", "owned_tiles"}]
    assert view["knowledge"][0]["border_beyond"]
    snap = file_store.read_snapshot(match_id)
    snap["cities"][0].update(name="Elsewhere", current_hp=3, food_stored=9, population=4)
    snap["units"].append({**snap["units"][-1], "id": 77, "position": [2, 15]})  # further in
    file_store.write_snapshot(match_id, snap)
    assert _answers(client, match_id, tokens[0], 0) == before


def test_the_edge_of_the_mist_without_anyone_near(client: TestClient) -> None:
    """Troops there are seen only while someone stands by; the tile stays as it was."""
    match_id, tokens, _ = _start_world_match(client)
    _seed_city(match_id, _city(5, 1, (2, 14)))
    _edit_unit(match_id, 2, position=[2, 10])
    _edit_unit(match_id, 4, position=[2, 14])
    _post(client, match_id, _move(0, 2, (2, 10), (2, 11)), tokens[0])
    near = _view(client, match_id, tokens, 0)
    assert _ids(near) == [1, 2, 3, 4] and near["cities"][0]["building_ids"] == []
    _assert_reject(_post(client, match_id, _attack(0, 2, 4), tokens[0]), "unknown_defender")
    hit = {"schema_version": 1, "action_type": "attack_city", "actor_id": 0, "attacker_id": 2, "city_id": 5}
    _assert_reject(_post(client, match_id, hit, tokens[0]), "unknown_city")

    _edit_unit(match_id, 2, position=[1, 8], remaining_movement=2)
    _post(client, match_id, _move(0, 2, (1, 8), (1, 7)), tokens[0])
    snap = file_store.read_snapshot(match_id)
    snap["cities"][0]["building_ids"] = ["hearth"]
    file_store.write_snapshot(match_id, snap)
    away = _view(client, match_id, tokens, 0)
    assert _ids(away) == [1, 2] and away["cities"] == near["cities"]

    _edit_unit(match_id, 2, position=[2, 11])
    assert _view(client, match_id, tokens, 0)["cities"][0]["building_ids"] == ["hearth"]


def test_land_explored_before_gives_no_glimpse_of_troops(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _edit_unit(match_id, 2, position=[2, 3])
    _post(client, match_id, _move(0, 2, (2, 3), (2, 4)), tokens[0])  # sees (2, 5)
    _edit_unit(match_id, 2, position=[2, 2])
    _edit_unit(match_id, 4, position=[2, 5])  # three steps away, on land seen earlier
    assert _ids(_view(client, match_id, tokens, 0)) == [1, 2]


@pytest.mark.parametrize("action", ["attack_unit", "capture_unit", "attack_city"])
def test_a_hidden_target_is_refused_like_none(client: TestClient, action: str) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _with_enemy_city(match_id)
    what = "city_id" if action == "attack_city" else "defender_id"
    answers = []
    for target in (3 if action == "capture_unit" else 4 if what == "defender_id" else 5, 99):
        r = _post(client, match_id, {
            "schema_version": 1, "action_type": action, "actor_id": 0, "attacker_id": 2, what: target,
        }, tokens[0])
        answers.append(r.json())
    assert answers[0] == answers[1] and answers[0]["reason"].startswith("unknown_")


def test_reach_does_not_tell_of_a_unit_behind_a_hill() -> None:
    """Every place on the map from which a unit can walk to land it does not see."""
    base = {
        "match_id": "m", "revision": 0, "cities": [], "knowledge": None,
        "turn_state": {"players": [0, 1], "current_index": 0, "turn_number": 1},
    }
    unit = {"id": 1, "owner_id": 0, "type_id": "warrior", "current_hp": 100, "has_attacked": False, "remaining_movement": 2}
    tried = 0
    for start in MAP.tile_coords():
        snap = {**base, "units": [{**unit, "position": list(start)}]}
        del snap["knowledge"]
        snap = player_knowledge.with_knowledge(snap, MAP)

        def payload(s: dict) -> dict:
            return world_legal_actions.compute_world_legal_actions_payload(
                s, player_view.known_match(s, MAP, 0), MAP, 0, 1, None
            )

        free = payload(snap)
        for tile in free["reachable_tiles"]:
            if not world_sight.sees(MAP, start, tuple(tile)):
                enemy = {**unit, "id": 2, "owner_id": 1, "position": tile}
                assert payload({**snap, "units": [*snap["units"], enemy]}) == free
                tried += 1
    assert tried > 0


def test_steps_never_meet_a_hidden_unit() -> None:
    """A step goes only to a neighbour without a cliff between, and that is always seen."""
    for edge in MAP.all_edges():
        if edge.transition == "smooth":
            assert world_sight.sees(MAP, edge.tile_a, edge.tile_b)
            assert world_sight.sees(MAP, edge.tile_b, edge.tile_a)


def test_what_is_in_sight_now_is_told_apart_from_what_is_remembered(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    first = _view(client, match_id, tokens, 0)["knowledge"][0]
    assert first["in_sight"] == first["seen"]
    _edit_unit(match_id, 1, position=[2, 6])
    _edit_unit(match_id, 2, position=[2, 6])
    row = _view(client, match_id, tokens, 0)["knowledge"][0]
    assert {tuple(t) for t in row["in_sight"]} == world_sight.tiles_in_sight(MAP, (2, 6), 2)
    assert [1, 1] in row["seen"] and [1, 1] not in row["in_sight"]
    # Worked out for each answer, never stored.
    assert all("in_sight" not in r for r in file_store.read_snapshot(match_id)["knowledge"])


def test_units_come_and_go_with_sight_and_answers_are_views(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _edit_unit(match_id, 4, position=[2, 5])
    assert _ids(_view(client, match_id, tokens, 0)) == [1, 2]
    r = _post(client, match_id, _move(0, 2, (2, 1), (2, 2)), tokens[0]).json()
    assert r["snapshot"]["units"][-1] == {"id": 4, "owner_id": 1, "type_id": "warrior", "position": [2, 5], "glimpsed": True}
    assert [k["player_id"] for k in r["snapshot"]["knowledge"]] == [0]
    r = _post(client, match_id, _move(0, 2, (2, 2), (2, 3)), tokens[0]).json()
    assert _ids(r["snapshot"]) == [1, 2, 4] and "current_hp" in r["snapshot"]["units"][-1]
    assert r["snapshot"] == _view(client, match_id, tokens, 0)
    assert r["state_hash"] == _get(client, match_id, tokens[0]).json()["state_hash"]
    assert _ids(_view(client, match_id, tokens, 1)) == [2, 3, 4]  # level ground: seen back
    _edit_unit(match_id, 2, position=[2, 1])
    assert _ids(_view(client, match_id, tokens, 0)) == [1, 2]  # never remembered


def test_a_foreign_city_seen_and_remembered(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _seed_city(match_id, _city(5, 1, (4, 2), food_stored=3, current_hp=90))
    _edit_unit(match_id, 2, position=[2, 4])
    r = _post(client, match_id, _move(0, 2, (2, 4), (3, 3)), tokens[0]).json()
    seen = r["snapshot"]["cities"][0]
    assert set(seen) == {*player_view.PUBLIC_CITY_FIELDS, "owned_tiles"} and seen["current_hp"] == 90
    assert [3, 3] in seen["owned_tiles"]
    summary = lambda: _get(client, match_id, tokens[0], "/legal-actions", actor_id=0).json()
    assert [c["city_id"] for c in summary()["city_combat"]] == [5]

    _edit_unit(match_id, 2, position=[1, 8], remaining_movement=2)
    _post(client, match_id, _move(0, 2, (1, 8), (1, 7)), tokens[0])
    snap = file_store.read_snapshot(match_id)
    snap["cities"][0].update(current_hp=10, name="Renamed")
    file_store.write_snapshot(match_id, snap)
    left = _view(client, match_id, tokens, 0)["cities"][0]
    assert left == {**seen, "remembered": True}
    assert summary()["city_combat"] == []  # nothing about its defence now


def test_who_may_read(client: TestClient) -> None:
    match_id, tokens, data = _start_world_match(client)
    for what in ("", "/events"):
        assert _get(client, match_id, None, what).status_code == 403
        assert _get(client, match_id, "st_wrong", what).status_code == 403
        assert _get(client, match_id, tokens[0], what, actor_id=1).status_code == 403
        assert _get(client, match_id, tokens[1], what, actor_id=1).status_code == 200
    host = data["host_token"]
    assert _ids(_get(client, match_id, host).json()["snapshot"]) == [1, 2]  # whose turn it is
    assert _ids(_get(client, match_id, host, actor_id=1).json()["snapshot"]) == [3, 4]
    _post(client, match_id, _end_turn(0), tokens[0])
    assert _ids(read(client, match_id).json()["snapshot"]) == [3, 4]


def test_events_are_the_players_own_and_the_shared(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _post(client, match_id, _move(0, 2, (2, 1), (2, 2)), tokens[0])
    _post(client, match_id, _end_turn(0), tokens[0])
    kinds = lambda p: [e["action_type"] for e in _get(client, match_id, tokens[p], "/events").json()["events"]]
    assert "move_unit" in kinds(0) and "move_unit" not in kinds(1) and "end_turn" in kinds(1)


def test_a_finished_match_is_open_to_both(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _post(client, match_id, _move(0, 2, (2, 1), (2, 2)), tokens[0])
    r = _post(client, match_id, {"schema_version": 1, "action_type": "give_up", "actor_id": 1}, tokens[1]).json()
    whole = file_store.read_snapshot(match_id)
    assert r["accepted"] and _ids(r["snapshot"]) == [1, 2, 3, 4]
    for token in (None, tokens[0], tokens[1]):
        assert _get(client, match_id, token).json()["snapshot"] == whole
        assert len(_get(client, match_id, token, "/events").json()["events"]) == len(file_store.read_events(match_id))


def test_serving_changes_nothing(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _with_enemy_city(match_id)
    snap = player_knowledge.after_action(*[file_store.read_snapshot(match_id)] * 2, MAP)
    kept = copy.deepcopy(snap)
    player_view.served(snap, MAP, 0)
    assert snap == kept
    _assert_reject(_post(client, match_id, _attack(0, 2, 4), tokens[0]), "unknown_defender")
