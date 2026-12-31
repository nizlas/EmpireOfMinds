"""Movement points: the ONE rule for what a step and an attack cost.

Pure and map-neutral. A unit's budget is its type's max_movement. It is filled
when the owner's turn begins; a new unit starts full. Every legal step costs the
same whatever the ground. An attack needs at least one point left and uses up
all of them. Founding a city needs none.
"""

from __future__ import annotations

from app.domain.content import unit_definitions

STEP_COST = 1
ATTACK_MINIMUM = 1
AFTER_ATTACK = 0


def full(type_id: str) -> int:
    return unit_definitions.max_movement_for_type(type_id)


def can_step(remaining: int) -> bool:
    return remaining >= STEP_COST


def after_step(remaining: int) -> int:
    return remaining - STEP_COST


def can_attack(remaining: int) -> bool:
    return remaining >= ATTACK_MINIMUM
