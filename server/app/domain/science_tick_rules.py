"""Per-turn science accumulation. Parity: science_tick.gd apply_for_player only."""

from __future__ import annotations

from typing import Any

from app.domain.city_yields import science_for_player
from app.domain.progress_state import ProgressState
from app.domain.research_rules import accrue_research
from app.domain.scenario import Scenario
from app.domain import science_availability

SCHEMA_VERSION = 1


def _resolve_tick_target(ps: ProgressState, owner_id: int) -> str:
    cur = ps.current_research_for(owner_id)
    if cur != "" and science_availability.is_available(ps, owner_id, cur):
        return cur
    avail = science_availability.available_for(ps, owner_id)
    if not avail:
        return ""
    return str(avail[0])


def apply_science_tick_for_player(
    progress_state: ProgressState | None,
    scenario: Scenario | None,
    owner_id: int,
) -> tuple[ProgressState | None, list[dict[str, Any]]]:
    if progress_state is None or scenario is None:
        return progress_state, []
    target_id = _resolve_tick_target(progress_state, owner_id)
    if target_id == "":
        no_ev: dict[str, Any] = {
            "schema_version": SCHEMA_VERSION,
            "action_type": "science_no_target",
            "source": "engine",
            "result": "accepted",
            "actor_id": owner_id,
        }
        return progress_state, [no_ev]
    delta = science_for_player(scenario, owner_id)
    if delta == 0:
        return progress_state, []
    return accrue_research(progress_state, owner_id, delta, target_id)
