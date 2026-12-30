"""Canonical city-territory rules: the ONE gameplay implementation.

Map-neutral pure module, like city_founding_rules: callers pass plain facts
(``connected(a, b)`` = the logical map has a CONTINUOUS edge between two
adjacent tiles, ``taken`` = tiles another city owns) and store the result.
Never rendered slope or sampled height.

A city may own a tile only when BOTH hold:

1. the geometric hex distance from the centre is at most the radius, counted
   as the crow flies without regard to obstacles;
2. a chain of the city's OWN tiles joins it to the centre over continuous
   edges. The chain may be longer than the radius (around a cliff), but every
   tile on it obeys rule 1.

A tile belongs to at most one city and every city owns its centre. A city is
founded with radius START_RADIUS. MAX_RADIUS is the limit for later expansion,
which does not exist yet: nothing hands out tiles beyond the start radius.
"""

from __future__ import annotations

from collections.abc import Callable, Collection, Iterable

from app.domain.hex_coord import DIRECTIONS

Tile = tuple[int, int]

START_RADIUS = 1
MAX_RADIUS = 3


def hex_distance(a: Tile, b: Tile) -> int:
    dq, dr = a[0] - b[0], a[1] - b[1]
    return max(abs(dq), abs(dr), abs(dq + dr))


def reachable_tiles(
    center: Tile,
    radius: int,
    connected: Callable[[Tile, Tile], bool],
    taken: Collection[Tile] = (),
) -> list[Tile]:
    """Every tile a city at ``center`` could own within ``radius``: centre
    first, then breadth-first in canonical DIRECTIONS order."""
    out = [center]
    seen = {center}
    for tile in out:  # grows while iterating: breadth-first
        for dq, dr in DIRECTIONS:
            nxt = (tile[0] + dq, tile[1] + dr)
            if nxt in seen or nxt in taken or hex_distance(center, nxt) > radius:
                continue
            if connected(tile, nxt):
                seen.add(nxt)
                out.append(nxt)
    return out


def starting_tiles(
    center: Tile,
    connected: Callable[[Tile, Tile], bool],
    taken: Collection[Tile] = (),
) -> list[Tile]:
    return reachable_tiles(center, START_RADIUS, connected, taken)


def is_valid_territory(
    center: Tile, tiles: Collection[Tile], connected: Callable[[Tile, Tile], bool]
) -> bool:
    """Both ownership conditions for a whole territory, at MAX_RADIUS."""
    owned = set(tiles)
    return center in owned and owned == set(
        reachable_tiles(
            center, MAX_RADIUS, lambda a, b: b in owned and connected(a, b)
        )
    )


def fill_missing(
    cities: Iterable[tuple[int, Tile, list[Tile] | None]],
    connected: Callable[[Tile, Tile], bool],
) -> dict[int, list[Tile]]:
    """Start territory for cities saved before territory existed (``None``).

    Deterministic: stored territory and every centre are reserved first, then
    the missing ones are derived in founding order (city id).
    """
    rows = sorted(cities)
    taken = {center for _, center, _ in rows}
    for _, _, tiles in rows:
        taken.update(tiles or ())
    out: dict[int, list[Tile]] = {}
    for city_id, center, tiles in rows:
        if tiles is None:
            out[city_id] = starting_tiles(center, connected, taken)
            taken.update(out[city_id])
    return out
