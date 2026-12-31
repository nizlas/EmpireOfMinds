"""Tile occupancy: the ONE rule for which units may stand on the same tile.

Pure and map-neutral. A tile has one military slot and one civilian slot (civilian
and support units), and everybody on it belongs to one player. Movement, delivery
of new units and taking a tile in combat all ask here.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Iterable

from app.domain.content import unit_definitions


@dataclass(frozen=True)
class Occupant:
    owner_id: int
    type_id: str


def has_room(unit: Occupant, present: Iterable[Occupant]) -> bool:
    """May ``unit`` stand on a tile where ``present`` already are?"""
    slot = unit_definitions.tile_slot(unit.type_id)
    return all(
        o.owner_id == unit.owner_id and unit_definitions.tile_slot(o.type_id) != slot
        for o in present
    )
