"""N7b/N7g.2/N8a/N8b: read-only legal-actions enumeration for world_map matches.

Separate from the frozen legacy legal_actions.py (no Scenario, no HexMap, no
movement_rules import) but wire-compatible: the response envelope, selection
precedence, and selection errors mirror the legacy endpoint exactly so
clients consume one schema.

Move, attack, found_city, and set_city_production rows are DERIVED, never
re-implemented: candidates are constructed and filtered through the SAME
world validators the POST path uses against the resolved authoritative
WorldMap (moves / attacks) or the snapshot (found_city / production). Every
returned action is therefore submit-ready by construction.

Selected-unit ordering is deterministic: ALL legal attack_unit, capture_unit and
attack_city rows first (canonical DIRECTIONS order of the target tile; a tile never
gives more than one),
then the found_city row when legal, then the set_escort row when another own unit
is on the tile, then all legal move_unit rows (the single steps in canonical
DIRECTIONS order of the destination tile, then a row with its ``path`` for every tile
further off that the unit can reach this turn). Unit summaries count all of them;
settlers stay non-attacking and a unit that has attacked or has no movement
points left advertises neither attacks nor moves (enforced by the validators).
The response also carries unit_combat, the unit's effective strength for display
(null when it cannot fight), and attack_strengths, one row per attack_unit and
attack_city target: the strengths an attack on that tile would use. And
reachable_tiles, how far the unit's movement points last this turn whoever stands
there, for display. The actor summary carries city_combat for
every city the player sees, foreign ones included: HP, base defence, garrison bonus and their sum.

N8b: a selected own city returns submit-ready set_city_production rows in
legacy deterministic order (none, then sorted project ids), filtered through
the world validators — already-active project and clearing an empty project
are excluded by project_already_set, and a building appears only when unlocked
and not yet built in that city. city_summaries count those legal rows. The actor
summary also carries research_actions (submit-ready set_current_research rows)
and research_per_turn, the income the next research tick will use.
After the production rows comes one set_city_locked_tiles row per owned tile
except the centre: the new locked tiles if the player picks that tile. The same
response carries city_economy, the city's present yields and tiles for display.
Unknown/unowned city selections keep the legacy selection_error strings.

A finished match serves no actions.

Strictly read-only: no snapshot, revision, hash, or event changes.
"""

from __future__ import annotations

from typing import Any

from app.domain import city_combat_rules, city_economy_rules, match_lifecycle, world_actions
from app.domain.content import city_project_definitions as cpd
from app.domain.content import progress_definitions
from app.domain.hex_coord import DIRECTIONS
from app.domain.world_map import WorldMap

LEGAL_ACTIONS_SCHEMA_VERSION = 1


def _current_player_id(snap: dict[str, Any]) -> int:
    ts = snap["turn_state"]
    return int(ts["players"][int(ts["current_index"])])


def _unit_by_id(snap: dict[str, Any], unit_id: int) -> dict[str, Any] | None:
    for u in snap.get("units", []):
        if int(u["id"]) == unit_id:
            return u
    return None


def _end_turn_action(actor_id: int) -> dict[str, Any]:
    return {
        "schema_version": world_actions.SCHEMA_VERSION,
        "action_type": world_actions.END_TURN_ACTION_TYPE,
        "actor_id": actor_id,
    }


def _move_actions_for_unit(
    snap: dict[str, Any],
    known: dict[str, Any],
    world_map: WorldMap,
    actor_id: int,
    unit: dict[str, Any],
) -> list[dict[str, Any]]:
    """Submit-ready move_unit rows: the single steps in DIRECTIONS order, then one row
    with its whole ``path`` for every tile further off, by tile."""
    from_q = int(unit["position"][0])
    from_r = int(unit["position"][1])
    out: list[dict[str, Any]] = []
    for dq, dr in DIRECTIONS:
        act = {
            "schema_version": world_actions.SCHEMA_VERSION,
            "action_type": world_actions.MOVE_UNIT_ACTION_TYPE,
            "actor_id": actor_id,
            "unit_id": int(unit["id"]),
            "from": [from_q, from_r],
            "to": [from_q + dq, from_r + dr],
        }
        if not world_actions.validate_move_unit_pre_map(snap, act)["ok"]:
            continue
        if not world_actions.validate_move_unit_destination(world_map, snap, act)["ok"]:
            continue
        out.append(act)
    if not out:
        return out
    for to, path in world_actions.routes(world_map, known, int(unit["id"])).items():
        if len(path) > 1:
            out.append({**out[0], "to": list(to), "path": [list(t) for t in path]})
    return out


