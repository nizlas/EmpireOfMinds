"""Immutable city project definitions. Parity: game/domain/content/city_project_definitions.gd."""

from __future__ import annotations

import copy
from typing import Any

PROJECT_ID_NONE: str = "none"

_ORDERED_IDS: list[str] = [
    "produce_unit:warrior", "produce_unit:settler", "build:hearth",
    "build:pottery_workshop", "build:storage_hall", "build:archive_hut",
    "produce_unit:bronze_armed_warrior",
]

# Costs: provisional playtest values (owner, 2026-12-30).
_DEFINITIONS: dict[str, dict[str, Any]] = {
    "produce_unit:warrior": {
        "id": "produce_unit:warrior",
        "display_name": "Train Warrior",
        "project_type": "produce_unit",
        "produces_unit_type": "warrior",
        "cost": 6,
        "role": "basic_unit_training",
    },
    "produce_unit:settler": {
        "id": "produce_unit:settler",
        "display_name": "Train Settler",
        "project_type": "produce_unit",
        "produces_unit_type": "settler",
        "cost": 6,
        "role": "founder_unit_training",
    },
    "build:hearth": {
        "id": "build:hearth",
        "display_name": "Build Hearth",
        "project_type": "build_building",
        "produces_building_id": "hearth",
        "cost": 6,
        "role": "controlled_fire_building",
    },
    "build:pottery_workshop": {
        "id": "build:pottery_workshop",
        "display_name": "Build Pottery Workshop",
        "project_type": "build_building",
        "produces_building_id": "pottery_workshop",
        "cost": 6,
        "role": "pottery_craft_building",
    },
    "build:storage_hall": {
        "id": "build:storage_hall",
        "display_name": "Build Storage Hall",
        "project_type": "build_building",
        "produces_building_id": "storage_hall",
        "cost": 6,
        "role": "seasonal_calendars_building",
    },
    # Cost: provisional (owner, 2026-12-31).
    "build:archive_hut": {
        "id": "build:archive_hut",
        "display_name": "Build Archive Hut",
        "project_type": "build_building",
        "produces_building_id": "archive_hut",
        "cost": 12,
        "role": "glyphic_records_building",
    },
    "produce_unit:bronze_armed_warrior": {
        "id": "produce_unit:bronze_armed_warrior",
        "display_name": "Train Bronze-Armed Warrior",
        "project_type": "produce_unit",
        "produces_unit_type": "bronze_armed_warrior",
        "cost": 12,
        "role": "bronze_alloying_unit_training",
    },
}


def has(project_id: str) -> bool:
    return project_id in _DEFINITIONS


def ids() -> list[str]:
    return list(_ORDERED_IDS)


def get_definition(project_id: str) -> dict[str, Any] | None:
    if not has(project_id):
        return None
    return copy.deepcopy(_DEFINITIONS[project_id])


def project_type(project_id: str) -> str:
    if not has(project_id):
        return ""
    return str(_DEFINITIONS[project_id]["project_type"])


def cost(project_id: str) -> int:
    if not has(project_id):
        return 0
    return int(_DEFINITIONS[project_id]["cost"])


def produces_unit_type(project_id: str) -> str:
    if not has(project_id):
        return ""
    return str(_DEFINITIONS[project_id].get("produces_unit_type", ""))


def produces_building_id(project_id: str) -> str:
    if not has(project_id):
        return ""
    return str(_DEFINITIONS[project_id].get("produces_building_id", ""))


def unlock_target(project_id: str) -> tuple[str, str]:
    """The progress target that makes a project selectable: a building project
    needs its building unlocked, a unit project is itself the target."""
    building_id = produces_building_id(project_id)
    return ("building", building_id) if building_id else ("city_project", project_id)


def is_supported_project_id(project_id: str) -> bool:
    if project_id == PROJECT_ID_NONE:
        return False
    return has(project_id)
