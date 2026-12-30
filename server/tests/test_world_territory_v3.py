"""City territory: the pure rule on small hand-made maps, and founding, storage
and older matches on the real world path."""

from __future__ import annotations

from fastapi.testclient import TestClient

from app.domain import city_territory_rules as rules
from app.domain import world_actions
from app.domain.map_content_loader import load_world_map
from app.domain.world_match import DEFAULT_WORLD_MAP_ID
from app.storage import file_store
from test_world_map_actions_v3 import _assert_reject, _end_turn, _post, _start_world_match

C = (0, 0)
RING = [(1, 0), (1, -1), (0, -1), (-1, 0), (-1, 1), (0, 1)]


def _connected(*cliffs):
    blocked = {frozenset(pair) for pair in cliffs}
    return lambda a, b: frozenset((a, b)) not in blocked


def test_radius_one_and_no_cliff_gives_centre_and_six_neighbours() -> None:
    assert rules.starting_tiles(C, _connected()) == [C, *RING]


def test_blocked_edge_but_connected_detour_inside_the_radius() -> None:
    assert (1, 0) in rules.starting_tiles(C, _connected((C, (1, 0))))


def test_tile_without_a_connection_inside_the_start_radius_is_left_out() -> None:
    # (1, 0) could still be reached around the outside, through radius 2.
    cut = _connected((C, (1, 0)), ((1, -1), (1, 0)), ((0, 1), (1, 0)))
    assert rules.starting_tiles(C, cut) == [C, *RING[1:]]
    assert (1, 0) in rules.reachable_tiles(C, 2, cut)


def test_taken_tiles_are_neither_owned_nor_a_way_through() -> None:
    tiles = rules.starting_tiles(C, _connected((C, (1, 0))), {(1, -1), (0, 1)})
    assert tiles == [C, (0, -1), (-1, 0), (-1, 1)]


def test_max_radius_is_crow_distance_while_the_path_may_be_longer() -> None:
    row = [(0, 0), (1, 0), (2, 0), (3, 0)]
    # (2, 0) lies two steps away behind a cliff; its territory goes round it.
    around = [(0, 0), (0, 1), (0, 2), (1, 2), (2, 1), (2, 0)]
    cliff = _connected(((1, 0), (2, 0)), ((1, 1), (2, 0)))
    assert rules.MAX_RADIUS == 3
    assert rules.hex_distance(C, (2, 0)) == 2
    assert len(around) - 1 > rules.MAX_RADIUS
    assert rules.is_valid_territory(C, around, cliff)
    assert not rules.is_valid_territory(C, [*row[:2], (2, 0)], cliff)  # no way round
    assert rules.is_valid_territory(C, row, _connected())
    assert not rules.is_valid_territory(C, [*row, (4, 0)], _connected())  # too far
    assert not rules.is_valid_territory(C, RING, _connected())  # centre missing


def test_fill_missing_is_deterministic_and_reserves_every_centre() -> None:
    rows = [(2, (1, 0), None), (1, C, None), (3, (0, 2), [(0, 2), (0, 1)])]
    out = rules.fill_missing(rows, _connected())
    assert out == rules.fill_missing(reversed(rows), _connected())
    assert sorted(out) == [1, 2]
    assert out[1][0] == C and out[2][0] == (1, 0)
    owned = [*out[1], *out[2], (0, 2), (0, 1)]
    assert len(owned) == len(set(owned))


def _found(unit_id: int, pos, actor_id: int = 0) -> dict:
    return {
        "schema_version": 1, "action_type": "found_city",
        "actor_id": actor_id, "unit_id": unit_id, "position": list(pos),
    }


def _place_settler(match_id: str, unit_id: int, pos) -> None:
    snap = file_store.read_snapshot(match_id)
    snap["units"].append(
        {"id": unit_id, "owner_id": 0, "position": list(pos), "type_id": "settler",
         "current_hp": 100, "has_attacked": False}
    )
    file_store.write_snapshot(match_id, snap)


