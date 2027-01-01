"""What each player of a world match has seen, as they last saw it.

Stored in the match as ``knowledge``, one row per player:

    {"player_id": 0, "seen": [[q, r], ...], "last_seen": [{"tile": [q, r], ...}, ...],
     "glimpsed": [[q, r], ...], "border_beyond": [{"tile": [q, r], "owner_id": 1 or null}, ...]}

``seen`` is every tile ever seen. ``last_seen`` has the changeable facts of those tiles
(tile_facts) as they were when the player last saw them; a seen tile without a row had
none. Out of sight nothing is updated, so a player learns of a change only by seeing
the tile again. A player's own land is always in sight and therefore up to date.

``glimpsed`` are the tiles at the edge of the mist: never seen, but once one step beyond
what was in sight. Their facts are in ``last_seen`` as last glimpsed, of a city only how
it looks. They are updated only while the player has someone in reach of them.

``border_beyond`` is how the border of a foreign realm runs on from the part that has been
seen or glimpsed, into land never seen: whose each tile there is, or null for not that realm's. It
says nothing else of the tile, and is as last seen like the rest.

Units are not remembered: they move, and are known only while they are seen or glimpsed.
"""

from __future__ import annotations

from typing import Any

from app.domain import world_actions, world_sight
from app.domain.hex_coord import DIRECTIONS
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


def visible_to(
    snap: dict[str, Any], world_map: WorldMap, player_id: int, further: int = 0
) -> set[TileCoord]:
    cities = [c for c in snap.get("cities", []) if int(c["owner_id"]) == player_id]
    return world_sight.visible_tiles(
        world_map,
        {_tile(u["position"]) for u in snap.get("units", []) if int(u["owner_id"]) == player_id},
        [{_tile(c["position"]), *(_tile(t) for t in c.get("owned_tiles", []))} for c in cities],
        further,
    )


def _beside(tiles: set[TileCoord], world_map: WorldMap) -> set[TileCoord]:
    return {
        (q + dq, r + dr) for q, r in tiles for dq, dr in DIRECTIONS
        if world_map.has_tile_coord((q + dq, r + dr))
    }


def border_beyond(
    world_map: WorldMap, player_id: int, visible: set[TileCoord], seen: set[TileCoord],
    facts: dict[TileCoord, dict[str, Any]],
) -> dict[TileCoord, int | None]:
    """The true border of every foreign realm in sight, on into the unseen: along the
    seen land as far as it follows it, and then one tile deeper, to where the mist is
    dense. Whose the unseen tiles on both sides of it are."""
    out: dict[TileCoord, int | None] = {}
    owner_of = {tile: fact["owner_id"] for tile, fact in facts.items() if "owner_id" in fact}
    at_the_edge = _beside(seen, world_map)
    for owner in {owner_of[t] for t in visible if t in owner_of} - {player_id}:
        realm = {t for t, o in owner_of.items() if o == owner}
        part = realm & visible
        while True:
            more = (_beside(part, world_map) & realm & at_the_edge) - part
            if not more:
                break
            part |= more
        part |= _beside(part, world_map) & realm
        for tile in (part | _beside(part, world_map)) - seen:
            if tile in realm or tile not in out:
                out[tile] = owner if tile in realm else None
    return out


def _row(
    player_id: int, seen: set[TileCoord], last: dict[TileCoord, dict[str, Any]],
    glimpsed: set[TileCoord], beyond: dict[TileCoord, int | None],
) -> dict[str, Any]:
    return {
        "player_id": player_id,
        "seen": [list(t) for t in sorted(seen)],
        "last_seen": [{"tile": list(t), **last[t]} for t in sorted(last)],
        "glimpsed": [list(t) for t in sorted(glimpsed)],
        "border_beyond": [{"tile": list(t), "owner_id": beyond[t]} for t in sorted(beyond)],
    }


def row_of(snap: dict[str, Any], player_id: int) -> dict[str, Any]:
    """The player's row of a snapshot that has knowledge."""
    return next(row for row in snap[KEY] if int(row["player_id"]) == player_id)


def _glimpse(fact: dict[str, Any]) -> dict[str, Any]:
    """What can be made out at the edge of the mist: of a city how it looks, without
    its name and strength."""
    if "city" not in fact:
        return fact
    return {**fact, "city": {"building_ids": fact["city"]["building_ids"]}}


def _edge_of(seen: set[TileCoord], world_map: WorldMap) -> set[TileCoord]:
    """For memories from before glimpses: the unseen land beside the seen, without what
    stands on a cliff above it."""
    return {
        t for t in _beside(seen, world_map) - seen
        if all(world_sight.sees(world_map, s, t) for s in _beside({t}, world_map) & seen)
    }


def _noticed(
    row: dict[str, Any] | None, player_id: int, looks: list[dict[str, Any]],
    facts: dict[TileCoord, Any], world_map: WorldMap,
) -> dict[str, Any]:
    """The row after the player has looked around in each of `looks`, where everything
    is as `facts` says."""
    visible = set().union(*(visible_to(s, world_map, player_id) for s in looks))
    reach = set().union(*(visible_to(s, world_map, player_id, 1) for s in looks))
    seen: set[TileCoord] = set()
    last: dict[TileCoord, dict[str, Any]] = {}
    beyond: dict[TileCoord, int | None] = {}
    glimpsed: set[TileCoord] = set()
    if row is not None:
        seen = {_tile(t) for t in row["seen"]}
        last = {
            _tile(f["tile"]): {k: v for k, v in f.items() if k != "tile"} for f in row["last_seen"]
        }
        beyond = {_tile(b["tile"]): b["owner_id"] for b in row.get("border_beyond", [])}
        glimpsed = (
            {_tile(t) for t in row["glimpsed"]} if "glimpsed" in row else _edge_of(seen, world_map)
        )
    seen |= visible
    edge = reach - seen
    for tile in visible | edge:
        if tile in facts:
            last[tile] = facts[tile] if tile in visible else _glimpse(facts[tile])
        else:
            last.pop(tile, None)
    glimpsed = (glimpsed | edge) - seen
    known = seen | glimpsed
    beyond.update(border_beyond(world_map, player_id, visible | edge, known, facts))
    beyond = {t: o for t, o in beyond.items() if t not in known}
    return _row(player_id, seen, last, glimpsed, beyond)


def with_knowledge(snap: dict[str, Any], world_map: WorldMap) -> dict[str, Any]:
    """The snapshot with every player's knowledge. A match saved before it existed
    starts from what the players see now; otherwise nothing changes."""
    if KEY in snap:
        return snap
    facts = tile_facts(snap)
    return {
        **snap,
        KEY: [
            _noticed(None, int(p), [snap], facts, world_map)
            for p in snap["turn_state"]["players"]
        ],
    }


def current_row(snap: dict[str, Any], world_map: WorldMap, player_id: int) -> dict[str, Any]:
    """The player's row with all that is in sight right now as it is."""
    return _noticed(
        row_of(snap, player_id), player_id, [snap], tile_facts(snap), world_map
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
            _noticed(known.get(int(p)), int(p), [before, after], facts, world_map)
            for p in after["turn_state"]["players"]
        ],
    }
