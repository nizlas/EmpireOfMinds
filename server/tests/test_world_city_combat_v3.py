"""City combat on the world path: strength, garrison, healing, capture, the economy
around it, Palace, elimination and military victory."""

from __future__ import annotations

import re
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from app.domain import city_combat_rules as ccr
from app.domain import match_lifecycle, world_actions
from app.main import app
from app.storage import file_store
from test_world_combat_v3 import _attack, _place_adjacent_cliff
from test_world_found_city_v3 import _get_legal
from test_world_map_actions_v3 import _end_turn, _move
from test_world_tile_slots_v3 import Game, _capture, _drop, _edit, _escort, _found, _unit
from world_read import read

# Game: own warrior 2 and settler 1 on a, enemy warrior 4 on b, enemy settler 3 far away.


def _hit(attacker: int = 2, city: int = 1, actor: int = 0) -> dict:
    return {
        "schema_version": 1, "action_type": "attack_city", "actor_id": actor,
        "attacker_id": attacker, "city_id": city,
    }


def _city(snap: dict, city_id: int = 1) -> dict:
    return next(c for c in snap["cities"] if c["id"] == city_id)


def _change(match_id: str, fn) -> None:
    """Test fixture only."""
    snap = file_store.read_snapshot(match_id)
    fn(snap)
    file_store.write_snapshot(match_id, snap)


def _add_city(game: Game, city_id: int, owner: int, pos, **fields) -> None:
    def add(snap: dict) -> None:
        snap["cities"].append({
            "id": city_id, "owner_id": owner, "position": list(pos), "name": f"C{city_id}",
            "building_ids": [], "owned_tiles": [list(pos)], "current_project": None,
            "population": 1, "food_stored": 0, "locked_tiles": [], "current_hp": 150, **fields,
        })
        snap["next_city_id"] = max(c["id"] for c in snap["cities"]) + 1
    _change(game.id, add)


def _set_city(game: Game, city_id: int = 1, **fields) -> None:
    _change(game.id, lambda s: _city(s, city_id).update(fields))


@pytest.fixture()
def game(client: TestClient) -> Game:
    """Enemy city 1, its capital, on b with warrior 4 as garrison."""
    g = Game(client)
    _add_city(g, 1, 1, g.b, building_ids=["palace"])
    return g


# ------------------------------------------------------------------- strength


@pytest.mark.parametrize(
    "kind, bonuses",
    [("warrior", (10, 5, 1)), ("bronze_armed_warrior", (15, 7, 1)), ("settler", (0, 0, 0))],
)
def test_garrison_bonus(kind: str, bonuses: tuple[int, ...]) -> None:
    assert tuple(ccr.garrison_bonus(kind, hp) for hp in (100, 50, 10)) == bonuses
    assert ccr.garrison_bonus(None) == 0


