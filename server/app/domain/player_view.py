"""A world match as ONE player may know it: everything the server hands out about a
running match goes through here (docs/MOVEMENT_RULES.md, "Sight and memory").

Nothing in a view tells that something is hidden, or that a memory is old beyond the
mark on a remembered city. A finished match is open to both players.
"""

from __future__ import annotations

from typing import Any

from app.domain import match_lifecycle, player_knowledge, world_actions
from app.domain.world_map import TileCoord, WorldMap

# What anyone who sees a foreign city can tell. New city fields stay private until
# they are added here.
PUBLIC_CITY_FIELDS = ("id", "owner_id", "name", "position", "building_ids", "current_hp")
# Counters that would tell how much the other player has built.
PRIVATE_MATCH_FIELDS = ("next_unit_id", "next_city_id")
# Event kinds both players learn of whoever caused them.
SHARED_EVENTS = (
    "match_started", match_lifecycle.MATCH_FINISHED_ACTION_TYPE,
    world_actions.END_TURN_ACTION_TYPE, world_actions.GIVE_UP_ACTION_TYPE,
)


def _tile(value: Any) -> TileCoord:
    return (int(value[0]), int(value[1]))


def known_match(snap: dict[str, Any], world_map: WorldMap, player_id: int) -> dict[str, Any]:
    """The match with only the units and cities this player knows of, for the server's
    own use: an own or seen city has all its fields, a city out of sight is a
    ``remembered`` row as last seen."""
    visible = player_knowledge.visible_to(snap, world_map, player_id)
    row = player_knowledge.current_row(snap, world_map, player_id)
    remembered = {_tile(f["tile"]): f for f in row["last_seen"]}
    lands: dict[int, list[list[int]]] = {}
    for fact in row["last_seen"]:
        lands.setdefault(int(fact["city_id"]), []).append(list(fact["tile"]))

    cities = []
    for city in snap.get("cities", []):
        if int(city["owner_id"]) == player_id:
            cities.append(city)
        elif _tile(city["position"]) in visible:
            cities.append({
                **city,
                "building_ids": world_actions.city_building_ids(snap, city),
                "current_hp": world_actions.city_hp(city),
                "owned_tiles": lands.get(int(city["id"]), []),
            })
    for tile, fact in remembered.items():
        if "name" in fact.get("city", {}) and tile not in visible:
            cities.append({
                "id": int(fact["city_id"]), "owner_id": int(fact["owner_id"]),
                "position": list(tile), **fact["city"],
                "owned_tiles": lands[int(fact["city_id"])], "remembered": True,
            })
    return {
        **snap,
        "units": [
            u for u in snap.get("units", [])
            if int(u["owner_id"]) == player_id or _tile(u["position"]) in visible
        ],
        "cities": sorted(cities, key=lambda c: int(c["id"])),
    }


def _glimpses(
    snap: dict[str, Any], world_map: WorldMap, player_id: int, row: dict[str, Any]
) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    """Units and cities at the edge of the mist. Units only while someone of the player's
    is in reach now; a city as last glimpsed. Rows of their own kind: who stands there
    and how it looks, and nothing that could be aimed at."""
    glimpsed = {_tile(t) for t in row["glimpsed"]}
    now = player_knowledge.visible_to(snap, world_map, player_id, 1) & glimpsed
    units = [
        {**{k: u[k] for k in ("id", "owner_id", "type_id", "position")}, "glimpsed": True}
        for u in snap.get("units", []) if _tile(u["position"]) in now
    ]
    cities = [
        {
            "id": int(f["city_id"]), "owner_id": int(f["owner_id"]), "position": list(f["tile"]),
            "building_ids": f["city"]["building_ids"], "glimpsed": True,
            "owned_tiles": [
                list(o["tile"]) for o in row["last_seen"] if o["city_id"] == f["city_id"]
            ],
        }
        for f in row["last_seen"] if "city" in f and _tile(f["tile"]) in glimpsed
    ]
    return units, cities


def served(snap: dict[str, Any], world_map: WorldMap, player_id: int) -> dict[str, Any]:
    """What is sent to the player."""
    if match_lifecycle.match_result(snap) is not None:
        return snap
    known = known_match(snap, world_map, player_id)
    out = {k: v for k, v in known.items() if k not in PRIVATE_MATCH_FIELDS}
    out["cities"] = [
        c if int(c["owner_id"]) == player_id
        else {k: c[k] for k in (*PUBLIC_CITY_FIELDS, "owned_tiles", "remembered") if k in c}
        for c in known["cities"]
    ]
    row = player_knowledge.current_row(snap, world_map, player_id)
    units, cities = _glimpses(snap, world_map, player_id, row)
    out["units"] = sorted([*out["units"], *units], key=lambda u: int(u["id"]))
    out["cities"] = sorted([*out["cities"], *cities], key=lambda c: int(c["id"]))
    # What is in sight now is worked out for each answer, not stored.
    in_sight = player_knowledge.visible_to(snap, world_map, player_id)
    out[player_knowledge.KEY] = [{**row, "in_sight": [list(t) for t in sorted(in_sight)]}]
    if "progress_state" in snap:
        out["progress_state"] = {
            **snap["progress_state"],
            "by_owner": [
                r for r in snap["progress_state"]["by_owner"] if int(r["owner_id"]) == player_id
            ],
        }
    return out


def served_events(events: list[dict[str, Any]], player_id: int) -> list[dict[str, Any]]:
    """The player's own events and the shared ones. Their numbers keep their gaps."""
    return [
        e for e in events
        if e.get("action_type") in SHARED_EVENTS
        or player_id in (e.get("actor_id"), e.get("owner_id"), e.get("previous_owner_id"))
    ]
