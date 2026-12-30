"""Deprecated 2D adapter: food surplus -> food_stored -> population growth.

The threshold and growth step live in city_economy_rules. This path keeps its own
policy: 2 food per inhabitant, and a deficit changes nothing.
"""

from __future__ import annotations

from typing import Any

from app.domain import city_economy_rules
from app.domain.city import City
from app.domain.city_yields import city_total_yield, get_yield
from app.domain.scenario import Scenario

def apply_food_growth_for_player(scenario: Scenario, owner_id: int) -> tuple[Scenario, list[dict[str, Any]]]:
    owned = scenario.cities_owned_by(owner_id)
    if not owned:
        return scenario, []

    ids_sorted = sorted(c.id for c in owned if c is not None)
    updates: dict[int, dict[str, int]] = {}
    events: list[dict[str, Any]] = []

    for cid in ids_sorted:
        city = scenario.city_by_id(cid)
        if city is None:
            continue
        y = city_total_yield(scenario, city)
        total_food = get_yield(y, "food")
        consumption = int(city.population) * 2
        surplus = int(total_food) - consumption
        if surplus <= 0:
            continue

        new_pop, new_stored, city_events = city_economy_rules.advance_food(
            city_id=cid,
            owner_id=owner_id,
            population=int(city.population),
            food_stored=int(city.food_stored),
            total_food=int(total_food),
            consumption=consumption,
        )
        events.extend(city_events)

        updates[cid] = {"population": new_pop, "food_stored": new_stored}

    if not updates:
        return scenario, []

    clist = list(scenario.cities())
    new_cities: list[City] = []
    for c2 in clist:
        if c2.id in updates:
            u = updates[c2.id]
            new_cities.append(
                City(
                    id=c2.id,
                    owner_id=c2.owner_id,
                    position=c2.position,
                    current_project=c2.current_project,
                    city_name=c2.city_name,
                    is_capital=c2.is_capital,
                    building_ids=c2.building_ids,
                    owned_tiles=c2.owned_tiles,
                    population=int(u["population"]),
                    manual_worked_tiles=c2.manual_worked_tiles,
                    food_stored=int(u["food_stored"]),
                    worked_tiles_mode=c2.worked_tiles_mode,
                )
            )
        else:
            new_cities.append(c2)

    new_scenario = Scenario(
        scenario.map,
        scenario.units(),
        tuple(new_cities),
        scenario.peek_next_unit_id(),
        scenario.peek_next_city_id(),
        scenario.lightning_tree_hex,
    )
    return new_scenario, events