def _attack_actions_for_unit(
    snap: dict[str, Any],
    world_map: WorldMap,
    actor_id: int,
    unit: dict[str, Any],
) -> list[dict[str, Any]]:
    """Submit-ready attack_unit, capture_unit and attack_city rows in canonical
    DIRECTIONS order of the target tile — derived through the POST validators only
    (never a second attack-legality implementation)."""
    from_q = int(unit["position"][0])
    from_r = int(unit["position"][1])
    out: list[dict[str, Any]] = []
    for dq, dr in DIRECTIONS:
        for defender in world_actions.units_at(snap, (from_q + dq, from_r + dr)):
            for action_type, validate in (
                (world_actions.ATTACK_UNIT_ACTION_TYPE, world_actions.validate_attack_unit_pre_map),
                (world_actions.CAPTURE_UNIT_ACTION_TYPE, world_actions.validate_capture_unit_pre_map),
            ):
                act = {
                    "schema_version": world_actions.SCHEMA_VERSION,
                    "action_type": action_type,
                    "actor_id": actor_id,
                    "attacker_id": int(unit["id"]),
                    "defender_id": int(defender["id"]),
                }
                if (
                    validate(snap, act)["ok"]
                    and world_actions.validate_attack_unit_target(world_map, snap, act)["ok"]
                ):
                    out.append(act)
        city = world_actions.city_at(snap, (from_q + dq, from_r + dr))
        if city is not None:
            act = {
                "schema_version": world_actions.SCHEMA_VERSION,
                "action_type": world_actions.ATTACK_CITY_ACTION_TYPE,
                "actor_id": actor_id,
                "attacker_id": int(unit["id"]),
                "city_id": int(city["id"]),
            }
            if (
                world_actions.validate_attack_city_pre_map(snap, act)["ok"]
                and world_actions.validate_attack_city_target(world_map, snap, act)["ok"]
            ):
                out.append(act)
    return out


def _set_escort_actions_for_unit(
    snap: dict[str, Any], actor_id: int, unit: dict[str, Any]
) -> list[dict[str, Any]]:
    """The one legal set_escort row: link, or end the link."""
    act = {
        "schema_version": world_actions.SCHEMA_VERSION,
        "action_type": world_actions.SET_ESCORT_ACTION_TYPE,
        "actor_id": actor_id,
        "unit_id": int(unit["id"]),
        "active": world_actions.escort_partner(snap, unit) is None,
    }
    return [act] if world_actions.validate_set_escort(snap, act)["ok"] else []


def _found_city_action_if_legal(
    snap: dict[str, Any],
    actor_id: int,
    unit: dict[str, Any],
) -> list[dict[str, Any]]:
    """Submit-ready found_city row (exact N8a POST shape) when legal."""
    act = {
        "schema_version": world_actions.SCHEMA_VERSION,
        "action_type": world_actions.FOUND_CITY_ACTION_TYPE,
        "actor_id": actor_id,
        "unit_id": int(unit["id"]),
        "position": [int(unit["position"][0]), int(unit["position"][1])],
    }
    if world_actions.validate_found_city(snap, act)["ok"]:
        return [act]
    return []


def _set_city_production_actions_for_city(
    snap: dict[str, Any],
    actor_id: int,
    city_id: int,
) -> list[dict[str, Any]]:
    """Submit-ready set_city_production rows (exact N8b POST shape).

    Deterministic order matches the legacy envelope: none first, then
    lexicographically sorted registry project ids. Filtered through the
    world validators only.
    """
    project_ids = [cpd.PROJECT_ID_NONE, *sorted(c for c in cpd.ids())]
    out: list[dict[str, Any]] = []
    for pid in project_ids:
        act = {
            "schema_version": world_actions.SET_CITY_PRODUCTION_SCHEMA_VERSION,
            "action_type": world_actions.SET_CITY_PRODUCTION_ACTION_TYPE,
            "actor_id": actor_id,
            "city_id": city_id,
            "project_id": pid,
        }
        if world_actions.validate_set_city_production(snap, act)["ok"]:
            out.append(act)
    return out