def test_real_map_founding_no_double_ownership_and_persistence(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    assert _post(client, match_id, _found(1, (1, 1)), tokens[0]).json()["accepted"]
    for unit_id, pos in ((10, (1, 8)), (11, (3, 1)), (12, (0, 3))):
        _place_settler(match_id, unit_id, pos)
        body = _post(client, match_id, _found(unit_id, pos), tokens[0]).json()
        assert body["accepted"], body
    cities = body["snapshot"]["cities"]
    owned = [tuple(t) for c in cities for t in c["owned_tiles"]]
    assert len(owned) == len(set(owned))
    world_map = load_world_map(DEFAULT_WORLD_MAP_ID)
    smooth = world_actions.smooth_edges(world_map)
    for c in cities:
        centre = tuple(c["position"])
        tiles = [tuple(t) for t in c["owned_tiles"]]
        assert rules.is_valid_territory(centre, tiles, smooth)
        assert all(rules.hex_distance(centre, t) <= rules.START_RADIUS for t in tiles)
    # A cliff on the direct edge, reached through a neighbour of the same city.
    assert not smooth((1, 8), (2, 8)) and [2, 8] in cities[1]["owned_tiles"]

    # Reconnect and a later turn: the same stored territory.
    client.post(f"/v1/matches/{match_id}/actions", json=_end_turn(0),
                headers={"X-Empire-Seat-Token": tokens[0]})
    served = client.get(f"/v1/matches/{match_id}").json()["snapshot"]
    assert [c["owned_tiles"] for c in served["cities"]] == [c["owned_tiles"] for c in cities]
    assert served == file_store.read_snapshot(match_id)


def test_founding_on_owned_land_rejects_and_is_not_offered(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _post(client, match_id, _found(1, (1, 1)), tokens[0])
    _place_settler(match_id, 10, (1, 2))
    _assert_reject(_post(client, match_id, _found(10, (1, 2)), tokens[0]), "tile_already_owned")
    rows = client.get(
        f"/v1/matches/{match_id}/legal-actions",
        params={"actor_id": 0, "selected_unit_id": 10},
        headers={"X-Empire-Seat-Token": tokens[0]},
    ).json()["actions"]
    assert rows and all(a["action_type"] != "found_city" for a in rows)


def test_older_match_is_filled_when_read_and_stored_with_next_action(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    snap = file_store.read_snapshot(match_id)
    # Two adjacent cities, possible before territory existed.
    snap["cities"] = [
        {"id": i, "owner_id": o, "position": p, "name": "X", "current_project": None,
         "population": 1, "food_stored": 0, "locked_tiles": []}
        for i, o, p in ((1, 0, [1, 1]), (2, 1, [2, 1]))
    ]
    snap["next_city_id"] = 3
    file_store.write_snapshot(match_id, snap)

    served = client.get(f"/v1/matches/{match_id}").json()["snapshot"]
    first, second = (c["owned_tiles"] for c in served["cities"])
    assert first[0] == [1, 1] and second[0] == [2, 1]
    assert not {tuple(t) for t in first} & {tuple(t) for t in second}
    assert served["revision"] == snap["revision"]
    assert file_store.read_snapshot(match_id) == snap  # reading writes nothing

    assert _post(client, match_id, _end_turn(0), tokens[0]).json()["accepted"]
    stored = file_store.read_snapshot(match_id)["cities"]
    assert [c["owned_tiles"] for c in stored] == [first, second]


def test_finished_older_match_is_shown_with_territory_but_never_rewritten(
    client: TestClient,
) -> None:
    match_id, tokens, _ = _start_world_match(client)
    snap = file_store.read_snapshot(match_id)
    snap["cities"] = [
        {"id": 1, "owner_id": 0, "position": [1, 1], "name": "Capital", "current_project": None}
    ]
    snap["match_result"] = {"winner_id": 0, "reason": "exoplanet_expedition", "revision": 0}
    file_store.write_snapshot(match_id, snap)
    served = client.get(f"/v1/matches/{match_id}").json()["snapshot"]
    assert served["match_result"] == snap["match_result"]
    assert len(served["cities"][0]["owned_tiles"]) == 7
    _assert_reject(_post(client, match_id, _end_turn(0), tokens[0]), "match_finished")
    assert file_store.read_snapshot(match_id) == snap
