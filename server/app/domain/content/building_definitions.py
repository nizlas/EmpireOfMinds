"""Immutable city building yields. Parity: game/domain/content/building_definitions.gd.

Only buildings with an effect on the server are listed. Values are MVP
placeholders, not final balance.
"""

from __future__ import annotations

BUILDING_ID_PALACE = "palace"
BUILDING_ID_HEARTH = "hearth"
BUILDING_ID_POTTERY_WORKSHOP = "pottery_workshop"
BUILDING_ID_STORAGE_HALL = "storage_hall"
BUILDING_ID_ARCHIVE_HUT = "archive_hut"

_YIELDS: dict[str, dict[str, int]] = {
    BUILDING_ID_PALACE: {"food": 0, "production": 0, "science": 1, "coin": 1},
    BUILDING_ID_HEARTH: {"food": 0, "production": 1, "science": 0, "coin": 0},
    BUILDING_ID_POTTERY_WORKSHOP: {"food": 1, "production": 0, "science": 0, "coin": 0},
    BUILDING_ID_STORAGE_HALL: {"food": 1, "production": 0, "science": 0, "coin": 0},
    BUILDING_ID_ARCHIVE_HUT: {"food": 0, "production": 0, "science": 2, "coin": 0},
}


def yield_effects(building_id: str) -> dict[str, int]:
    return dict(_YIELDS.get(building_id, {"food": 0, "production": 0, "science": 0, "coin": 0}))


def total_yield(building_ids: list[str] | tuple[str, ...], key: str) -> int:
    return sum(yield_effects(b).get(key, 0) for b in building_ids)
