"""What each player of a world match has seen, as they last saw it.

Stored in the match as ``knowledge``, one row per player:

    {"player_id": 0, "seen": [[q, r], ...], "last_seen": [{"tile": [q, r], ...}, ...]}

``seen`` is every tile ever seen. ``last_seen`` has the changeable facts of those tiles
(tile_facts) as they were when the player last saw them; a seen tile without a row had
none. Out of sight nothing is updated, so a player learns of a change only by seeing
the tile again. A player's own land is always in sight and therefore up to date.

Units are not remembered: they move, and are known only while they are seen.
"""

from __future__ import annotations

from typing import Any

from app.domain import world_actions, world_sight
from app.domain.world_map import TileCoord, WorldMap

KEY = "knowledge"


def _tile(value: Any) -> TileCoord:
    return (int(value[0]), int(value[1]))


def tile_facts(snap: dict[str, Any]) -> dict[TileCoord, dict[str, Any]]:
    """Everything about tiles that can change during a match, units apart. The ONE list:
    a changeable thing added here (felled forest, an improvement) is remembered for
    every player like the rest. What the map file fixes is not repeated."""
    facts: dict[TileCoord, dict[str, Any]] = {}
    for city in snap.get("cities", []):
        centre = _tile(city["position"])
        for land in {centre, *(_tile(t) for t in city.get("owned_tiles", []))}:
            facts[land] = {"owner_id": int(city["owner_id"]), "city_id": int(city["id"])}
        facts[centre]["city"] = {
            "name": str(city["name"]),
            "building_ids": list(world_actions.city_building_ids(snap, city)),
            "current_hp": world_actions.city_hp(city),
        }
    return facts


def visible_to(snap: dict[str, Any], world_map: WorldMap, player_id: int) -> set[TileCoord]:
    cities = [c for c in snap.get("cities", []) if int(c["owner_id"]) == player_id]
    return world_sight.visible_tiles(
        world_map,
        {_tile(u["position"]) for u in snap.get("units", []) if int(u["owner_id"]) == player_id},
        [{_tile(c["position"]), *(_tile(t) for t in c.get("owned_tiles", []))} for c in cities],
    )


def _row(player_id: int, seen: set[TileCoord], last: dict[TileCoord, dict[str, Any]]) -> dict[str, Any]:
    return {
        "player_id": player_id,
        "seen": [list(t) for t in sorted(seen)],
        "last_seen": [{"tile": list(t), **last[t]} for t in sorted(last)],
    }


def row_of(snap: dict[str, Any], player_id: int) -> dict[str, Any]:
    """The player's row of a snapshot that has knowledge."""
    return next(row for row in snap[KEY] if int(row["player_id"]) == player_id)


def _noticed(
    row: dict[str, Any] | None, player_id: int, visible: set[TileCoord], facts: dict[TileCoord, Any]
) -> dict[str, Any]:
    seen: set[TileCoord] = set()
    last: dict[TileCoord, dict[str, Any]] = {}
    if row is not None:
        seen = {_tile(t) for t in row["seen"]}
        last = {
            _tile(f["tile"]): {k: v for k, v in f.items() if k != "tile"} for f in row["last_seen"]
        }
    for tile in visible:
        if tile in facts:
            last[tile] = facts[tile]
        else:
            last.pop(tile, None)
    return _row(player_id, seen | visible, last)


def with_knowledge(snap: dict[str, Any], world_map: WorldMap) -> dict[str, Any]:
    """The snapshot with every player's knowledge. A match saved before it existed
    starts from what the players see now; otherwise nothing changes."""
    if KEY in snap:
        return snap
    facts = tile_facts(snap)
    return {
        **snap,
        KEY: [
            _noticed(None, int(p), visible_to(snap, world_map, int(p)), facts)
            for p in snap["turn_state"]["players"]
        ],
    }


def current_row(snap: dict[str, Any], world_map: WorldMap, player_id: int) -> dict[str, Any]:
    """The player's row with all that is in sight right now as it is."""
    return _noticed(
        row_of(snap, player_id), player_id, visible_to(snap, world_map, player_id), tile_facts(snap)
    )


def after_action(
    before: dict[str, Any], after: dict[str, Any], world_map: WorldMap
) -> dict[str, Any]:
    """`after` with what the players noticed of the action. What a player could see
    just before or just after counts, so that a unit that falls or leaves still saw
    what it took part in."""
    facts = tile_facts(after)
    known = {int(row["player_id"]): row for row in with_knowledge(before, world_map)[KEY]}
    return {
        **after,
        KEY: [
            _noticed(
                known.get(int(p)), int(p),
                visible_to(before, world_map, int(p)) | visible_to(after, world_map, int(p)),
                facts,
            )
            for p in after["turn_state"]["players"]
        ],
    }