def _city_economy_payload(
    snap: dict[str, Any], world_map: WorldMap, city: dict[str, Any]
) -> dict[str, Any]:
    """The city's economy as it stands, with one row per workable tile. ``pick``
    is the submit-ready action for picking that tile."""
    e = world_actions.economy_of_city(
        city, world_actions.city_building_ids(snap, city), world_map
    )
    locked = [tuple(t) for t in city["locked_tiles"]]
    tiles = []
    for t in sorted(tuple(t) for t in city["owned_tiles"] if t != city["position"]):
        ground = world_map.tile_at(*t).ground_cover
        tiles.append(
            {
                "tile": list(t),
                "ground_cover": ground,
                **city_economy_rules.GROUND_YIELDS[ground],
                "worked": t in e.worked,
                "locked": t in locked,
                "pick": {
                    "schema_version": world_actions.SCHEMA_VERSION,
                    "action_type": world_actions.SET_CITY_LOCKED_TILES_ACTION_TYPE,
                    "actor_id": int(city["owner_id"]),
                    "city_id": int(city["id"]),
                    "tiles": [
                        list(x)
                        for x in city_economy_rules.toggled_lock(e.population, locked, t)
                    ],
                },
            }
        )
    return {
        "city_id": int(city["id"]),
        "captured_this_turn": world_actions.captured_this_turn(snap, city),
        "population": e.population,
        "unemployed": e.unemployed,
        "food_income": e.food_income,
        "food_consumption": e.food_consumption,
        "food_net": e.food_net,
        "food_stored": int(city["food_stored"]),
        "growth_threshold": city_economy_rules.growth_threshold(e.population),
        "production": e.production,
        "production_center": e.production_center,
        "production_tiles": e.production_tiles,
        "production_buildings": e.production_buildings,
        "tiles": tiles,
    }


def _city_combat_payload(known: dict[str, Any]) -> list[dict[str, int]]:
    """Every city the player sees; a remembered one tells nothing about its defence."""
    snap = known
    out = []
    for city in snap.get("cities", []):
        if city.get("remembered"):
            continue
        s = world_actions.city_combat_strength(snap, city)
        out.append(
            {
                "city_id": int(city["id"]),
                "current_hp": world_actions.city_hp(city),
                "max_hp": city_combat_rules.MAX_HP,
                "strength": s.effective,
                "base": s.base,
                "garrison": s.bonus,
            }
        )
    return out


def _unit_combat_payload(unit: dict[str, Any]) -> dict[str, int] | None:
    """The unit's strength at its present HP, for display. None: cannot fight."""
    s = world_actions.unit_combat_strength(unit)
    if s is None:
        return None
    return {
        "unit_id": int(unit["id"]),
        "current_hp": int(unit["current_hp"]),
        "strength": s.effective,
        "base": s.base,
        "wounded": s.wounded,
    }


def _attack_strengths_payload(
    snap: dict[str, Any],
    world_map: WorldMap,
    unit: dict[str, Any],
    attacks: list[dict[str, Any]],
) -> list[dict[str, Any]]:
    """The strengths each legal attack would use, for display. A capture has none."""
    out = []
    for act in attacks:
        if act["action_type"] == world_actions.CAPTURE_UNIT_ACTION_TYPE:
            continue
        target = (
            world_actions.city_by_id(snap, act["city_id"])
            if "city_id" in act
            else _unit_by_id(snap, act["defender_id"])
        )
        q, r = target["position"]
        attack, defence = world_actions.melee_strengths(world_map, unit, (q, r))
        out.append(
            {
                "target": [q, r],
                "attack": attack.effective,
                "base": attack.base,
                "height": attack.bonus,
                "wounded": attack.wounded,
                "defence": defence.effective,
            }
        )
    return out


def _set_current_research_actions(
    snap: dict[str, Any], actor_id: int
) -> list[dict[str, Any]]:
    out: list[dict[str, Any]] = []
    for science_id in progress_definitions.ids():
        act = {
            "schema_version": world_actions.SCHEMA_VERSION,
            "action_type": world_actions.SET_CURRENT_RESEARCH_ACTION_TYPE,
            "actor_id": actor_id,
            "science_id": science_id,
        }
        if world_actions.validate_set_current_research(snap, act)["ok"]:
            out.append(act)
    return out


def _unit_action_count(
    snap: dict[str, Any],
    known: dict[str, Any],
    world_map: WorldMap,
    actor_id: int,
    unit: dict[str, Any],
) -> int:
    return (
        len(_attack_actions_for_unit(snap, world_map, actor_id, unit))
        + len(_found_city_action_if_legal(snap, actor_id, unit))
        + len(_set_escort_actions_for_unit(snap, actor_id, unit))
        + len(_move_actions_for_unit(snap, known, world_map, actor_id, unit))
    )


