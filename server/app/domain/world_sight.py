"""What can be seen from where on a WorldMap: the ONE sight rule.

Pure. Two tiles see each other along the straight line between their centres, one
level above the ground at both ends. A tile between them blocks when it is higher than
that line; touching it is free. Where the line runs along the edge between two tiles
one free side is enough, and if one of them is missing the other decides.

On top of that, land on a cliff that rises above the viewer is not seen from below:
so a plateau hides its top, while from the top one sees down. Units and forest never
block (docs/MOVEMENT_RULES.md, "Sight and memory").
"""

from __future__ import annotations

from collections.abc import Iterable

from app.domain.hex_coord import HexCoord
from app.domain.world_map import EDGE_CLIFF, TileCoord, WorldMap

UNIT_SIGHT = 2
CITY_SIGHT_BEYOND_LAND = 1


def distance(a: TileCoord, b: TileCoord) -> int:
    return HexCoord.axial_distance(HexCoord(*a), HexCoord(*b))


def _passed(a: TileCoord, b: TileCoord, i: int, n: int) -> list[TileCoord]:
    """The tile the line from a to b passes at step i of n, or the two whose shared
    edge it follows. Whole numbers only, in n-ths of a tile."""
    q, r = a[0] * (n - i) + b[0] * i, a[1] * (n - i) + b[1] * i
    near: dict[TileCoord, int] = {}
    for dq in (0, 1):
        for dr in (0, 1):
            tile = (q // n + dq, r // n + dr)
            x, y = q - tile[0] * n, r - tile[1] * n
            near[tile] = x * x + x * y + y * y
    least = min(near.values())
    return sorted(t for t, d in near.items() if d == least)


def _climbs_cliff(world_map: WorldMap, a: TileCoord, b: TileCoord) -> bool:
    return (
        world_map.tile_elevation(*b) > world_map.tile_elevation(*a)
        and world_map.has_edge_between(a, b)
        and world_map.edge_between(a, b).transition == EDGE_CLIFF
    )


def sees(world_map: WorldMap, viewer: TileCoord, target: TileCoord) -> bool:
    """Whether the target's land can be seen from the viewer's tile, whatever the
    distance. Both tiles must exist."""
    n = distance(viewer, target)
    if n == 0:
        return True
    eye, end = world_map.tile_elevation(*viewer), world_map.tile_elevation(*target)
    # Every free way along the line. A way is over at a cliff that rises above the
    # viewer when it leads to higher land.
    ways = [viewer]
    for i in range(1, n + 1):
        tiles = [t for t in _passed(viewer, target, i, n) if world_map.has_tile_coord(t)]
        if not tiles:
            ways = []  # nothing there to block; what is behind starts afresh
            continue
        reached = []
        for tile in tiles:
            height = world_map.tile_elevation(*tile)
            if i < n and n * (height - 1) > (n - i) * eye + i * end:
                continue
            if end > eye and height > eye and ways and all(
                _climbs_cliff(world_map, way, tile) for way in ways
            ):
                continue
            reached.append(tile)
        if not reached:
            return False
        ways = reached
    return True


def tiles_in_sight(world_map: WorldMap, viewer: TileCoord, steps: int) -> set[TileCoord]:
    out = set()
    for dq in range(-steps, steps + 1):
        for dr in range(max(-steps, -dq - steps), min(steps, steps - dq) + 1):
            tile = (viewer[0] + dq, viewer[1] + dr)
            if world_map.has_tile_coord(tile) and sees(world_map, viewer, tile):
                out.add(tile)
    return out


def visible_tiles(
    world_map: WorldMap, units: Iterable[TileCoord], city_lands: Iterable[Iterable[TileCoord]],
    further: int = 0,
) -> set[TileCoord]:
    """What a player sees now: two steps from every unit, and every city's own land
    with one step beyond it. `further` steps more by the same rule: with one, the edge
    of the mist, where things are glimpsed, is added."""
    out: set[TileCoord] = set()
    for at in units:
        out |= tiles_in_sight(world_map, at, UNIT_SIGHT + further)
    for land in city_lands:
        for tile in land:
            out |= tiles_in_sight(world_map, tile, CITY_SIGHT_BEYOND_LAND + further)
    return out
