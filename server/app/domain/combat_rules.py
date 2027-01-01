"""Deterministic combat resolution, shared by the WorldMap path and the deprecated
Scenario path.

Wounded units fight weaker: a living combatant loses 1 strength for every whole
tenth of its max HP that is gone (0-9), never below 1. Both sides' strengths are
fixed from their HP before the attack and hold for the whole exchange, the
retaliation included. The frozen local 2D game (game/domain/combat_rules.gd) has
no such deduction.

High ground (WorldMap path only): an attacker on a higher tile than its target
strikes with HEIGHT_BONUS more strength, whatever the difference. The bonus counts
for the attack alone: the attacker meets the blow in return without it, and a
defender never gets it.
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from typing import Any

from app.domain.content import unit_definitions
from app.domain.scenario import Scenario

BASE_DAMAGE = 30
STRENGTH_DIVISOR = 25.0
MIN_DAMAGE = 1
MAX_DAMAGE = 100
MIN_STRENGTH = 1
HEIGHT_BONUS = 5  # provisional (owner, 2027-01-01)


@dataclass(frozen=True)
class CombatStrength:
    """A combatant's strength and what it is made of."""

    base: int
    bonus: int
    wounded: int
    effective: int


def wounded_deduction(current_hp: int, max_hp: int) -> int:
    return 10 * (max_hp - current_hp) // max_hp


def combat_strength(
    base: int, current_hp: int, max_hp: int, bonus: int = 0
) -> CombatStrength | None:
    """None for a type without strength of its own: the floor makes no fighters."""
    if base <= 0:
        return None
    wounded = wounded_deduction(current_hp, max_hp)
    return CombatStrength(
        base=base,
        bonus=bonus,
        wounded=wounded,
        effective=max(MIN_STRENGTH, base + bonus - wounded),
    )


def height_bonus(attacker_elevation: int, target_elevation: int) -> int:
    return HEIGHT_BONUS if attacker_elevation > target_elevation else 0


def combat_strength_for_type(
    type_id: str, current_hp: int, bonus: int = 0
) -> CombatStrength | None:
    return combat_strength(
        unit_definitions.combat_strength_for_type(type_id),
        current_hp,
        unit_definitions.max_hp_for_type(type_id),
        bonus,
    )


def effective_strength(unit, _scenario: Scenario) -> int:
    if unit is None:
        return 0
    strength = combat_strength_for_type(str(unit.type_id), int(unit.current_hp))
    return strength.effective if strength is not None else 0


def damage_for_strengths(attacker_strength: int, defender_strength: int) -> int:
    diff = attacker_strength - defender_strength
    raw = float(BASE_DAMAGE) * math.exp(float(diff) / STRENGTH_DIVISOR)
    d = round(raw)
    return max(MIN_DAMAGE, min(MAX_DAMAGE, d))


def resolve_combat(
    attacker_strength: int,
    defender_strength: int,
    attacker_hp: int,
    defender_hp: int,
    attacker_defence: int | None = None,
) -> dict[str, Any]:
    """Pure Local Combat 0.1 core, shared by the legacy Scenario path and the
    N7g world path (single formula — never a drifting duplicate). Strengths are
    the effective ones before the attack; ``attacker_defence`` is the attacker's
    against the blow in return, when it differs from its attack. *_damage_taken is HP actually lost,
    never more than the unit had. Defender
    takes clamped exponential damage first, retaliation only if the defender
    survives, elimination at 0 HP."""
    def_dmg = damage_for_strengths(attacker_strength, defender_strength)
    def_hp_after = max(0, int(defender_hp) - def_dmg)
    atk_hp_after = int(attacker_hp)
    retaliated = False
    if def_hp_after > 0:
        atk_dmg = damage_for_strengths(
            defender_strength,
            attacker_strength if attacker_defence is None else attacker_defence,
        )
        atk_hp_after = max(0, int(attacker_hp) - atk_dmg)
        retaliated = True
    return {
        "attacker_strength": int(attacker_strength),
        "defender_strength": int(defender_strength),
        "attacker_damage_taken": int(attacker_hp) - atk_hp_after,
        "defender_damage_taken": int(defender_hp) - def_hp_after,
        "attacker_hp_before": int(attacker_hp),
        "defender_hp_before": int(defender_hp),
        "attacker_hp_after": atk_hp_after,
        "defender_hp_after": def_hp_after,
        "attacker_killed": atk_hp_after <= 0,
        "defender_killed": def_hp_after <= 0,
        "retaliated": retaliated,
    }


def resolve_attack(scenario: Scenario, action: dict[str, Any]) -> dict[str, Any]:
    """Assumes attack_unit.validate succeeded."""
    attacker = scenario.unit_by_id(int(action["attacker_id"]))
    defender = scenario.unit_by_id(int(action["defender_id"]))
    assert attacker is not None and defender is not None
    return {
        "attacker_id": int(attacker.id),
        "defender_id": int(defender.id),
        **resolve_combat(
            effective_strength(attacker, scenario),
            effective_strength(defender, scenario),
            int(attacker.current_hp),
            int(defender.current_hp),
        ),
    }
