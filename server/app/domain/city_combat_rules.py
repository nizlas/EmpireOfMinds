"""City combat: the ONE rule for a city's strength, healing, capture and Palace.

Pure and map-neutral; callers pass plain facts and store the result. The exchange
itself is the shared one, combat_rules.resolve_combat. Values are provisional
playtest values (owner, 2026-12-31).

- A city defends with BASE_DEFENCE plus its garrison's bonus. Its own lost HP
  never weakens it. It strikes back while it has HP left.
- The garrison is the owner's military unit on the city tile. Its bonus follows
  its share of HP and is not reduced again by the wounded deduction.
- The city heals HEAL at every start of its owner's turn, attacked or not. Units
  on its tile heal HEAL only if the city was not attacked since the owner's
  previous turn start.
"""

from __future__ import annotations

from collections.abc import Mapping, Sequence
from dataclasses import dataclass

from app.domain.combat_rules import CombatStrength
from app.domain.content import unit_definitions
from app.domain.content.building_definitions import BUILDING_ID_PALACE

MAX_HP = 150
BASE_DEFENCE = 20
HEAL = 10
CAPTURED_HP = 50


def garrison_bonus(type_id: str | None, current_hp: int = 0) -> int:
    """floor(0.5 * base defence strength * HP / max HP); 0 without a garrison."""
    if type_id is None:
        return 0
    base = unit_definitions.combat_strength_for_type(type_id)
    return base * current_hp // (2 * unit_definitions.max_hp_for_type(type_id))


def city_strength(bonus: int) -> CombatStrength:
    return CombatStrength(
        base=BASE_DEFENCE, bonus=bonus, wounded=0, effective=BASE_DEFENCE + bonus
    )


def healed(current_hp: int, max_hp: int) -> int:
    return min(max_hp, current_hp + HEAL)


def population_after_capture(population: int) -> int:
    return max(1, population - 1)


@dataclass(frozen=True)
class CityHolding:
    owner_id: int
    building_ids: Sequence[str]


def buildings_after_capture(
    cities: Mapping[int, CityHolding], captured_id: int, new_owner_id: int
) -> dict[int, list[str]]:
    """Every city's buildings once ``captured_id`` has changed owner. Buildings
    stay, but a Palace never comes along: whichever of the two players then has
    cities and no Palace gets one, in the city with the lowest id (founded
    first). A player who already has one keeps it where it is."""
    old_owner_id = cities[captured_id].owner_id
    owner = {cid: c.owner_id for cid, c in cities.items()} | {captured_id: new_owner_id}
    out = {cid: list(c.building_ids) for cid, c in cities.items()}
    out[captured_id] = [b for b in out[captured_id] if b != BUILDING_ID_PALACE]
    for player in (old_owner_id, new_owner_id):
        held = sorted(cid for cid in out if owner[cid] == player)
        if held and not any(BUILDING_ID_PALACE in out[cid] for cid in held):
            out[held[0]] = sorted([*out[held[0]], BUILDING_ID_PALACE])
    return out
