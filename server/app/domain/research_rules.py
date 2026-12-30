"""Canonical research rules, independent of map, transport and storage.

Shared by the active WorldMap path (world_actions.py) and the deprecated
Scenario path (science_tick_rules.py): ONE accrual/completion rule. The paths
differ only in policy: WorldMap accrues nothing without an active choice, the
Scenario path auto-targets.

``researchable_ids`` is the caller's explicit list of techs that have a working
effect on its path. It is a slice limit, not a change to the tech design.
"""

from __future__ import annotations

from typing import Any, Collection

from app.domain import science_availability
from app.domain.content import progress_definitions as pd
from app.domain.progress_state import ProgressState
from app.domain.progress_unlock_resolver import complete_progress

SCHEMA_VERSION = 1


def _fail(reason: str) -> dict[str, Any]:
    return {"ok": False, "reason": reason}


def validate_set_current_research(
    *,
    actor_id: int,
    current_player_id: int,
    progress_state: ProgressState,
    science_id: str,
    researchable_ids: Collection[str],
) -> dict[str, Any]:
    if actor_id != current_player_id:
        return _fail("not_current_player")
    if science_id not in researchable_ids:
        known = pd.has(science_id) and pd.is_science(science_id)
        return _fail("research_not_available_yet" if known else "unknown_science")
    if progress_state.has_completed_progress(actor_id, science_id):
        return _fail("already_completed")
    if not science_availability.is_available(progress_state, actor_id, science_id):
        return _fail("prerequisites_not_met")
    if progress_state.current_research_for(actor_id) == science_id:
        return _fail("research_already_set")
    return {"ok": True, "reason": ""}


def accrue_research(
    ps: ProgressState,
    owner_id: int,
    delta: int,
    target_progress_id: str,
) -> tuple[ProgressState, list[dict[str, Any]]]:
    """Adds ``delta`` to one tech and completes it when its cost is reached.
    Returns the new state plus unstamped engine events."""
    if delta == 0:
        return ps, []
    if ps.has_completed_progress(owner_id, target_progress_id):
        return ps, []
    target_cost = pd.cost(target_progress_id)
    new_total = ps.science_progress_for(owner_id, target_progress_id) + delta
    next_ps = ps.with_science_progress_added(owner_id, target_progress_id, delta)
    event: dict[str, Any] = {
        "schema_version": SCHEMA_VERSION,
        "action_type": "science_progress",
        "source": "engine",
        "result": "accepted",
        "actor_id": owner_id,
        "progress_id": target_progress_id,
        "delta": delta,
        "total": new_total,
        "cost": target_cost,
    }
    if new_total < target_cost:
        return next_ps, [event]
    res = complete_progress(next_ps, owner_id, target_progress_id)
    if not bool(res["ok"]):
        return next_ps, [event]
    completed: dict[str, Any] = {
        "schema_version": SCHEMA_VERSION,
        "action_type": "science_completed",
        "source": "engine",
        "result": "accepted",
        "actor_id": owner_id,
        "progress_id": target_progress_id,
        "unlocked_targets": [dict(row) for row in res["unlocked_targets"]],
        "total": new_total,
        "cost": target_cost,
    }
    return res["progress_state"], [event, completed]
