"""The sight rule on a WorldMap, and what each player remembers of the world."""

from __future__ import annotations

import pytest
from fastapi.testclient import TestClient

from app.domain import player_knowledge, world_sight
from app.domain.hex_coord import DIRECTIONS
from app.domain.map_content_loader import load_world_map
from app.domain.world_map import MapIdentity, WorldEdge, WorldMap, WorldTile, normalized_edge_key
from app.domain.world_match import DEFAULT_WORLD_MAP_ID
from app.main import app
from app.storage import file_store
from test_world_found_city_v3 import _seed_city
from test_world_map_actions_v3 import _end_turn, _move, _start_world_match
from test_world_movement_points_v3 import _edit_unit, _ok
from world_read import read

MAP = load_world_map(DEFAULT_WORLD_MAP_ID)


def _land(heights: dict[tuple[int, int], int], cliff: int = 2) -> WorldMap:
    """A small map: a height step of `cliff` or more is a cliff."""
    tiles = {t: WorldTile(t[0], t[1], h) for t, h in heights.items()}
    edges = {}
    for a in tiles:
        for d in DIRECTIONS:
            b = (a[0] + d[0], a[1] + d[1])
            if b in tiles:
                kind = "cliff" if abs(heights[a] - heights[b]) >= cliff else "smooth"
                edges[normalized_edge_key(a, b)] = WorldEdge(min(a, b), max(a, b), kind)
    return WorldMap(MapIdentity("t", 1, "h"), 0.4, 1, cliff, tiles, edges)


def _row(*heights: int) -> WorldMap:
    return _land({(q, 0): h for q, h in enumerate(heights)})


@pytest.mark.parametrize(
    "heights, there, back",
    [
        ((1, 1, 1), True, True),
        ((1, 2, 1), True, True),  # touching the line is free
        ((1, 3, 1), False, False),  # a hill between
        ((3, 2, 1), True, True),  # down a slope, and up it
        ((4, 3, 1), True, False),  # but not up where it begins with a cliff
        ((1, 1, 4), False, True),  # a plateau: not seen from below, from it one sees down
        ((1, 4, 4), False, False),  # from behind its rim one does not see its foot
        ((4, 1, 4), True, True),  # from plateau to plateau
        ((1, 4), False, True),  # also right at the foot
        ((1, 2), True, True),
    ],
)
def test_the_line_and_the_plateau(heights, there, back) -> None:
    land, last = _row(*heights), (len(heights) - 1, 0)
    assert world_sight.sees(land, (0, 0), last) is there
    assert world_sight.sees(land, last, (0, 0)) is back


def test_between_two_tiles_one_free_side_is_enough() -> None:
    # (0, 0) to (1, 1) runs along the edge between (1, 0) and (0, 1).
    heights = {(0, 0): 1, (1, 0): 5, (0, 1): 1, (1, 1): 1}
    assert world_sight.sees(_land(heights), (0, 0), (1, 1))
    assert not world_sight.sees(_land({**heights, (0, 1): 5}), (0, 0), (1, 1))
    del heights[(0, 1)]  # one missing: the other decides
    assert not world_sight.sees(_land(heights), (0, 0), (1, 1))
    del heights[(1, 0)]  # nothing between them
    assert world_sight.sees(_land(heights), (0, 0), (1, 1))


def test_longer_lines_use_their_own_height_at_every_step() -> None:
    assert world_sight.sees(_row(4, 4, 3, 1), (0, 0), (3, 0))
    assert not world_sight.sees(_row(4, 4, 4, 1), (0, 0), (3, 0))


def test_on_the_map() -> None:
    at = lambda tile: world_sight.tiles_in_sight(MAP, tile, world_sight.UNIT_SIGHT)
    # (1, 10) lies at the foot of the plateau with (0, 10) and (1, 9).
    assert not {(0, 10), (1, 9)} & at((1, 10)) and {(1, 10), (0, 11), (1, 11)} <= at((1, 10))
    assert {(1, 10), (0, 11), (1, 11)} <= at((0, 10))
    for tile in MAP.tile_coords():
        assert tile in at(tile) and all(world_sight.distance(tile, t) <= 2 for t in at(tile))


# --- memory -------------------------------------------------------------------------


def _known(snap: dict, player: int) -> tuple[set, dict]:
    row = next(r for r in snap["knowledge"] if r["player_id"] == player)
    return {tuple(t) for t in row["seen"]}, {
        tuple(f["tile"]): {k: v for k, v in f.items() if k != "tile"} for f in row["last_seen"]
    }