def test_the_bonus_is_rounded_down_once() -> None:
    assert [20 * hp // 200 for hp in range(101)] == [ccr.garrison_bonus("warrior", hp) for hp in range(101)]
    assert ccr.garrison_bonus("warrior", 9) == 0  # no minimum of one


@pytest.mark.parametrize(
    "garrison_hp, city_hp, strength, city_loss, attacker_loss",
    [
        (None, 150, 20, 30, 30), (100, 150, 30, 20, 45), (50, 150, 25, 25, 37),
        (None, 40, 20, 30, 30),  # the city's own lost HP does not weaken it
    ],
)
def test_city_takes_damage_first_and_strikes_back(
    game: Game, garrison_hp, city_hp: int, strength: int, city_loss: int, attacker_loss: int
) -> None:
    _set_city(game, current_hp=city_hp)
    if garrison_hp is None:
        _edit(game.id, 4, position=[2, 13])
    else:
        _edit(game.id, 4, current_hp=garrison_hp)
    before = _unit(file_store.read_snapshot(game.id), 4)
    snap = game.do(_hit())
    ev = game.event
    assert (ev["attacker_strength"], ev["city_strength"]) == (20, strength)
    assert (ev["city_damage_taken"], ev["attacker_damage_taken"]) == (city_loss, attacker_loss)
    assert ev["retaliated"] is True and ev["city_captured"] is False
    assert _city(snap)["current_hp"] == city_hp - city_loss and _city(snap)["owner_id"] == 1
    assert _unit(snap, 4) == before  # the garrison is never hurt
    me = _unit(snap, 2)
    assert (me["position"], me["current_hp"], me["remaining_movement"], me["has_attacked"]) == (
        list(game.a), 100 - attacker_loss, 0, True)
    game.refuse(_hit(), "attacker_already_attacked")


def test_attacker_killed_by_the_city_leaves_its_escort(game: Game) -> None:
    game.do(_escort(0, 1))
    _edit(game.id, 2, current_hp=10)
    snap = game.do(_hit())
    assert game.event["attacker_killed"] is True and game.event["attacker_damage_taken"] == 10
    assert all(u["id"] != 2 for u in snap["units"])
    assert _unit(snap, 1)["position"] == list(game.a) and "escorted_by" not in _unit(snap, 1)


def test_a_wounded_attacker_is_weaker_and_no_blow_at_zero(game: Game) -> None:
    _edit(game.id, 2, current_hp=70)
    _edit(game.id, 4, current_hp=50)
    _set_city(game, current_hp=20)
    snap = game.do(_hit())
    ev = game.event
    assert (ev["attacker_strength"], ev["city_strength"]) == (17, 25)
    assert ev["city_damage_taken"] == 20  # computed 22, only 20 to lose
    assert ev["retaliated"] is False and ev["city_captured"] is True
    assert _unit(snap, 2)["current_hp"] == 70


# ---------------------------------------------------------- the city as a shield


def test_nothing_reaches_the_units_in_an_enemy_city(game: Game) -> None:
    _edit(game.id, 3, position=list(game.b))
    game.refuse(_attack(0, 2, 4), "target_in_city")
    game.refuse(_capture(0, 2, 3), "target_is_protected")
    _edit(game.id, 4, position=[2, 13])
    game.refuse(_capture(0, 2, 3), "target_in_city")
    _edit(game.id, 3, position=[2, 14])
    for unit in (1, 2):  # an empty enemy city is no road either
        game.refuse(_move(0, unit, game.a, game.b), "destination_enemy_city")
    assert [a for a in game.rows(2) if "attacker_id" in a] == [_hit()]
    assert all(a.get("to") != list(game.b) for u in (1, 2) for a in game.rows(u))


def test_a_city_at_zero_still_shields_until_a_blow_takes_it(game: Game) -> None:
    _set_city(game, current_hp=0)
    game.refuse(_attack(0, 2, 4), "target_in_city")
    game.refuse(_move(0, 1, game.a, game.b), "destination_enemy_city")
    snap = game.do(_hit())
    assert game.event["city_captured"] is True and game.event["city_damage_taken"] == 0
    assert _unit(snap, 2)["current_hp"] == 100 and _city(snap)["current_hp"] == 50


def test_refused_city_attacks(game: Game) -> None:
    game.refuse(_hit(attacker=1), "attacker_cannot_capture_city")
    game.refuse(_hit(city=9), "unknown_city")
    game.refuse(_hit(attacker=99), "unknown_attacker")
    game.refuse(_hit(attacker=4), "actor_not_owner")
    game.refuse(_hit(actor=1, attacker=4), "not_current_player")
    game.refuse({**_hit(), "city_id": 1.0}, "malformed_action")
    game.do(_escort(0, 1))
    _edit(game.id, 1, remaining_movement=0)
    game.refuse(_hit(), "escort_movement_exhausted")
    _edit(game.id, 1, remaining_movement=2)
    _edit(game.id, 2, remaining_movement=0)
    game.refuse(_hit(), "movement_exhausted")
    _edit(game.id, 2, remaining_movement=2)
    _set_city(game, position=[2, 14])
    game.refuse(_hit(), "unknown_city")  # out of sight and never seen
    _edit(game.id, 2, position=[2, 12])
    game.refuse(_hit(), "defender_not_adjacent")
    _set_city(game, owner_id=0)
    game.refuse(_hit(), "cannot_attack_own_city")


def test_no_city_attack_over_a_cliff(game: Game) -> None:
    _place_adjacent_cliff(game.id)
    _drop(game.id, 1)
    _set_city(game, position=_unit(file_store.read_snapshot(game.id), 4)["position"])
    game.refuse(_hit(), "attack_cliff_blocked")
    assert "attack_city" not in game.kinds(2)


# -------------------------------------------------------------------- healing


def test_city_heals_under_attack_but_its_units_do_not(game: Game) -> None:
    _set_city(game, current_hp=100)
    _edit(game.id, 4, current_hp=50)
    _edit(game.id, 3, position=list(game.b), current_hp=95)
    snap = game.do(_hit())
    hp = _city(snap)["current_hp"]
    snap = game.do(_end_turn(0))  # the enemy's turn starts
    assert _city(snap)["current_hp"] == hp + 10
    assert (_unit(snap, 4)["current_hp"], _unit(snap, 3)["current_hp"]) == (50, 95)
    assert "attacked_since_owner_turn" not in _city(snap)
    game.do(_end_turn(1))
    snap = game.do(_end_turn(0))  # a quiet round
    assert _city(snap)["current_hp"] == hp + 20
    assert (_unit(snap, 4)["current_hp"], _unit(snap, 3)["current_hp"]) == (60, 100)  # never above max


def test_a_unit_entering_after_the_attack_does_not_heal(game: Game) -> None:
    _edit(game.id, 4, position=list(game.c), current_hp=50)
    _change(game.id, lambda s: _city(s).update(attacked_since_owner_turn=True))
    _edit(game.id, 4, position=list(game.b))
    assert _unit(game.do(_end_turn(0)), 4)["current_hp"] == 50


def test_healing_limits_and_who_is_healed(game: Game) -> None:
    _set_city(game, current_hp=145)
    _edit(game.id, 4, position=list(game.c), current_hp=50)  # outside the city
    _edit(game.id, 2, current_hp=50)
    snap = game.do(_end_turn(0))
    assert _city(snap)["current_hp"] == 150
    assert (_unit(snap, 4)["current_hp"], _unit(snap, 2)["current_hp"]) == (50, 50)
    _set_city(game, current_hp=0)
    game.do(_end_turn(1))
    assert _city(file_store.read_snapshot(game.id))["current_hp"] == 0  # only at the owner's start
    assert _city(game.do(_end_turn(0)))["current_hp"] == 10


def test_a_city_saved_before_hp_reads_as_undamaged(game: Game) -> None:
    _change(game.id, lambda s: _city(s).pop("current_hp"))
    assert _city(game.do(_hit()))["current_hp"] == 130


# -------------------------------------------------------------------- capture


@pytest.mark.parametrize("escorting", [False, True])
@pytest.mark.parametrize("settler_inside", [False, True])
def test_capture_hands_over_everything_at_once(
    game: Game, escorting: bool, settler_inside: bool
) -> None:
    _set_city(
        game, current_hp=5, population=3, food_stored=9, locked_tiles=[list(game.c)],
        owned_tiles=[list(game.b), list(game.c)], building_ids=["archive_hut", "hearth", "palace"],
        current_project={"project_id": "produce_unit:warrior", "progress": 6, "cost": 6},
    )
    _change(game.id, lambda s: s["units"].append(
        {**_unit(s, 4), "id": 9, "position": list(game.c), "current_hp": 33}))
    if settler_inside:
        _edit(game.id, 3, position=list(game.b), escorted_by=4)
    if escorting:
        game.do(_escort(0, 1))
    progress = file_store.read_snapshot(game.id)["progress_state"]
    snap = game.do(_hit())
    city = _city(snap)
    assert city == {
        **city, "owner_id": 0, "current_hp": 50, "population": 2, "food_stored": 0,
        "locked_tiles": [], "current_project": None, "position": list(game.b),
        "owned_tiles": [list(game.b), list(game.c)],
        "building_ids": ["archive_hut", "hearth", "palace"],  # the new owner's first city
    }
    assert all(u["id"] != 4 for u in snap["units"]) and game.event["destroyed_unit_ids"] == [4]
    assert (_unit(snap, 2)["position"], _unit(snap, 2)["remaining_movement"]) == (list(game.b), 0)
    own = _unit(snap, 1)
    if escorting:
        assert (own["position"], own["escorted_by"], own["remaining_movement"]) == (list(game.b), 2, 0)
    else:
        assert own["position"] == list(game.a) and own["remaining_movement"] == 2
    other = _unit(snap, 9)
    assert (other["owner_id"], other["position"], other["current_hp"]) == (1, list(game.c), 33)
    assert snap["progress_state"] == progress  # no tech, no research moves
    if settler_inside and escorting:
        got = _unit(snap, 3)
        assert got["position"] == list(game.a) and "escorted_by" not in got
        assert (got["owner_id"], got["remaining_movement"], got["just_captured"]) == (0, 0, True)
        game.refuse(_found(0, 3, game.a), "unit_just_captured")
    assert game.event["captured_unit_ids"] == ([3] if settler_inside else [])


@pytest.fixture()
def lone_attacker(game: Game) -> Game:
    """No own settler beside the attacker, so a captured one stays in the city."""
    _edit(game.id, 1, position=[1, 1])
    return game


def test_captured_settler_stays_in_the_city_without_an_own_escort(lone_attacker: Game) -> None:
    game = lone_attacker
    _set_city(game, current_hp=5)
    _add_city(game, 2, 1, [2, 14])
    _edit(game.id, 3, position=list(game.b))
    snap = game.do(_hit())
    assert _unit(snap, 3)["position"] == _unit(snap, 2)["position"] == list(game.b)
    assert "escorted_by" not in _unit(snap, 3)


def test_population_never_falls_below_one(game: Game) -> None:
    _set_city(game, current_hp=1)
    assert _city(game.do(_hit()))["population"] == 1


# ------------------------------------------------------- economy around capture


def _choose(game: Game, player: int, science: str) -> None:
    def edit(snap: dict) -> None:
        ps = world_actions.progress_state_for(snap).with_current_research(player, science)
        snap["progress_state"] = ps.to_snapshot_dict()
    _change(game.id, edit)


def _research(snap: dict, player: int, science: str) -> int:
    return world_actions.progress_state_for(snap).science_progress_for(player, science)


def test_captured_city_yields_from_the_owners_next_turn_end(game: Game) -> None:
    _set_city(game, current_hp=5, food_stored=9, building_ids=["archive_hut", "palace"])
    _add_city(game, 2, 0, [1, 1], building_ids=["palace"])
    _choose(game, 0, "stone_tools")
    game.do(_hit())
    served = _get_legal(game.client, game.id, 0, token=game.tokens[0]).json()
    assert served["research_per_turn"] == 1  # the old capital only
    economy = _get_legal(
        game.client, game.id, 0, token=game.tokens[0], selected_city_id=1
    ).json()["city_economy"]
    assert economy["captured_this_turn"] is True
    game.do({
        "schema_version": 2, "action_type": "set_city_production", "actor_id": 0, "city_id": 1,
        "project_id": "produce_unit:warrior",
    })
    snap = game.do(_end_turn(0))
    assert (_city(snap)["food_stored"], _city(snap)["current_project"]["progress"]) == (0, 0)
    assert _research(snap, 0, "stone_tools") == 1
    snap = game.do(_end_turn(1))
    assert _city(snap)["current_hp"] == 60  # heals at once, but its units do not
    assert _unit(snap, 2)["current_hp"] == 100
    snap = game.do(_end_turn(0))
    assert _city(snap)["current_project"]["progress"] >= 1
    assert _research(snap, 0, "stone_tools") == 1 + 3


def test_unit_healing_waits_after_a_capture(game: Game) -> None:
    _set_city(game, current_hp=5)
    _edit(game.id, 2, current_hp=40)
    game.do(_hit())
    assert _unit(game.next_own_turn(), 2)["current_hp"] == 40
    assert _unit(game.next_own_turn(), 2)["current_hp"] == 50


def test_a_city_that_was_only_attacked_keeps_yielding(game: Game) -> None:
    _set_city(game, current_project={"project_id": "produce_unit:warrior", "progress": 0, "cost": 6})
    _choose(game, 1, "stone_tools")
    game.do(_hit())
    game.do(_end_turn(0))
    snap = game.do(_end_turn(1))
    assert _city(snap)["current_project"]["progress"] >= 1
    assert _research(snap, 1, "stone_tools") == 1


def test_finished_project_is_lost_and_delivered_to_nobody(game: Game) -> None:
    _set_city(game, current_hp=5,
              current_project={"project_id": "produce_unit:settler", "progress": 6, "cost": 6})
    game.do(_hit())
    game.do(_end_turn(0))
    snap = game.do(_end_turn(1))
    assert all(u["id"] <= 4 for u in snap["units"])


# --------------------------------------------------------------------- palace


def _palaces(snap: dict) -> dict[int, list[int]]:
    out: dict[int, list[int]] = {}
    for c in snap["cities"]:
        out.setdefault(c["owner_id"], []).extend([c["id"]] * c["building_ids"].count("palace"))
    return out


def test_palace_moves_to_the_losers_lowest_city_id(game: Game) -> None:
    _set_city(game, current_hp=5)
    _add_city(game, 3, 1, [2, 14])
    _add_city(game, 2, 1, [2, 12])
    _add_city(game, 4, 0, [1, 1], building_ids=["palace"])
    assert _palaces(game.do(_hit())) == {0: [4], 1: [2]}


def test_losing_another_city_leaves_the_palace(game: Game) -> None:
    _set_city(game, current_hp=5, building_ids=["hearth"])
    _add_city(game, 2, 1, [2, 14], building_ids=["palace"])
    assert _palaces(game.do(_hit())) == {0: [1], 1: [2]}


def test_palace_is_never_doubled_over_repeated_captures() -> None:
    import itertools

    for owners in itertools.product((0, 1), repeat=3):
        cities = {i + 1: ccr.CityHolding(o, []) for i, o in enumerate(owners)}
        for p in (0, 1):
            first = min((i for i, c in cities.items() if c.owner_id == p), default=None)
            if first:
                cities[first] = ccr.CityHolding(p, ["palace"])
        for order in itertools.product((1, 2, 3), repeat=4):
            now = dict(cities)
            for cid in order:
                new_owner = 1 - now[cid].owner_id
                buildings = ccr.buildings_after_capture(now, cid, new_owner)
                now = {
                    i: ccr.CityHolding(new_owner if i == cid else c.owner_id, buildings[i])
                    for i, c in now.items()
                }
                for p in (0, 1):
                    held = [c for c in now.values() if c.owner_id == p]
                    assert sum(list(c.building_ids).count("palace") for c in held) == (1 if held else 0)


def test_recapture_does_not_bring_the_palace_back(game: Game) -> None:
    _set_city(game, current_hp=5)
    _add_city(game, 2, 1, [2, 14])
    snap = game.do(_hit())
    assert _palaces(snap) == {0: [1], 1: [2]}
    _edit(game.id, 3, position=list(game.c), type_id="warrior")
    game.do(_end_turn(0))
    _set_city(game, current_hp=1)
    snap = game.do(_hit(attacker=3, actor=1))
    assert _palaces(snap) == {1: [2]} and _city(snap)["owner_id"] == 1


def test_buildings_of_an_old_match_are_stored_before_the_owner_changes(game: Game) -> None:
    _set_city(game, current_hp=5)
    _add_city(game, 2, 1, [2, 14])
    _change(game.id, lambda s: [c.pop("building_ids") for c in s["cities"]])
    assert _palaces(game.do(_hit())) == {0: [1], 1: [2]}


def test_player_without_cities_keeps_research_and_gets_a_palace_again(game: Game) -> None:
    _set_city(game, current_hp=5)
    _choose(game, 1, "stone_tools")
    game.do(_end_turn(0))
    snap = game.do(_end_turn(1))
    assert _research(snap, 1, "stone_tools") == 1
    _set_city(game, current_hp=5)
    game.do(_hit())
    game.do(_end_turn(0))
    snap = game.do(_end_turn(1))
    ps = world_actions.progress_state_for(snap)
    assert _research(snap, 1, "stone_tools") == 1 and ps.current_research_for(1) == "stone_tools"
    game.do(_end_turn(0))
    snap = game.do(_found(1, 3, [2, 14]))
    assert _palaces(snap)[1] == [2]
    assert _research(game.do(_end_turn(1)), 1, "stone_tools") == 2


# ------------------------------------------------------- elimination and result


def _only(game: Game, *enemy: tuple[str, tuple[int, int]]) -> None:
    """The enemy has city 1 with garrison 4, plus exactly these units elsewhere."""
    _set_city(game, current_hp=5)

    def edit(snap: dict) -> None:
        base = _unit(snap, 4)
        snap["units"] = [u for u in snap["units"] if u["id"] != 3] + [
            {**base, "id": 20 + i, "type_id": kind, "position": list(pos)}
            for i, (kind, pos) in enumerate(enemy)
        ]
    _change(game.id, edit)


@pytest.mark.parametrize("left", ["settler", "warrior", "bronze_armed_warrior"])
def test_losing_the_last_city_is_not_the_end_with_a_way_back(game: Game, left: str) -> None:
    _only(game, (left, (2, 13)))
    snap = game.do(_hit())
    assert "match_result" not in snap and _unit(snap, 20)["owner_id"] == 1


def test_last_city_and_nothing_left_ends_the_match_for_good(game: Game) -> None:
    _only(game)
    snap = game.do(_hit())
    assert snap["match_result"] == {
        "winner_id": 0, "reason": "last_player_standing", "revision": snap["revision"]}
    events = file_store.read_events(game.id)
    assert [e["action_type"] for e in events[-2:]] == ["attack_city", "match_finished"]
    assert events[-1]["index"] == events[-2]["index"] + 1 and events[-1]["revision"] == snap["revision"]
    for action in (_end_turn(0), _move(0, 1, game.a, game.b), _hit(), _end_turn(1)):
        game.refuse(action, "match_finished")
    with TestClient(app) as again:
        assert read(again, game.id).json()["snapshot"] == snap
        game.client = again
        game.refuse(_end_turn(0), "match_finished")
        assert _get_legal(again, game.id, 0, token=game.tokens[0]).json()["actions"] == []


def test_capturing_the_last_settler_ends_the_match(game: Game) -> None:
    _change(game.id, lambda s: s["cities"].clear())
    _drop(game.id, 4)
    _edit(game.id, 3, position=list(game.b))
    snap = game.do(_capture(0, 2, 3))
    assert snap["match_result"]["winner_id"] == 0 and _unit(snap, 3)["owner_id"] == 0


def test_defeating_the_last_warrior_ends_the_match(game: Game) -> None:
    _change(game.id, lambda s: s["cities"].clear())
    _drop(game.id, 3)
    _edit(game.id, 4, current_hp=1)
    assert game.do(_attack(0, 2, 4))["match_result"]["winner_id"] == 0


@pytest.mark.parametrize("against_city", [False, True])
def test_dying_on_the_own_turn_loses_the_match(game: Game, against_city: bool) -> None:
    _drop(game.id, 1)
    _edit(game.id, 2, current_hp=5)
    if not against_city:
        _change(game.id, lambda s: s["cities"].clear())
    snap = game.do(_hit() if against_city else _attack(0, 2, 4))
    assert snap["match_result"]["winner_id"] == 1


def test_other_units_alone_do_not_keep_a_player_in(game: Game, monkeypatch) -> None:
    """No such unit exists yet: a stand-in type that neither founds nor captures."""
    from app.domain.content import unit_definitions

    monkeypatch.setitem(unit_definitions._DEFINITIONS, "stand_in_scout", {
        **unit_definitions._DEFINITIONS["warrior"], "id": "stand_in_scout", "role": "recon"})
    _only(game, ("stand_in_scout", (2, 13)))
    snap = game.do(_hit())
    assert snap["match_result"]["winner_id"] == 0
    assert all(u["owner_id"] == 0 for u in snap["units"])


def test_nobody_is_eliminated_while_founding_or_ending_turns(game: Game) -> None:
    """Only actions that take something away are checked."""
    _change(game.id, lambda s: s["cities"].clear())
    snap = game.do(_found(0, 1, game.a))
    assert "match_result" not in snap and "match_result" not in game.do(_end_turn(0))
    assert match_lifecycle.match_result(snap) is None


# --------------------------------------------------------------------- served


def test_served_strength_is_what_the_attack_uses(game: Game) -> None:
    _edit(game.id, 4, current_hp=50)
    body = _get_legal(game.client, game.id, 0, token=game.tokens[0]).json()
    assert body["city_combat"] == [{
        "city_id": 1, "current_hp": 150, "max_hp": 150, "strength": 25, "base": 20, "garrison": 5}]
    game.do(_hit())
    assert game.event["city_strength"] == 25


def test_client_shows_the_same_default_hp() -> None:
    text = (
        Path(__file__).resolve().parents[2] / "game/presentation/world/world_map_labels.gd"
    ).read_text(encoding="utf-8")
    assert int(re.search(r"const CITY_MAX_HP := (\d+)", text).group(1)) == ccr.MAX_HP
