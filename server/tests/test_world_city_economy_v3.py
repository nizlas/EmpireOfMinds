"""First city economy: the pure rule with hand-made facts, and food, growth, worked
and locked tiles on the real world path."""

from __future__ import annotations

from fastapi.testclient import TestClient

from app.domain import city_economy_rules as rules
from app.domain.map_content_loader import load_world_map
from app.domain.world_match import DEFAULT_WORLD_MAP_ID
from app.domain.world_scenario import _SPAWN_TABLES
from app.storage import file_store
from test_world_found_city_v3 import _get_legal
from test_world_map_actions_v3 import _assert_reject, _post, _start_world_match
from test_world_production_v3 import _end_turn
from test_world_research_hearth_v3 import _ok, _round
from test_world_set_city_production_v3 import _found_capital, _set_prod
from world_read import read

C = (0, 0)
OPEN = [(1, 0), (0, 1)]
FOREST = [(0, -1), (-1, 0)]


def _economy(population=1, locked=(), buildings=("palace",), tiles=(*FOREST, *OPEN)):
    return rules.city_economy(
        population=population, center=C, owned_tiles=[C, *tiles], locked_tiles=locked,
        building_ids=buildings, ground_at=lambda t: "forest" if t in FOREST or t == C else "open",
    )


def test_open_or_forest_and_the_centre_is_counted_once() -> None:
    grow, make = _economy(), _economy(locked=[FOREST[0]])
    assert (grow.food_income, grow.food_net, grow.production) == (3, 2, 1)
    assert (make.food_income, make.food_net, make.production) == (2, 1, 2)
    assert C not in _economy(population=9).worked
    nobody = _economy(tiles=())
    assert (nobody.food_income, nobody.production, nobody.unemployed) == (1, 1, 1)


def test_hearth_adds_one_once() -> None:
    e = _economy(locked=[FOREST[0]], buildings=("hearth", "palace"))
    assert (e.production_center, e.production_tiles, e.production_buildings) == (1, 1, 1)
    assert e.production == 3


def test_locked_first_then_open_before_forest_in_a_stable_order() -> None:
    assert _economy(population=4).worked == [(0, 1), (1, 0), (-1, 0), (0, -1)]
    e = _economy(population=2, locked=[(0, -1)])
    assert e.worked == [(0, -1), (0, 1)]


def test_unemployed_eat_but_yield_nothing_and_there_is_no_limit() -> None:
    e = _economy(population=9)
    assert (len(e.worked), e.unemployed, e.food_consumption) == (4, 5, 9)
    assert (e.food_income, e.food_net) == (7, -2)


def _food(population: int, stored: int, income: int, consumption: int):
    return rules.advance_food(
        city_id=1, owner_id=0, population=population, food_stored=stored,
        total_food=income, consumption=consumption,
    )


def test_growth_keeps_the_rest_and_a_deficit_stops_at_zero() -> None:
    assert [rules.growth_threshold(p) for p in (1, 2, 3)] == [15, 24, 33]
    assert _food(1, 12, 3, 1)[:2] == (1, 14)
    pop, stored, events = _food(1, 14, 3, 1)
    assert (pop, stored) == (2, 1)
    assert [e["action_type"] for e in events] == ["food_growth_progress", "city_grew"]
    assert _food(9, 5, 7, 9)[:2] == (9, 3)
    assert _food(9, 1, 7, 9)[:2] == (9, 0)
    assert _food(9, 0, 7, 9) == (9, 0, [])
    assert _food(12, 200, 13, 12)[0] == 13  # no population limit


def test_picking_a_tile_locks_unlocks_or_moves_the_last_lock() -> None:
    assert rules.toggled_lock(1, [], (1, 0)) == [(1, 0)]
    assert rules.toggled_lock(1, [(1, 0)], (1, 0)) == []
    assert rules.toggled_lock(1, [(1, 0)], (0, 1)) == [(0, 1)]
    assert rules.toggled_lock(2, [(1, 0)], (0, 1)) == [(1, 0), (0, 1)]


def test_both_starts_offer_forest_and_open_ground() -> None:
    world_map = load_world_map(DEFAULT_WORLD_MAP_ID)
    for _, _, type_id, pos in _SPAWN_TABLES[DEFAULT_WORLD_MAP_ID]:
        if type_id == "settler":
            around = [
                world_map.tile_at(*e.tile_a if e.tile_b == pos else e.tile_b).ground_cover
                for e in world_map.edges_for_tile(*pos)
                if e.transition == "smooth"
            ]
            assert around.count("forest") >= 2 and around.count("open") >= 2


# ----------------------------------------------------------------- world path