def _city(city_id: int, owner: int, at: tuple[int, int], **more) -> dict:
    land = [at, *((at[0] + d[0], at[1] + d[1]) for d in DIRECTIONS)]
    return {
        "id": city_id, "owner_id": owner, "position": list(at), "name": f"C{city_id}",
        "building_ids": [], "current_hp": 150, "current_project": None,
        "population": 1, "food_stored": 0, "locked_tiles": [],
        "owned_tiles": [list(t) for t in land if MAP.has_tile_coord(t)], **more,
    }


def _edit_city(match_id: str, **fields) -> None:
    snap = file_store.read_snapshot(match_id)
    snap["cities"][0].update(fields)
    file_store.write_snapshot(match_id, snap)


def test_a_new_match_starts_with_what_the_units_see(client: TestClient) -> None:
    match_id, _, data = _start_world_match(client)
    snap = file_store.read_snapshot(match_id)
    for player, places in ((0, [(1, 1), (2, 1)]), (1, [(2, 14), (2, 13)])):
        seen, last = _known(snap, player)
        assert seen == set().union(*(world_sight.tiles_in_sight(MAP, p, 2) for p in places))
        assert last == {}
    assert not _known(snap, 0)[0] & _known(snap, 1)[0]


def test_every_step_adds_and_nothing_is_forgotten(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    first = _known(file_store.read_snapshot(match_id), 0)[0]
    middle = _ok(client, match_id, _move(0, 2, (2, 1), (2, 2)), tokens)
    last = _ok(client, match_id, _move(0, 2, (2, 2), (2, 1)), tokens)
    assert first < _known(middle, 0)[0] == _known(last, 0)[0]
    assert _known(last, 1) == _known(middle, 1)  # the other player's is their own
    with TestClient(app) as again:
        assert read(again, match_id).json()["snapshot"] == last


def test_out_of_sight_a_city_stays_as_it_was_last_seen(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _edit_unit(match_id, 2, position=[2, 4])
    _seed_city(match_id, _city(5, 1, (4, 2)))
    snap = _ok(client, match_id, _move(0, 2, (2, 4), (3, 3)), tokens)
    seen, last = _known(snap, 0)
    assert (4, 2) in seen
    assert last[(4, 2)]["city"] == {"name": "C5", "building_ids": [], "current_hp": 150}
    assert last[(3, 3)] == {"owner_id": 1, "city_id": 5}  # its land as well

    # The player leaves; then the city is hurt, builds and loses a tile.
    _edit_unit(match_id, 2, position=[1, 8], remaining_movement=2)
    _ok(client, match_id, _move(0, 2, (1, 8), (1, 7)), tokens)
    land = [t for t in _city(5, 1, (4, 2))["owned_tiles"] if t != [3, 3]]
    _edit_city(match_id, current_hp=40, building_ids=["hearth"], owned_tiles=land)
    snap = _ok(client, match_id, _end_turn(0), tokens)
    assert _known(snap, 0)[1] == last
    now = _known(snap, 1)[1]  # its owner is up to date
    assert now[(4, 2)]["city"]["building_ids"] == ["hearth"] and (3, 3) not in now

    # Back again: the memory is replaced, also by nothing where the land is free now.
    snap = _ok(client, match_id, _end_turn(1), tokens)
    _edit_unit(match_id, 2, position=[2, 4])
    snap = _ok(client, match_id, _move(0, 2, (2, 4), (3, 3)), tokens)
    last = _known(snap, 0)[1]
    assert last[(4, 2)]["city"]["building_ids"] == ["hearth"] and (3, 3) not in last


def _glimpsed(snap: dict, player: int) -> set:
    return {tuple(t) for t in next(r for r in snap["knowledge"] if r["player_id"] == player)["glimpsed"]}


def test_the_edge_of_the_mist_is_one_step_further_by_the_same_rule() -> None:
    def look(at: tuple, row: dict | None = None) -> dict:
        unit = {"id": 1, "owner_id": 0, "position": list(at)}
        snap = {"turn_state": {"players": [0, 1]}, "cities": [], "units": [unit]}
        snap = {**snap, "knowledge": [row]} if row else player_knowledge.with_knowledge(snap, MAP)
        return player_knowledge.current_row(snap, MAP, 0)

    for start in MAP.tile_coords():
        row = look(start)
        seen, edge = ({tuple(t) for t in row[k]} for k in ("seen", "glimpsed"))
        assert seen == world_sight.tiles_in_sight(MAP, start, 2)
        assert edge == world_sight.tiles_in_sight(MAP, start, 3) - seen
    # From the foot of the plateau nothing of its top, not even a glimpse.
    assert not {(0, 10), (1, 9)} & {tuple(t) for t in look((1, 10))["glimpsed"]}
    # A memory from before glimpses gets an edge of the same kind.
    old = {k: v for k, v in look((1, 10)).items() if k in ("player_id", "seen", "last_seen")}
    edge = {tuple(t) for t in look((8, 1), old)["glimpsed"]}
    assert (3, 11) in edge and not {(0, 10), (1, 9)} & edge


def _border(snap: dict, player: int) -> dict:
    row = next(r for r in snap["knowledge"] if r["player_id"] == player)
    return {tuple(b["tile"]): b["owner_id"] for b in row["border_beyond"]}


def test_the_true_border_runs_on_into_unseen_land(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _seed_city(match_id, _city(5, 1, (2, 14)))
    _edit_unit(match_id, 2, position=[3, 8])
    far = _ok(client, match_id, _move(0, 2, (3, 8), (3, 9)), tokens)
    realm = {tuple(t) for t in far["cities"][0]["owned_tiles"]}
    assert not realm & _known(far, 0)[0] and _border(far, 0) == {}  # nothing of it seen: no word of it

    _edit_unit(match_id, 2, position=[1, 11], remaining_movement=2)
    near = _ok(client, match_id, _move(0, 2, (1, 11), (2, 11)), tokens)
    seen, last = _known(near, 0)
    glimpsed = _glimpsed(near, 0)
    border = _border(near, 0)
    assert realm & seen == {(2, 13)}  # one tile of the city's land
    assert set(last) == realm & (seen | glimpsed) and (2, 14) in glimpsed
    assert not set(border) & (seen | glimpsed)
    assert all(owner == (1 if tile in realm else None) for tile, owner in border.items())
    # Along the line from the seen tile, whose the land is on both sides is known.
    known = seen | glimpsed | set(border)
    for tile in realm & (seen | glimpsed):
        assert all((tile[0] + d[0], tile[1] + d[1]) in known for d in DIRECTIONS
                   if MAP.has_tile_coord((tile[0] + d[0], tile[1] + d[1])))
    assert _border(near, 1) == {}  # the own border needs no such word

    # Out of sight it stays as it was, also when the land changes hands.
    _edit_unit(match_id, 2, position=[1, 8], remaining_movement=2)
    _edit_city(match_id, owned_tiles=[[2, 14]])
    assert _border(_ok(client, match_id, _move(0, 2, (1, 8), (1, 7)), tokens), 0) == border


def test_any_changeable_fact_is_remembered_the_same_way(monkeypatch) -> None:
    """Felled forest and the like need only a line in tile_facts."""
    facts = {(3, 1): {"ground_cover": "open"}}
    monkeypatch.setattr(player_knowledge, "tile_facts", lambda snap: facts if snap["felled"] else {})
    unit = {"id": 1, "owner_id": 0, "position": [2, 1]}
    away = {**unit, "position": [1, 12]}
    base = {"turn_state": {"players": [0, 1]}, "cities": [], "units": [away], "felled": False}
    base["knowledge"] = [{"player_id": 0, "seen": [[3, 1]], "last_seen": []}]
    gone = player_knowledge.after_action(base, {**base, "felled": True}, MAP)
    assert _known(gone, 0)[1] == {}
    back = player_knowledge.after_action(gone, {**gone, "units": [unit]}, MAP)
    assert _known(back, 0)[1] == facts


def test_a_unit_that_falls_saw_what_it_took_part_in(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _seed_city(match_id, _city(5, 1, (4, 2)))
    _edit_unit(match_id, 2, position=[3, 3], current_hp=1)
    snap = _ok(client, match_id, {
        "schema_version": 1, "action_type": "attack_city", "actor_id": 0,
        "attacker_id": 2, "city_id": 5,
    }, tokens)
    assert all(u["id"] != 2 for u in snap["units"])
    assert _known(snap, 0)[1][(4, 2)]["city"]["current_hp"] == snap["cities"][0]["current_hp"] < 150


def test_a_match_from_before_starts_with_what_is_seen_now(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    old = file_store.read_snapshot(match_id)
    start = old.pop("knowledge")
    file_store.write_snapshot(match_id, old)
    assert read(client, match_id).json()["snapshot"] == {**old, "knowledge": start}
    assert file_store.read_snapshot(match_id) == old  # reading writes nothing
    snap = _ok(client, match_id, _move(0, 2, (2, 1), (2, 2)), tokens)
    assert {tuple(t) for t in start[0]["seen"]} < _known(snap, 0)[0]
    assert file_store.read_snapshot(match_id)["knowledge"] == snap["knowledge"]
