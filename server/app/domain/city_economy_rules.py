"""Canonical city-economy rules: the ONE gameplay implementation.

Map-neutral pure module, like city_production_rules: callers pass plain facts
(the city's own tiles and what each kind of ground gives) and store the result.
Yields come from logical map data, never from a rendered terrain or a tree
model. Values are provisional playtest values (owner, 2026-12-30).

- The centre always gives CENTER_YIELD and is never a worked tile. Its
  production is the city's base production; nothing flat is added to it.
- Each inhabitant works at most one of the city's own other tiles. The player
  may lock inhabitants to tiles; the rest are placed automatically, best tile
  first (worked_tile_rank). Inhabitants without a tile are unemployed: no
  yield, but they eat.
- Surplus food is stored. At growth_threshold the city grows by one and keeps
  the remainder. A deficit empties the store, never below 0; nobody is lost.
  There is no population limit.

The deprecated 2D adapters (city_yields.py, food_growth_rules.py) feed their own
yield policy into the same ranking, threshold and growth step.
"""

from __future__ import annotations

import math
from collections.abc import Callable, Collection, Mapping, Sequence
from dataclasses import dataclass
from typing import Any

from app.domain.content import building_definitions

Tile = tuple[int, int]

STARTING_POPULATION = 1
FOOD_PER_INHABITANT = 1
CENTER_YIELD: dict[str, int] = {"food": 1, "production": 1}
# Keyed by the map's ground_cover values.
GROUND_YIELDS: dict[str, dict[str, int]] = {
    "open": {"food": 2, "production": 0},
    "forest": {"food": 1, "production": 1},
}

EVENT_SCHEMA_VERSION = 1
EVENT_TYPE_PROGRESS = "food_growth_progress"
EVENT_TYPE_GREW = "city_grew"


def growth_threshold(population: int) -> int:
    """Food needed for the next inhabitant: 15, 24, 33, 44, ..."""
    j = max(1, int(population)) - 1
    return 15 + j * 8 + int(math.floor(math.pow(float(j), 1.5)))


def worked_tile_rank(tile_yield: Mapping[str, int], tile: Tile) -> tuple[int, ...]:
    """Sort key for automatic placement: highest food + production, then most
    food, then lowest q and r."""
    food, production = tile_yield["food"], tile_yield["production"]
    return (-(food + production), -food, -production, tile[0], tile[1])


def worked_tiles(
    population: int, workable: Collection[Tile], locked: Sequence[Tile],
    ground_at: Callable[[Tile], str],
) -> list[Tile]:
    """Locked tiles first, then the best remaining ones, one per inhabitant."""
    rest = sorted(
        (t for t in workable if t not in locked),
        key=lambda t: worked_tile_rank(GROUND_YIELDS[ground_at(t)], t),
    )
    return [*locked, *rest][:population]


@dataclass(frozen=True)
class CityEconomy:
    population: int
    unemployed: int
    worked: list[Tile]
    food_income: int
    food_consumption: int
    production_center: int
    production_tiles: int
    production_buildings: int

    @property
    def food_net(self) -> int:
        return self.food_income - self.food_consumption

    @property
    def production(self) -> int:
        return self.production_center + self.production_tiles + self.production_buildings


def city_economy(
    *,
    population: int,
    center: Tile,
    owned_tiles: Collection[Tile],
    locked_tiles: Sequence[Tile],
    building_ids: Sequence[str],
    ground_at: Callable[[Tile], str],
) -> CityEconomy:
    """What the city yields per own turn in its present state."""
    workable = [t for t in owned_tiles if t != center]
    worked = worked_tiles(population, workable, locked_tiles, ground_at)
    grounds = [GROUND_YIELDS[ground_at(t)] for t in worked]
    buildings = tuple(building_ids)
    return CityEconomy(
        population=population,
        unemployed=population - len(worked),
        worked=worked,
        food_income=CENTER_YIELD["food"]
        + sum(g["food"] for g in grounds)
        + building_definitions.total_yield(buildings, "food"),
        food_consumption=population * FOOD_PER_INHABITANT,
        production_center=CENTER_YIELD["production"],
        production_tiles=sum(g["production"] for g in grounds),
        production_buildings=building_definitions.total_yield(buildings, "production"),
    )


def advance_food(
    *, city_id: int, owner_id: int, population: int, food_stored: int,
    total_food: int, consumption: int,
) -> tuple[int, int, list[dict[str, Any]]]:
    """One own turn of food: (population, food_stored, unstamped events)."""
    surplus = total_food - consumption
    threshold = growth_threshold(population)
    new_population = population
    new_stored = max(0, food_stored + surplus)
    if surplus > 0 and new_stored >= threshold:
        new_population += 1
        new_stored -= threshold
    common: dict[str, Any] = {
        "schema_version": EVENT_SCHEMA_VERSION,
        "source": "engine",
        "result": "accepted",
        "actor_id": owner_id,
        "city_id": city_id,
        "population_before": population,
        "population_after": new_population,
        "food_stored_after": new_stored,
    }
    events: list[dict[str, Any]] = []
    if (new_population, new_stored) != (population, food_stored):
        events.append(
            {
                **common,
                "action_type": EVENT_TYPE_PROGRESS,
                "food_stored_before": food_stored,
                "total_food": total_food,
                "consumption": consumption,
                "surplus": surplus,
                "growth_threshold": threshold,
            }
        )
    if new_population > population:
        events.append({**common, "action_type": EVENT_TYPE_GREW})
    return new_population, new_stored, events


def validate_locked_tiles(
    *,
    actor_id: int,
    current_player_id: int,
    city_owner_id: int | None,
    population: int,
    center: Tile,
    owned_tiles: Collection[Tile],
    current: Collection[Tile],
    requested: Sequence[Tile],
) -> dict[str, Any]:
    """The canonical decision for replacing a city's locked tiles, in the locked
    first-failure order. ``city_owner_id`` is None when the city does not
    resolve."""
    reason = ""
    if actor_id != current_player_id:
        reason = "not_current_player"
    elif city_owner_id is None:
        reason = "unknown_city"
    elif city_owner_id != actor_id:
        reason = "city_not_owned_by_player"
    elif len(set(requested)) != len(requested):
        reason = "duplicate_tile"
    elif center in requested:
        reason = "tile_is_center"
    elif any(t not in owned_tiles for t in requested):
        reason = "tile_not_owned"
    elif len(requested) > population:
        reason = "too_many_tiles"
    elif set(requested) == set(current):
        reason = "assignment_unchanged"
    return {"ok": reason == "", "reason": reason}


def toggled_lock(population: int, locked: Sequence[Tile], tile: Tile) -> list[Tile]:
    """The locked tiles after the player picks ``tile``: unlock it when locked,
    otherwise lock it. With everyone already locked, the last one moves here."""
    if tile in locked:
        return [t for t in locked if t != tile]
    return [*locked[: population - 1], tile]