def _lock(tiles, actor_id: int = 0, city_id: int = 1, schema: int = 1) -> dict:
    return {
        "schema_version": schema, "action_type": "set_city_locked_tiles",
        "actor_id": actor_id, "city_id": city_id, "tiles": tiles,
    }


def _served(client, match_id, tokens) -> dict:
    return _get_legal(client, match_id, 0, token=tokens[0], selected_city_id=1).json()["city_economy"]


def _capital(snap: dict) -> dict:
    return snap["cities"][0]


def _start(client):
    match_id, tokens, _ = _start_world_match(client)
    snap = _found_capital(client, match_id, tokens[0])["snapshot"]
    city = _capital(snap)
    assert (city["population"], city["food_stored"], city["locked_tiles"]) == (1, 0, [])
    return match_id, tokens


def _forest(economy: dict) -> list[dict]:
    return [t for t in economy["tiles"] if t["ground_cover"] == "forest"]


def test_growth_against_production_over_http(client: TestClient) -> None:
    match_id, tokens = _start(client)
    _ok(client, match_id, _set_prod(0, 1, "produce_unit:warrior"), tokens)
    e = _served(client, match_id, tokens)
    assert (e["food_net"], e["production"], e["growth_threshold"]) == (2, 1, 15)
    assert [t["ground_cover"] for t in e["tiles"] if t["worked"]] == ["open"]

    pick = _forest(e)[0]["pick"]  # the served action is submit-ready
    snap = _ok(client, match_id, pick, tokens)
    e = _served(client, match_id, tokens)
    assert (e["food_net"], e["production"]) == (1, 2)
    assert _capital(snap)["food_stored"] == 0  # choosing moves nothing by itself
    assert _capital(snap)["current_project"]["progress"] == 0

    snap = _ok(client, match_id, _end_turn(0), tokens)
    assert (_capital(snap)["food_stored"], _capital(snap)["current_project"]["progress"]) == (1, 2)
    snap = _ok(client, match_id, _end_turn(1), tokens)  # not on the opponent's turn
    assert (_capital(snap)["food_stored"], _capital(snap)["current_project"]["progress"]) == (1, 2)

    # A reconnecting client reads the same city, lock included.
    assert read(client, match_id).json()["snapshot"] == snap
    assert _capital(snap)["locked_tiles"] == pick["tiles"]
    assert _served(client, match_id, tokens)["production"] == 2

    snap = _ok(client, match_id, _lock([]), tokens)
    assert _served(client, match_id, tokens)["production"] == 1


def test_new_inhabitant_yields_and_eats_from_the_next_turn(client: TestClient) -> None:
    match_id, tokens = _start(client)
    territory = _capital(file_store.read_snapshot(match_id))["owned_tiles"]
    for _ in range(7):
        snap = _round(client, match_id, tokens)
    assert (_capital(snap)["population"], _capital(snap)["food_stored"]) == (1, 14)
    snap = _round(client, match_id, tokens)
    assert (_capital(snap)["population"], _capital(snap)["food_stored"]) == (2, 1)
    assert _capital(snap)["owned_tiles"] == territory
    assert _served(client, match_id, tokens)["food_net"] == 3
    snap = _round(client, match_id, tokens)
    assert _capital(snap)["food_stored"] == 4
    types = [e["action_type"] for e in file_store.read_events(match_id)]
    assert types.count("city_grew") == 1


def test_lock_rejections_write_nothing(client: TestClient) -> None:
    match_id, tokens = _start(client)
    a, b = (t["tile"] for t in _served(client, match_id, tokens)["tiles"][:2])
    before, events = file_store.read_snapshot(match_id), file_store.read_events(match_id)
    for action, token, reason in [
        (_lock([a], schema=2), tokens[0], "unsupported_schema_version"),
        (_lock("x"), tokens[0], "malformed_action"),
        (_lock([a], actor_id=1), tokens[1], "not_current_player"),
        (_lock([a]), tokens[1], "seat_not_allowed"),
        (_lock([a], city_id=9), tokens[0], "unknown_city"),
        (_lock([a, a]), tokens[0], "duplicate_tile"),
        (_lock([[1, 1]]), tokens[0], "tile_is_center"),
        (_lock([[5, 5]]), tokens[0], "tile_not_owned"),
        (_lock([a, b]), tokens[0], "too_many_tiles"),
        (_lock([]), tokens[0], "assignment_unchanged"),
    ]:
        _assert_reject(_post(client, match_id, action, token), reason)
        assert file_store.read_snapshot(match_id) == before
        assert file_store.read_events(match_id) == events
    _ok(client, match_id, _end_turn(0), tokens)
    _assert_reject(_post(client, match_id, _lock([a], actor_id=1), tokens[1]), "city_not_owned_by_player")
