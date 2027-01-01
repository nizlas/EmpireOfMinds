"""High ground in melee: a fixed attack bonus from a higher tile, kept out of the
attacker's defence against retaliation, and the strengths shown before the attack."""

from __future__ import annotations

import pytest
from fastapi.testclient import TestClient

from app.domain import combat_rules
from app.domain import city_combat_rules as ccr
from app.domain.map_content_loader import load_world_map
from app.domain.world_map import EDGE_CLIFF, EDGE_SMOOTH
from test_world_city_combat_v3 import _add_city, _city, _hit, _set_city
from test_world_combat_v3 import REFERENCE_MAP_ID, _attack
from test_world_found_city_v3 import _get_legal
from test_world_tile_slots_v3 import Game, _capture, _edit, _escort, _unit
from world_read import read

WM = load_world_map(REFERENCE_MAP_ID)
ACTIONS = {"unit": _attack(0, 2, 4), "city": _hit()}


def _step(transition: str, drop: int, taken: set) -> tuple[tuple, tuple]:
    """(from, to) over a real edge, ``from`` lying ``drop`` levels above ``to``."""
    for e in WM.all_edges():
        for a, b in ((e.tile_a, e.tile_b), (e.tile_b, e.tile_a)):
            if (
                e.transition == transition
                and WM.tile_elevation(*a) - WM.tile_elevation(*b) == drop
                and not {a, b} & taken
            ):
                return a, b
    raise AssertionError((transition, drop))


def _stand(game: Game, transition: str, drop: int) -> None:
    """Own warrior 2 on the first tile and enemy warrior 4 on the second."""
    taken = {tuple(u["position"]) for i in (1, 3) for u in [_unit(_snap(game), i)]}
    game.a, game.b = _step(transition, drop, taken)
    _edit(game.id, 2, position=list(game.a))
    _edit(game.id, 4, position=list(game.b))


def _snap(game: Game) -> dict:
    return read(game.client, game.id).json()["snapshot"]


def _shown(game: Game) -> list[dict]:
    return _get_legal(
        game.client, game.id, 0, token=game.tokens[0], selected_unit_id=2
    ).json()["attack_strengths"]


@pytest.fixture()
def game(client: TestClient) -> Game:
    return Game(client)


def test_bonus_is_fixed_and_only_for_the_higher_side() -> None:
    assert [combat_rules.height_bonus(a, 3) for a in (1, 2, 3, 4, 5, 6)] == [0, 0, 0, 5, 5, 5]
    s = combat_rules.combat_strength(5, 1, 100, combat_rules.HEIGHT_BONUS)
    assert (s.bonus, s.wounded, s.effective) == (5, 9, 1)  # the floor comes last


@pytest.mark.parametrize(
    "drop, kind, hp, foe, strengths, losses",
    [
        # height above the target, attacker, HP, defender
        # -> attack, attacker's defence, defender; HP lost by attacker and defender
        (0, "warrior", 100, "warrior", (20, 20, 20), (30, 30)),
        (-1, "warrior", 100, "warrior", (20, 20, 20), (30, 30)),
        (1, "warrior", 100, "warrior", (25, 20, 20), (30, 37)),
        (0, "warrior", 100, "bronze_armed_warrior", (20, 20, 30), (45, 20)),
        (1, "warrior", 100, "bronze_armed_warrior", (25, 20, 30), (45, 25)),
        (0, "warrior", 50, "warrior", (15, 15, 20), (37, 25)),
        (1, "warrior", 50, "warrior", (20, 15, 20), (37, 30)),
        (1, "bronze_armed_warrior", 90, "warrior", (34, 29, 20), (21, 53)),
    ],
)
def test_attack_on_a_unit(
    game: Game, drop: int, kind: str, hp: int, foe: str, strengths: tuple, losses: tuple
) -> None:
    _stand(game, EDGE_SMOOTH, drop)
    _edit(game.id, 2, type_id=kind, current_hp=hp)
    _edit(game.id, 4, type_id=foe)
    (shown,) = _shown(game)
    game.do(ACTIONS["unit"])
    ev = game.event
    assert (ev["attacker_strength"], ev["attacker_defence"], ev["defender_strength"]) == strengths
    assert (ev["attacker_damage_taken"], ev["defender_damage_taken"]) == losses
    assert ev["retaliated"] is True
    assert shown == {
        "target": list(game.b), "attack": strengths[0], "base": 30 if kind[0] == "b" else 20,
        "height": 5 if drop > 0 else 0, "wounded": (100 - hp) // 10, "defence": strengths[1],
    }