def _city_action_count(snap: dict[str, Any], actor_id: int, city_id: int) -> int:
    return len(_set_city_production_actions_for_city(snap, actor_id, city_id))


def compute_world_legal_actions_payload(
    snap: dict[str, Any],
    known: dict[str, Any],
    world_map: WorldMap,
    actor_id: int,
    selected_unit_id: int | None,
    selected_city_id: int | None,
) -> dict[str, Any]:
    """Legacy-shaped legal-actions body for a world match (read-only).

    Out-of-turn actors get is_current_player false with empty actions (no
    rejection — credential gating is the API layer's job). ``known`` is the match as
    the actor knows it (player_view.known_match): the reach of a unit and the cities'
    defence come from it. Everything else concerns the actor's own things and the tiles
    beside them, which are in sight. Selection
    precedence and errors mirror legal_actions.compute_legal_actions_payload.
    """
    current = _current_player_id(snap)
    is_current = actor_id == current

    out: dict[str, Any] = {
        "match_id": str(snap["match_id"]),
        "revision": int(snap["revision"]),
        "schema_version": LEGAL_ACTIONS_SCHEMA_VERSION,
        "actor_id": actor_id,
        "is_current_player": is_current,
        "selected_unit_id": selected_unit_id,
        "selected_city_id": selected_city_id,
        "selection_error": None,
        "actions": [],
    }

    if not is_current or match_lifecycle.match_result(snap) is not None:
        return out

    selection_error: str | None = None
    actions: list[dict[str, Any]] = []

    if selected_unit_id is not None:
        unit = _unit_by_id(snap, selected_unit_id)
        if unit is None:
            selection_error = "unknown_unit"
        elif int(unit["owner_id"]) != actor_id:
            selection_error = "selection_not_owned"
        else:
            # Deterministic ordering: attacks, found_city, escort, then moves.
            attacks = _attack_actions_for_unit(snap, world_map, actor_id, unit)
            actions.extend(attacks)
            actions.extend(_found_city_action_if_legal(snap, actor_id, unit))
            actions.extend(_set_escort_actions_for_unit(snap, actor_id, unit))
            actions.extend(_move_actions_for_unit(snap, known, world_map, actor_id, unit))
            out["unit_combat"] = _unit_combat_payload(unit)
            out["reachable_tiles"] = [
                list(t) for t in world_actions.reachable_tiles(world_map, known, int(unit["id"]))
            ]
            out["attack_strengths"] = _attack_strengths_payload(snap, world_map, unit, attacks)

    if selected_city_id is not None and selection_error is None:
        city = world_actions.city_by_id(snap, int(selected_city_id))
        if city is None:
            selection_error = "unknown_city"
        elif int(city["owner_id"]) != actor_id:
            selection_error = "selection_not_owned_city"
        else:
            actions.extend(
                _set_city_production_actions_for_city(
                    snap, actor_id, int(selected_city_id)
                )
            )
            out["city_economy"] = _city_economy_payload(snap, world_map, city)

    if selection_error is not None:
        out["selection_error"] = selection_error
        out["actions"] = []
        return out

    if selected_unit_id is not None or selected_city_id is not None:
        out["actions"] = actions
        return out

    # Actor summary: submit-ready end_turn + per-unit action counts
    # (every selected-unit row) and city summaries (production rows).
    out["actions"] = [_end_turn_action(actor_id)]
    out["research_actions"] = _set_current_research_actions(snap, actor_id)
    out["research_per_turn"] = world_actions.research_per_turn(snap, actor_id)
    out["city_combat"] = _city_combat_payload(known)
    unit_summaries: list[dict[str, int]] = []
    for u in snap.get("units", []):
        if int(u["owner_id"]) != actor_id:
            continue
        unit_summaries.append(
            {
                "unit_id": int(u["id"]),
                "legal_action_count": _unit_action_count(snap, known, world_map, actor_id, u),
            }
        )
    out["unit_summaries"] = unit_summaries
    city_summaries: list[dict[str, int]] = []
    for c in snap.get("cities", []):
        if int(c["owner_id"]) != actor_id:
            continue
        city_summaries.append(
            {
                "city_id": int(c["id"]),
                "legal_action_count": _city_action_count(snap, actor_id, int(c["id"])),
            }
        )
    out["city_summaries"] = city_summaries
    return out