@pytest.mark.parametrize("drop, attack", [(-1, 20), (0, 20), (1, 25)])
@pytest.mark.parametrize("garrison_hp, strength, in_return", [(None, 20, 30), (100, 30, 45), (50, 25, 37)])
def test_attack_on_a_city(
    game: Game, drop: int, attack: int, garrison_hp: int | None, strength: int, in_return: int
) -> None:
    _stand(game, EDGE_SMOOTH, drop)
    _add_city(game, 1, 1, game.b, building_ids=["palace"])
    if garrison_hp is None:
        _edit(game.id, 4, position=[2, 13])
    else:
        _edit(game.id, 4, current_hp=garrison_hp)
        assert ccr.BASE_DEFENCE + ccr.garrison_bonus("warrior", garrison_hp) == strength
    (shown,) = _shown(game)
    snap = game.do(ACTIONS["city"])
    ev = game.event
    assert (ev["attacker_strength"], ev["attacker_defence"], ev["city_strength"]) == (attack, 20, strength)
    assert (shown["target"], shown["attack"], shown["defence"]) == (list(game.b), attack, 20)
    assert ev["attacker_damage_taken"] == in_return
    lost = combat_rules.damage_for_strengths(attack, strength)
    assert ev["city_damage_taken"] == lost and _city(snap)["current_hp"] == 150 - lost


def test_numbers_against_an_empty_city(game: Game) -> None:
    _stand(game, EDGE_SMOOTH, 1)
    _add_city(game, 1, 1, game.b)
    _edit(game.id, 4, position=[2, 13])
    game.do(ACTIONS["city"])
    assert (game.event["city_damage_taken"], game.event["attacker_damage_taken"]) == (37, 30)


@pytest.mark.parametrize("target", ["unit", "city"])
def test_a_cliff_blocks_despite_the_height(game: Game, target: str) -> None:
    _stand(game, EDGE_CLIFF, 2)
    if target == "city":
        _add_city(game, 1, 1, game.b)
    game.refuse(ACTIONS[target], "attack_cliff_blocked")
    assert _shown(game) == []


@pytest.mark.parametrize("drop, killed", [(0, False), (1, True)])
def test_a_kill_by_the_bonus_gives_no_blow_in_return(game: Game, drop: int, killed: bool) -> None:
    """40 HP against a blow of 47 from above, 38 on level ground."""
    _stand(game, EDGE_SMOOTH, drop)
    _edit(game.id, 4, current_hp=40)
    snap = game.do(ACTIONS["unit"])
    assert (game.event["defender_killed"], game.event["retaliated"]) == (killed, not killed)
    assert (_unit(snap, 2)["current_hp"] == 100) is killed
    assert _unit(snap, 2)["position"] == list(game.b if killed else game.a)


def test_the_bonus_can_take_a_city(game: Game) -> None:
    _stand(game, EDGE_SMOOTH, 1)
    _add_city(game, 1, 1, game.b)
    _edit(game.id, 4, position=[2, 13])
    _set_city(game, current_hp=35)
    snap = game.do(ACTIONS["city"])
    assert game.event["city_captured"] is True and game.event["retaliated"] is False
    assert (_city(snap)["owner_id"], _city(snap)["current_hp"]) == (0, 50)
    assert _unit(snap, 2)["position"] == list(game.b) and _unit(snap, 2)["current_hp"] == 100


def test_escort_follows_and_movement_is_used_up(game: Game) -> None:
    _stand(game, EDGE_SMOOTH, 1)
    _edit(game.id, 1, position=list(game.a))
    _edit(game.id, 4, current_hp=40)
    game.do(_escort(0, 1))
    assert _shown(game)[0]["attack"] == 25
    snap = game.do(ACTIONS["unit"])
    for i in (1, 2):
        assert (_unit(snap, i)["position"], _unit(snap, i)["remaining_movement"]) == (list(game.b), 0)
    assert _unit(snap, 1)["escorted_by"] == 2 and _shown(game) == []


def test_a_capture_shows_no_strengths(game: Game) -> None:
    _stand(game, EDGE_SMOOTH, 1)
    _edit(game.id, 4, type_id="settler")
    act = _capture(0, 2, 4)
    assert act in game.rows(2) and _shown(game) == []
