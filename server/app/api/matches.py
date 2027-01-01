"""HTTP API: Cloud 0.1 matches and actions."""

from __future__ import annotations

import threading
from datetime import datetime, timezone
from typing import Any

from fastapi import APIRouter, Body, Header, HTTPException, Query

from app.domain import legal_actions, match_lifecycle, match_state, player_knowledge, player_view, player_visibility, seats, snapshot, world_actions, world_legal_actions, world_match, world_scenario
from app.domain.actions import attack_unit, end_turn, found_city, move_unit, set_city_production
from app.domain.map_content_loader import MapContentError
from app.domain.combat_rules import resolve_attack
from app.domain.food_growth_rules import apply_food_growth_for_player
from app.domain.movement_rules import refresh_movement_for_owner
from app.domain.production_rules import apply_production_tick_for_player, deliver_pending_for_player
from app.domain.progress_state import ProgressState
from app.domain.science_tick_rules import apply_science_tick_for_player
from app.domain.state_hash import state_hash
from app.domain.turn_state import advance_turn_state
from app.storage import file_store

router = APIRouter(tags=["matches"])

SEAT_TOKEN_HEADER = "X-Empire-Seat-Token"

# Giving up is allowed in the opponent's turn, so both players can act at the same
# moment. Reading, ruling and writing is one step, or a stored result could be lost.
_world_action_lock = threading.Lock()


def _enforce_seat_token_for_actor(meta: dict[str, Any], actor_id: int, seat_token: str | None) -> None:
    """Seat gameplay token only — host token does not authorize staging seat actions (C14d-1)."""
    if not seat_token or not str(seat_token).strip():
        raise HTTPException(status_code=403, detail="missing_seat_token")
    token_actor = seats.seat_token_actor_id(meta, str(seat_token).strip())
    if token_actor is None:
        raise HTTPException(status_code=403, detail="invalid_seat_token")
    if int(token_actor) != int(actor_id):
        raise HTTPException(status_code=403, detail="seat_not_allowed")


def _raise_faction_ready_http(reason: str) -> None:
    if reason in ("match_not_in_staging", "faction_taken", "seat_not_claimed"):
        raise HTTPException(status_code=409, detail=reason)
    if reason == "seat_not_found":
        raise HTTPException(status_code=404, detail=reason)
    if reason in ("faction_unknown", "faction_required"):
        raise HTTPException(status_code=400, detail=reason)
    raise HTTPException(status_code=400, detail=reason)


def _reject(reason: str) -> dict[str, Any]:
    return {"accepted": False, "reason": reason, "index": -1}


def _map_end_turn_validate_reason(vr_reason: str) -> str:
    if vr_reason == "unsupported_schema_version":
        return "unsupported_schema_version"
    if vr_reason == "malformed_action":
        return "malformed_action"
    return "unknown_action_type"


def _map_move_validate_reason(vr_reason: str) -> str:
    # N8R: founding/production adapters return the canonical wire strings
    # directly (one rules implementation), so only the shared
    # wrong_action_type -> unknown_action_type envelope mapping remains.
    if vr_reason == "wrong_action_type":
        return "unknown_action_type"
    return vr_reason


def _map_attack_unit_validate_reason(vr_reason: str) -> str:
    if vr_reason == "wrong_action_type":
        return "unknown_action_type"
    if vr_reason == "scenario_null":
        return "malformed_action"
    return vr_reason


def _credential_gate(
    match_id: str,
    action: dict[str, Any],
    seat_token: str | None,
) -> dict[str, Any] | None:
    """Reject dict if seated match requires token; None if gate passes or match is legacy."""
    meta = file_store.read_meta(match_id)
    if meta is None:
        return None
    if not seat_token or not str(seat_token).strip():
        return _reject("missing_seat_token")
    allowed = seats.allowed_actor_ids(meta, str(seat_token).strip())
    if allowed is None:
        return _reject("invalid_seat_token")
    if "actor_id" not in action or not isinstance(action["actor_id"], int):
        return _reject("malformed_action")
    if int(action["actor_id"]) not in allowed:
        return _reject("seat_not_allowed")
    return None


def _match_status_gate(match_id: str) -> dict[str, Any] | None:
    """Reject gameplay actions while meta v2 match is staging (C14d-2). Legacy/no-meta stays permissive."""
    meta = file_store.read_meta(match_id)
    if meta is None:
        return None
    if seats.match_status(meta) == seats.STATUS_STAGING:
        return _reject("match_not_ongoing")
    return None


def _persist_match_started_event(match_id: str, snap: dict[str, Any], base_event: dict[str, Any]) -> None:
    log_index = len(file_store.read_events(match_id))
    row = {
        **base_event,
        "index": log_index,
        "revision": int(snap.get("revision", 0)),
    }
    file_store.append_event(match_id, row)


def _actor_gate(snap: dict[str, Any], action: dict[str, Any]) -> str | None:
    if "actor_id" not in action or not isinstance(action["actor_id"], int):
        return "malformed_action"
    if int(action["actor_id"]) != match_state.current_player_id(snap):
        return "not_current_player"
    return None


def _world_legal_actions_credential_gate(
    match_id: str,
    actor_id: int,
    seat_token: str | None,
) -> None:
    """N7b: world legal-actions requires authentication (HTTP 403) — the host
    token may query any player actor_id in the match; a seat token only its
    own actor_id. World matches FAIL CLOSED when meta.json is missing: no
    metadata means no credential can be verified (invalid_seat_token). There
    is deliberately NO status gate and NO current-player rejection here: an
    authenticated out-of-turn actor gets HTTP 200 with is_current_player
    false and empty actions. Legacy legal-actions stays token-free."""
    if not seat_token or not str(seat_token).strip():
        raise HTTPException(status_code=403, detail="missing_seat_token")
    meta = file_store.read_meta(match_id)
    if meta is None:
        raise HTTPException(status_code=403, detail="invalid_seat_token")
    allowed = seats.allowed_actor_ids(meta, str(seat_token).strip())
    if allowed is None:
        raise HTTPException(status_code=403, detail="invalid_seat_token")
    if int(actor_id) not in allowed:
        raise HTTPException(status_code=403, detail="seat_not_allowed")


def _resolve_world_map_or_500(snap: dict[str, Any]):
    """N7 fail-closed map resolution: canonical content must load and match
    the snapshot MapIdentity exactly before any world action mutates state."""
    try:
        return world_match.resolve_world_map_for_snapshot(snap)
    except world_match.WorldMapResolutionError as exc:
        raise HTTPException(status_code=500, detail=str(exc)) from exc


def _with_territory(snap: dict[str, Any]) -> dict[str, Any]:
    """World snapshot as served and acted on: a match saved before territory
    gets it derived here, stored with its next accepted action (a finished
    match is only read). Unavailable map content leaves the snapshot as it is;
    every path that needs the map still fails closed on its own."""
    if not world_actions.lacks_territory(snap):
        return snap
    try:
        return world_actions.with_territory(
            snap, world_match.resolve_world_map_for_snapshot(snap)
        )
    except world_match.WorldMapResolutionError:
        return snap


def _with_knowledge(snap: dict[str, Any]) -> dict[str, Any]:
    """The same for what the players have seen."""
    if player_knowledge.KEY in snap:
        return snap
    try:
        return player_knowledge.with_knowledge(
            snap, world_match.resolve_world_map_for_snapshot(snap)
        )
    except world_match.WorldMapResolutionError:
        return snap


def _as_served(snap: dict[str, Any], player_id: int) -> dict[str, Any]:
    """The match as this player may know it (player_view.py). Fails closed: without the
    map there is no telling what is hidden."""
    if match_lifecycle.match_result(snap) is not None:
        return snap
    return player_view.served(_with_knowledge(snap), _resolve_world_map_or_500(snap), player_id)


def _world_viewer(
    match_id: str, snap: dict[str, Any], actor_id: int | None, seat_token: str | None
) -> int:
    """Whose view of a running world match a request gets (403 without a credential).
    A seat token has its own player. The host token may ask for either, and without
    asking gets the player whose turn it is."""
    if actor_id is not None:
        _world_legal_actions_credential_gate(match_id, actor_id, seat_token)
        return actor_id
    current = snap["turn_state"]["players"][int(snap["turn_state"]["current_index"])]
    if not seat_token or not seat_token.strip():
        raise HTTPException(status_code=403, detail="missing_seat_token")
    meta = file_store.read_meta(match_id)
    allowed = None if meta is None else seats.allowed_actor_ids(meta, seat_token.strip())
    if not allowed:
        raise HTTPException(status_code=403, detail="invalid_seat_token")
    return allowed[0] if len(allowed) == 1 else int(current)


def _handle_world_move_unit(match_id: str, snap: dict[str, Any], action: dict[str, Any]) -> dict[str, Any]:
    """One step, or with ``path`` every step to ``to`` in one action. What the player
    knows decides whether the whole way may be tried; something out of sight in the way
    stops the unit before it, and the steps taken stand."""
    vr = world_actions.validate_move_unit_pre_map(snap, action)
    if not vr["ok"]:
        return _reject(str(vr["reason"]))

    world_map = _resolve_world_map_or_500(snap)

    if len(action.get("path", [])) > 1:
        _, reason = world_actions.walk(world_map, _known_to_actor(snap, action), action)
        if reason:
            return _reject(reason)
    taken, reason = world_actions.walk(world_map, snap, action)
    if not taken:
        return _reject(reason)

    # Every tile passed shows the player what is seen from there.
    before = snap
    for passed in taken[:-1]:
        before = player_knowledge.after_action(before, passed, world_map)
    new_snap = {**taken[-1], "revision": int(snap["revision"]) + 1}
    end = world_actions.unit_by_id(new_snap, int(action["unit_id"]))["position"]
    event = {
        **_world_event_head(match_id, new_snap, action),
        "unit_id": int(action["unit_id"]),
        "from": [int(action["from"][0]), int(action["from"][1])],
        "to": [int(end[0]), int(end[1])],
        "path": [list(t) for t in action.get("path", [action["to"]])[: len(taken)]],
    }
    partner = world_actions.escort_partner(
        snap, world_actions.unit_by_id(snap, int(action["unit_id"]))
    )
    if partner is not None:
        event["escort_partner_id"] = int(partner["id"])
    return _store_world_action(match_id, before, new_snap, event)


def _write_world_snapshot(
    match_id: str, before: dict[str, Any], after: dict[str, Any]
) -> dict[str, Any]:
    """The one write of an accepted world action: the new state with what each player
    noticed of it. Returns what was stored. Giving up needs no map; where the content is
    missing knowledge stays as it was."""
    try:
        after = player_knowledge.after_action(
            before, after, world_match.resolve_world_map_for_snapshot(before)
        )
    except world_match.WorldMapResolutionError:
        pass
    file_store.write_snapshot(match_id, after)
    return after


def _store_world_action(
    match_id: str,
    snap: dict[str, Any],
    new_snap: dict[str, Any],
    event: dict[str, Any],
    *,
    may_eliminate: bool = False,
    after_events: list[dict[str, Any]] | None = None,
) -> dict[str, Any]:
    """One snapshot write and the accepted event, then ``after_events``.
    ``may_eliminate``: the action can cost a player a city or a unit, so the match
    may end with it."""
    if may_eliminate:
        new_snap, after_events = world_actions.settle_elimination(new_snap)
    new_snap = _write_world_snapshot(match_id, snap, new_snap)
    file_store.append_event(match_id, event)
    for i, after in enumerate(after_events or [], start=1):
        file_store.append_event(
            match_id,
            {
                **after,
                "index": event["index"] + i,
                "revision": event["revision"],
                "accepted_at": event["accepted_at"],
            },
        )
    return {
        "accepted": True,
        "reason": "",
        "index": event["index"],
        "revision": event["revision"],
        "snapshot": new_snap,
        "state_hash": state_hash(new_snap),
        "event": event,
    }


def _handle_world_capture_unit(match_id: str, snap: dict[str, Any], action: dict[str, Any]) -> dict[str, Any]:
    """Two-phase validation as attack_unit, then one atomic change of owner and
    places. No combat, so the event carries no strengths or HP."""
    vr = world_actions.validate_capture_unit_pre_map(_known_to_actor(snap, action), action)
    if not vr["ok"]:
        return _reject(str(vr["reason"]))
    world_map = _resolve_world_map_or_500(snap)
    vr = world_actions.validate_attack_unit_target(world_map, snap, action)
    if not vr["ok"]:
        return _reject(str(vr["reason"]))
    new_snap = world_actions.apply_capture_unit(snap, action)
    attacker = world_actions.unit_by_id(snap, action["attacker_id"])
    target = world_actions.unit_by_id(snap, action["defender_id"])
    return _store_world_action(match_id, snap, new_snap, {
        **_world_event_head(match_id, new_snap, action),
        "attacker_id": attacker["id"],
        "defender_id": target["id"],
        "attacker_position": attacker["position"],
        "defender_position": target["position"],
        "captured_unit_ids": world_actions.captured_unit_ids(snap, new_snap),
    }, may_eliminate=True)


def _handle_world_attack_city(match_id: str, snap: dict[str, Any], action: dict[str, Any]) -> dict[str, Any]:
    """Two-phase validation as attack_unit; damage, capture and a finished match
    are stored as one change."""
    vr = world_actions.validate_attack_city_pre_map(_known_to_actor(snap, action), action)
    if not vr["ok"]:
        return _reject(str(vr["reason"]))
    world_map = _resolve_world_map_or_500(snap)
    vr = world_actions.validate_attack_city_target(world_map, snap, action)
    if not vr["ok"]:
        return _reject(str(vr["reason"]))
    new_snap, result = world_actions.apply_attack_city(world_map, snap, action)
    city = world_actions.city_by_id(snap, action["city_id"])
    garrison = result["garrison"]
    captured = result["defender_killed"]
    event = {
        **_world_event_head(match_id, new_snap, action),
        "attacker_id": action["attacker_id"],
        "city_id": action["city_id"],
        "city_name": city["name"],
        "previous_owner_id": city["owner_id"],
        "attacker_position": world_actions.unit_by_id(snap, action["attacker_id"])["position"],
        "city_position": city["position"],
        "attacker_strength": result["attacker_strength"],
        "attacker_defence": result["attacker_defence"],
        "city_strength": result["defender_strength"],
        "attacker_damage_taken": result["attacker_damage_taken"],
        "city_damage_taken": result["defender_damage_taken"],
        "attacker_hp_after": result["attacker_hp_after"],
        "city_hp_after": result["defender_hp_after"],
        "attacker_killed": result["attacker_killed"],
        "retaliated": result["retaliated"],
        "city_captured": captured,
    }
    if captured:
        event["captured_unit_ids"] = world_actions.captured_unit_ids(snap, new_snap)
        event["destroyed_unit_ids"] = [] if garrison is None else [garrison["id"]]
    return _store_world_action(match_id, snap, new_snap, event, may_eliminate=True)


def _handle_world_set_escort(match_id: str, snap: dict[str, Any], action: dict[str, Any]) -> dict[str, Any]:
    vr = world_actions.validate_set_escort(snap, action)
    if not vr["ok"]:
        return _reject(str(vr["reason"]))
    _resolve_world_map_or_500(snap)
    new_snap = world_actions.apply_set_escort(snap, action)
    return _store_world_action(match_id, snap, new_snap, {
        **_world_event_head(match_id, new_snap, action),
        "unit_id": action["unit_id"],
        "active": action["active"],
    })


def _handle_world_give_up(match_id: str, snap: dict[str, Any], action: dict[str, Any]) -> dict[str, Any]:
    vr = world_actions.validate_give_up(snap, action)
    if not vr["ok"]:
        return _reject(str(vr["reason"]))
    new_snap, finished = world_actions.apply_give_up(snap, action)
    head = _world_event_head(match_id, new_snap, action)
    return _store_world_action(match_id, snap, new_snap, head, after_events=[finished])


def _world_event_head(
    match_id: str, new_snap: dict[str, Any], action: dict[str, Any]
) -> dict[str, Any]:
    return {
        "index": len(file_store.read_events(match_id)),
        "revision": int(new_snap["revision"]),
        "schema_version": action["schema_version"],
        "action_type": action["action_type"],
        "actor_id": action["actor_id"],
        "result": "accepted",
        "accepted_at": datetime.now(timezone.utc).isoformat().replace("+00:00", "Z"),
    }


def _handle_world_attack_unit(match_id: str, snap: dict[str, Any], action: dict[str, Any]) -> dict[str, Any]:
    """N7g.1 world attack_unit: two-phase validation around the fail-closed
    map resolve (adjacency/edge checks only run against identity-verified
    canonical content), shared pure Local Combat 0.1 resolution, one revision
    bump, one legacy-shaped combat event. Nothing is written on rejection."""
    vr = world_actions.validate_attack_unit_pre_map(_known_to_actor(snap, action), action)
    if not vr["ok"]:
        return _reject(str(vr["reason"]))

    world_map = _resolve_world_map_or_500(snap)

    vr = world_actions.validate_attack_unit_target(world_map, snap, action)
    if not vr["ok"]:
        return _reject(str(vr["reason"]))

    atk_u = world_actions.unit_by_id(snap, int(action["attacker_id"]))
    def_u = world_actions.unit_by_id(snap, int(action["defender_id"]))
    atk_pos = [int(atk_u["position"][0]), int(atk_u["position"][1])]
    def_pos = [int(def_u["position"][0]), int(def_u["position"][1])]

    combat_result = world_actions.resolve_attack_combat(world_map, snap, action)
    new_snap = world_actions.apply_attack_unit(snap, action, combat_result)
    new_revision = int(new_snap["revision"])
    log_index = len(file_store.read_events(match_id))
    accepted_at = datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
    event: dict[str, Any] = {
        "index": log_index,
        "revision": new_revision,
        "schema_version": int(action["schema_version"]),
        "action_type": world_actions.ATTACK_UNIT_ACTION_TYPE,
        "actor_id": int(action["actor_id"]),
        "attacker_id": int(combat_result["attacker_id"]),
        "defender_id": int(combat_result["defender_id"]),
        "attacker_position": atk_pos,
        "defender_position": def_pos,
        "attacker_strength": int(combat_result["attacker_strength"]),
        "attacker_defence": int(combat_result["attacker_defence"]),
        "defender_strength": int(combat_result["defender_strength"]),
        "attacker_damage_taken": int(combat_result["attacker_damage_taken"]),
        "defender_damage_taken": int(combat_result["defender_damage_taken"]),
        "attacker_hp_before": int(combat_result["attacker_hp_before"]),
        "defender_hp_before": int(combat_result["defender_hp_before"]),
        "attacker_hp_after": int(combat_result["attacker_hp_after"]),
        "defender_hp_after": int(combat_result["defender_hp_after"]),
        "attacker_killed": bool(combat_result["attacker_killed"]),
        "defender_killed": bool(combat_result["defender_killed"]),
        "retaliated": bool(combat_result["retaliated"]),
        "result": "accepted",
        "accepted_at": accepted_at,
    }
    captured = world_actions.captured_unit_ids(snap, new_snap)
    if captured:
        event["captured_unit_ids"] = captured
    return _store_world_action(match_id, snap, new_snap, event, may_eliminate=True)


def _handle_world_end_turn(match_id: str, snap: dict[str, Any], action: dict[str, Any]) -> dict[str, Any]:
    vr = world_actions.validate_end_turn(snap, action)
    if not vr["ok"]:
        return _reject(str(vr["reason"]))

    world_map = _resolve_world_map_or_500(snap)

    prev_turn_number = int(snap["turn_state"]["turn_number"])
    new_snap, tick_events, delivery_events = world_actions.apply_end_turn(snap, world_map)
    new_revision = int(new_snap["revision"])
    next_player = int(
        new_snap["turn_state"]["players"][int(new_snap["turn_state"]["current_index"])]
    )
    accepted_at = datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
    # Locked event order: production_progress* → food_growth_progress* /
    # city_grew* → science_* → end_turn →
    # building_completed* → unit_produced* → match_finished.
    # Primary response event/index remains the accepted end_turn row.
    base = len(file_store.read_events(match_id))
    for i, te in enumerate(tick_events):
        file_store.append_event(
            match_id,
            {
                **te,
                "index": base + i,
                "revision": new_revision,
                "accepted_at": accepted_at,
            },
        )
    end_turn_index = base + len(tick_events)
    end_turn_event = {
        "index": end_turn_index,
        "revision": new_revision,
        "schema_version": int(action["schema_version"]),
        "action_type": world_actions.END_TURN_ACTION_TYPE,
        "actor_id": int(action["actor_id"]),
        "turn_number_before": prev_turn_number,
        "next_player_id": next_player,
        "result": "accepted",
        "accepted_at": accepted_at,
    }
    new_snap = _write_world_snapshot(match_id, snap, new_snap)
    file_store.append_event(match_id, end_turn_event)
    del_base = end_turn_index + 1
    for i, de in enumerate(delivery_events):
        file_store.append_event(
            match_id,
            {
                **de,
                "index": del_base + i,
                "revision": new_revision,
                "accepted_at": accepted_at,
            },
        )
    return {
        "accepted": True,
        "reason": "",
        "index": end_turn_index,
        "revision": new_revision,
        "snapshot": new_snap,
        "state_hash": state_hash(new_snap),
        "event": end_turn_event,
    }


def _post_world_action(
    match_id: str,
    snap: dict[str, Any],
    action: dict[str, Any],
    seat_token: str | None,
) -> dict[str, Any]:
    """N7a world POST-actions path. Locked gate order (docs/CLOUD_API_V0.md):
    404 (caller) -> world-kind branch -> credential gate -> status gate ->
    dispatch -> world validation -> apply/persist/event. Rejections reuse the
    legacy HTTP-200 {accepted: false} envelope; nothing is written on
    rejection. move_unit, end_turn, attack_unit (N7g.1), found_city
    (N8a), set_city_production (N8b), and set_current_research exist on the
    world path.

    Unlike the shared legacy gate, world matches FAIL CLOSED when meta.json
    is missing: a blank token rejects missing_seat_token, a supplied token
    without verifiable metadata rejects invalid_seat_token, and processing
    stops at the credential gate (no map resolution, status/dispatch, or
    state change). Credential verification uses ONE authoritative metadata
    read and validates the token against that same object — never an
    existence precheck followed by the shared fail-open legacy gate, which
    would re-read meta.json and permit the request as legacy if a non-atomic
    metadata write raced between the reads. Legacy no-meta snapshots stay
    permissive as before."""
    if not seat_token or not str(seat_token).strip():
        return _reject("missing_seat_token")
    meta = file_store.read_meta(match_id)
    if meta is None:
        return _reject("invalid_seat_token")
    allowed = seats.allowed_actor_ids(meta, str(seat_token).strip())
    if allowed is None:
        return _reject("invalid_seat_token")
    if "actor_id" not in action or not isinstance(action["actor_id"], int):
        return _reject("malformed_action")
    if int(action["actor_id"]) not in allowed:
        return _reject("seat_not_allowed")

    status_reject = _match_status_gate(match_id)
    if status_reject is not None:
        return status_reject
    if match_lifecycle.match_result(snap) is not None:
        return _reject("match_finished")

    if action is None or not isinstance(action, dict):
        return _reject("unknown_action_type")
    if "action_type" not in action or not isinstance(action["action_type"], str):
        return _reject("unknown_action_type")

    snap = _with_territory(snap)
    result = _dispatch_world_action(match_id, snap, action)
    if result["accepted"]:
        view = _as_served(result["snapshot"], int(action["actor_id"]))
        result = {**result, "snapshot": view, "state_hash": state_hash(view)}
    return result


def _known_to_actor(snap: dict[str, Any], action: dict[str, Any]) -> dict[str, Any]:
    """What a target is looked up in: one the actor cannot see is refused like one that
    does not exist."""
    players = [int(p) for p in snap["turn_state"]["players"]]
    if action.get("actor_id") not in players:
        return snap
    try:
        world_map = world_match.resolve_world_map_for_snapshot(snap)
    except world_match.WorldMapResolutionError:
        return snap  # the handler fails closed on its own, before anything is told
    return player_view.known_match(_with_knowledge(snap), world_map, int(action["actor_id"]))


def _dispatch_world_action(
    match_id: str, snap: dict[str, Any], action: dict[str, Any]
) -> dict[str, Any]:
    """Each handler stores and returns the whole match; the caller serves the view."""
    at = action["action_type"]
    if at == world_actions.MOVE_UNIT_ACTION_TYPE:
        return _handle_world_move_unit(match_id, snap, action)
    if at == world_actions.END_TURN_ACTION_TYPE:
        return _handle_world_end_turn(match_id, snap, action)
    if at == world_actions.ATTACK_UNIT_ACTION_TYPE:
        return _handle_world_attack_unit(match_id, snap, action)
    if at == world_actions.CAPTURE_UNIT_ACTION_TYPE:
        return _handle_world_capture_unit(match_id, snap, action)
    if at == world_actions.ATTACK_CITY_ACTION_TYPE:
        return _handle_world_attack_city(match_id, snap, action)
    if at == world_actions.SET_ESCORT_ACTION_TYPE:
        return _handle_world_set_escort(match_id, snap, action)
    if at == world_actions.GIVE_UP_ACTION_TYPE:
        return _handle_world_give_up(match_id, snap, action)
    if at == world_actions.FOUND_CITY_ACTION_TYPE:
        return _handle_world_found_city(match_id, snap, action)
    if at == world_actions.SET_CITY_PRODUCTION_ACTION_TYPE:
        return _handle_world_set_city_production(match_id, snap, action)
    if at == world_actions.SET_CURRENT_RESEARCH_ACTION_TYPE:
        return _handle_world_set_current_research(match_id, snap, action)
    if at == world_actions.SET_CITY_LOCKED_TILES_ACTION_TYPE:
        return _handle_world_set_city_locked_tiles(match_id, snap, action)
    if at in world_actions.LEGACY_ONLY_ACTION_TYPES:
        return _reject("unsupported_action_for_match_kind")
    return _reject("unknown_action_type")


def _handle_world_set_current_research(
    match_id: str, snap: dict[str, Any], action: dict[str, Any]
) -> dict[str, Any]:
    """Validate fully before any write, fail-closed map resolve, then store the
    actor's research choice. Progress is made only on accepted end_turn."""
    vr = world_actions.validate_set_current_research(snap, action)
    if not vr["ok"]:
        return _reject(str(vr["reason"]))

    _resolve_world_map_or_500(snap)

    new_snap = world_actions.apply_set_current_research(snap, action)
    log_index = len(file_store.read_events(match_id))
    event = {
        "index": log_index,
        "revision": int(new_snap["revision"]),
        "schema_version": int(action["schema_version"]),
        "action_type": world_actions.SET_CURRENT_RESEARCH_ACTION_TYPE,
        "actor_id": int(action["actor_id"]),
        "science_id": str(action["science_id"]),
        "result": "accepted",
        "accepted_at": datetime.now(timezone.utc).isoformat().replace("+00:00", "Z"),
    }
    new_snap = _write_world_snapshot(match_id, snap, new_snap)
    file_store.append_event(match_id, event)
    return {
        "accepted": True,
        "reason": "",
        "index": log_index,
        "revision": int(new_snap["revision"]),
        "snapshot": new_snap,
        "state_hash": state_hash(new_snap),
        "event": event,
    }


def _handle_world_set_city_locked_tiles(
    match_id: str, snap: dict[str, Any], action: dict[str, Any]
) -> dict[str, Any]:
    """Validate fully before any write, fail-closed map resolve, then store the
    city's locked tiles. Food and production move only on accepted end_turn."""
    vr = world_actions.validate_set_city_locked_tiles(snap, action)
    if not vr["ok"]:
        return _reject(str(vr["reason"]))

    _resolve_world_map_or_500(snap)

    new_snap = world_actions.apply_set_city_locked_tiles(snap, action)
    log_index = len(file_store.read_events(match_id))
    event = {
        "index": log_index,
        "revision": int(new_snap["revision"]),
        "schema_version": int(action["schema_version"]),
        "action_type": world_actions.SET_CITY_LOCKED_TILES_ACTION_TYPE,
        "actor_id": int(action["actor_id"]),
        "city_id": int(action["city_id"]),
        "tiles": action["tiles"],
        "result": "accepted",
        "accepted_at": datetime.now(timezone.utc).isoformat().replace("+00:00", "Z"),
    }
    new_snap = _write_world_snapshot(match_id, snap, new_snap)
    file_store.append_event(match_id, event)
    return {
        "accepted": True,
        "reason": "",
        "index": log_index,
        "revision": int(new_snap["revision"]),
        "snapshot": new_snap,
        "state_hash": state_hash(new_snap),
        "event": event,
    }


def _handle_world_found_city(
    match_id: str, snap: dict[str, Any], action: dict[str, Any]
) -> dict[str, Any]:
    """N8a world found_city: validate fully before any write, fail-closed map
    resolve (identity drift → HTTP 500, no mutation), then atomically create
    the city, consume the settler, bump revision, and append a legacy-shaped
    found_city event. Nothing is written on rejection."""
    vr = world_actions.validate_found_city(snap, action)
    if not vr["ok"]:
        return _reject(str(vr["reason"]))

    world_map = _resolve_world_map_or_500(snap)

    new_snap = world_actions.apply_found_city(snap, action, world_map)
    new_revision = int(new_snap["revision"])
    new_city_id = int(new_snap["next_city_id"]) - 1
    city = world_actions.city_by_id(new_snap, new_city_id)
    if city is None:
        return _reject("malformed_action")

    log_index = len(file_store.read_events(match_id))
    accepted_at = datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
    event = {
        "index": log_index,
        "revision": new_revision,
        "schema_version": int(action["schema_version"]),
        "action_type": world_actions.FOUND_CITY_ACTION_TYPE,
        "actor_id": int(action["actor_id"]),
        "unit_id": int(action["unit_id"]),
        "city_id": int(city["id"]),
        "city_name": str(city["name"]),
        "at": [int(city["position"][0]), int(city["position"][1])],
        "settler_consumed": True,
        "result": "accepted",
        "accepted_at": accepted_at,
    }
    new_snap = _write_world_snapshot(match_id, snap, new_snap)
    file_store.append_event(match_id, event)
    return {
        "accepted": True,
        "reason": "",
        "index": log_index,
        "revision": new_revision,
        "snapshot": new_snap,
        "state_hash": state_hash(new_snap),
        "event": event,
    }


def _handle_world_set_city_production(
    match_id: str, snap: dict[str, Any], action: dict[str, Any]
) -> dict[str, Any]:
    """N8b world set_city_production: validate fully before any write,
    fail-closed map resolve (identity drift → HTTP 500, no mutation), then
    atomically set/switch/clear current_project, bump revision, and append a
    legacy-shaped set_city_production event. Production tick/delivery run on
    accepted world end_turn (N8c), not on selection."""
    vr = world_actions.validate_set_city_production(snap, action)
    if not vr["ok"]:
        return _reject(str(vr["reason"]))

    _resolve_world_map_or_500(snap)

    new_snap = world_actions.apply_set_city_production(snap, action)
    new_revision = int(new_snap["revision"])
    city = world_actions.city_by_id(new_snap, int(action["city_id"]))
    if city is None:
        return _reject("unknown_city")

    log_index = len(file_store.read_events(match_id))
    accepted_at = datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
    event: dict[str, Any] = {
        "index": log_index,
        "revision": new_revision,
        "schema_version": int(action["schema_version"]),
        "action_type": world_actions.SET_CITY_PRODUCTION_ACTION_TYPE,
        "actor_id": int(action["actor_id"]),
        "city_id": int(action["city_id"]),
        "project_id": str(action["project_id"]),
        "project_progress": world_actions.project_progress_for_event(city),
        "result": "accepted",
        "accepted_at": accepted_at,
    }
    new_snap = _write_world_snapshot(match_id, snap, new_snap)
    file_store.append_event(match_id, event)
    return {
        "accepted": True,
        "reason": "",
        "index": log_index,
        "revision": new_revision,
        "snapshot": new_snap,
        "state_hash": state_hash(new_snap),
        "event": event,
    }


@router.get("/healthz")
def healthz() -> dict[str, bool]:
    return {"ok": True}


@router.post("/matches")
def create_match(
    body: dict[str, Any] | None = Body(default=None),
) -> dict[str, Any]:
    if body is None:
        body = {}
    player_ids = body.get("player_ids")
    if player_ids is None:
        player_ids = [0, 1]
    if not isinstance(player_ids, list) or len(player_ids) < 1:
        raise HTTPException(status_code=400, detail="player_ids must be a non-empty list")
    for pid in player_ids:
        if not isinstance(pid, int):
            raise HTTPException(status_code=400, detail="player_ids must be integers")

    requested_name = body.get("display_name") if isinstance(body.get("display_name"), str) else None

    # N6: opt-in world_map match kind beside the legacy path. Absent = legacy.
    match_kind = body.get("match_kind")
    if match_kind is not None and match_kind != world_match.MATCH_KIND_WORLD_MAP:
        raise HTTPException(status_code=400, detail="unknown match_kind")

    if match_kind == world_match.MATCH_KIND_WORLD_MAP:
        # N7: the world spawn table supports exactly two distinct players
        # (explicit, documented narrowing of the N6 create contract; legacy
        # creation behavior is unchanged). Exact JSON integers only: booleans
        # pass Python's isinstance(int) and must be rejected explicitly.
        if any(isinstance(pid, bool) for pid in player_ids):
            raise HTTPException(status_code=400, detail="player_ids must be integers")
        if (
            len(player_ids) != world_scenario.SUPPORTED_PLAYER_COUNT
            or len(set(player_ids)) != world_scenario.SUPPORTED_PLAYER_COUNT
        ):
            raise HTTPException(
                status_code=400,
                detail="world_map supports exactly 2 players in N7",
            )
        map_id = body.get("map_id", world_match.DEFAULT_WORLD_MAP_ID)
        if not isinstance(map_id, str) or not map_id.strip():
            raise HTTPException(status_code=400, detail="invalid map_id")
        mid = match_state.make_match_id()
        try:
            snap = world_match.build_initial_world_snapshot(mid, player_ids, map_id)
        except MapContentError as exc:
            raise HTTPException(status_code=400, detail=f"invalid map_id: {exc}") from exc
        except world_scenario.WorldScenarioError as exc:
            # Spawn/content divergence is a server failure; nothing has been
            # written yet, so no partial match can exist.
            raise HTTPException(status_code=500, detail=str(exc)) from exc
        file_store.write_snapshot(mid, snap)
        meta = seats.build_meta(
            mid,
            player_ids,
            map_id,
            display_name=requested_name,
            match_kind=world_match.MATCH_KIND_WORLD_MAP,
            map_id=map_id,
        )
        file_store.write_meta(mid, meta)
        return {
            "match_id": mid,
            "display_name": seats.display_name_from_meta(meta, mid),
            "snapshot": snap,
            "revision": snap["revision"],
            "state_hash": state_hash(snap),
            "seats": seats.public_seats_from_meta(meta),
            "host_token": meta["host_token"],
        }

    scenario_id = body.get("scenario_id", "prototype_play")
    if scenario_id not in ("prototype_play", "tiny_test"):
        raise HTTPException(status_code=400, detail="unknown scenario_id")

    mid = match_state.make_match_id()
    snap = match_state.initial_snapshot(mid, player_ids, str(scenario_id))
    file_store.write_snapshot(mid, snap)
    meta = seats.build_meta(mid, player_ids, str(scenario_id), display_name=requested_name)
    file_store.write_meta(mid, meta)
    return {
        "match_id": mid,
        "display_name": seats.display_name_from_meta(meta, mid),
        "snapshot": snap,
        "revision": snap["revision"],
        "state_hash": state_hash(snap),
        "seats": seats.public_seats_from_meta(meta),
        "host_token": meta["host_token"],
    }


@router.get("/matches")
def list_matches(
    status: str | None = Query(default=None, description="Filter by meta status (e.g. staging)."),
) -> dict[str, Any]:
    """Token-free lobby summaries for matches with meta.json (C14b)."""
    summaries: list[dict[str, Any]] = []
    status_filter = status.strip() if isinstance(status, str) and status.strip() else None
    for match_id in file_store.list_match_ids():
        meta = file_store.read_meta(match_id)
        if meta is None:
            continue
        snap = file_store.read_snapshot(match_id)
        if snap is None:
            continue
        st = seats.current_status(meta, snap)
        if status_filter is not None and st != status_filter:
            continue
        summaries.append(seats.lobby_summary(match_id, meta, snap))
    return {"matches": summaries}


@router.post("/matches/{match_id}/seats/{actor_id}/claim")
def claim_match_seat(match_id: str, actor_id: int) -> dict[str, Any]:
    """Claim an open seat in a staging match; returns only that seat's token (C14b)."""
    snap = file_store.read_snapshot(match_id)
    if snap is None:
        raise HTTPException(status_code=404, detail="match_not_found")
    meta = file_store.read_meta(match_id)
    if meta is None:
        raise HTTPException(status_code=404, detail="match_not_found")
    result = seats.try_claim_seat(meta, actor_id)
    if not result.ok:
        if result.reason == "match_not_in_staging":
            raise HTTPException(status_code=409, detail=result.reason)
        if result.reason == "seat_already_claimed":
            raise HTTPException(status_code=409, detail=result.reason)
        if result.reason == "seat_not_found":
            raise HTTPException(status_code=404, detail=result.reason)
        raise HTTPException(status_code=400, detail=result.reason)
    assert result.meta is not None
    file_store.write_meta(match_id, result.meta)
    return {
        "match_id": match_id,
        "display_name": seats.display_name_from_meta(result.meta, match_id),
        "actor_id": actor_id,
        "seat_token": result.seat_token,
        "status": seats.match_status(result.meta),
    }


@router.patch("/matches/{match_id}/display-name")
def patch_match_display_name(
    match_id: str,
    body: dict[str, Any] | None = Body(default=None),
    seat_token: str | None = Header(default=None, alias=SEAT_TOKEN_HEADER),
) -> dict[str, Any]:
    """Update public lobby display name; host token only (C14b.1)."""
    snap = file_store.read_snapshot(match_id)
    if snap is None:
        raise HTTPException(status_code=404, detail="match_not_found")
    meta = file_store.read_meta(match_id)
    if meta is None:
        raise HTTPException(status_code=404, detail="match_not_found")
    payload = body if body is not None else {}
    result = seats.try_rename_display_name(meta, match_id, seat_token, payload.get("display_name"))
    if not result.ok:
        if result.reason == "missing_seat_token":
            raise HTTPException(status_code=403, detail="missing_seat_token")
        if result.reason == "invalid_seat_token":
            raise HTTPException(status_code=403, detail="invalid_seat_token")
        if result.reason == "not_host":
            raise HTTPException(status_code=403, detail="not_host")
        raise HTTPException(status_code=400, detail=result.reason)
    assert result.meta is not None
    file_store.write_meta(match_id, result.meta)
    return {"match_id": match_id, "display_name": result.display_name}


@router.post("/matches/{match_id}/seats/{actor_id}/faction")
def post_seat_faction(
    match_id: str,
    actor_id: int,
    body: dict[str, Any] | None = Body(default=None),
    seat_token: str | None = Header(default=None, alias=SEAT_TOKEN_HEADER),
) -> dict[str, Any]:
    """Set faction for a claimed seat in staging; returns token-free lobby summary (C14d-1)."""
    snap = file_store.read_snapshot(match_id)
    if snap is None:
        raise HTTPException(status_code=404, detail="match_not_found")
    meta = file_store.read_meta(match_id)
    if meta is None:
        raise HTTPException(status_code=404, detail="match_not_found")
    _enforce_seat_token_for_actor(meta, actor_id, seat_token)
    payload = body if body is not None else {}
    result = seats.try_set_seat_faction(meta, actor_id, payload.get("faction_id"))
    if not result.ok:
        _raise_faction_ready_http(result.reason)
    assert result.meta is not None
    file_store.write_meta(match_id, result.meta)
    summary = seats.lobby_summary(match_id, result.meta, snap)
    assert seats.summary_has_no_tokens(summary)
    return summary


@router.post("/matches/{match_id}/seats/{actor_id}/ready")
def post_seat_ready(
    match_id: str,
    actor_id: int,
    body: dict[str, Any] | None = Body(default=None),
    seat_token: str | None = Header(default=None, alias=SEAT_TOKEN_HEADER),
) -> dict[str, Any]:
    """Set ready flag for a claimed seat in staging; may auto-start match (C14d-1/C14d-2)."""
    snap = file_store.read_snapshot(match_id)
    if snap is None:
        raise HTTPException(status_code=404, detail="match_not_found")
    meta = file_store.read_meta(match_id)
    if meta is None:
        raise HTTPException(status_code=404, detail="match_not_found")
    _enforce_seat_token_for_actor(meta, actor_id, seat_token)
    payload = body if body is not None else {}
    if "ready" not in payload or not isinstance(payload["ready"], bool):
        raise HTTPException(status_code=400, detail="malformed_body")
    result = seats.try_set_seat_ready(meta, actor_id, bool(payload["ready"]))
    if not result.ok:
        _raise_faction_ready_http(result.reason)
    assert result.meta is not None
    meta_out = result.meta
    snap_out = snap
    start = match_lifecycle.try_start_match_if_ready(match_id, meta_out, snap_out)
    meta_out = start.meta
    snap_out = start.snapshot
    file_store.write_meta(match_id, meta_out)
    if start.started:
        file_store.write_snapshot(match_id, snap_out)
        if start.match_started_event is not None:
            _persist_match_started_event(match_id, snap_out, start.match_started_event)
    summary = seats.lobby_summary(match_id, meta_out, snap_out)
    assert seats.summary_has_no_tokens(summary)
    return summary


@router.get("/matches/{match_id}")
def get_match(
    match_id: str,
    actor_id: int | None = Query(default=None, description="World matches: whose view."),
    x_empire_seat_token: str | None = Header(default=None, alias=SEAT_TOKEN_HEADER),
) -> dict[str, Any]:
    """Legacy matches are token-free. A running world match is served as the asking
    player may know it; a finished one is open."""
    snap = file_store.read_snapshot(match_id)
    if snap is None:
        raise HTTPException(status_code=404, detail="match not found")
    if world_match.is_world_map_snapshot(snap):
        snap = _with_knowledge(_with_territory(snap))
        if match_lifecycle.match_result(snap) is None:
            snap = _as_served(snap, _world_viewer(match_id, snap, actor_id, x_empire_seat_token))
    return {
        "match_id": match_id,
        "snapshot": snap,
        "revision": snap["revision"],
        "state_hash": state_hash(snap),
    }


def _handle_end_turn(match_id: str, snap: dict[str, Any], action: dict[str, Any]) -> dict[str, Any]:
    gate = _actor_gate(snap, action)
    if gate is not None:
        return _reject(gate)

    vr = end_turn.validate(snap["turn_state"], action)
    if not vr["ok"]:
        return _reject(_map_end_turn_validate_reason(str(vr["reason"])))

    prev_turn_number = int(snap["turn_state"]["turn_number"])
    ending_player = match_state.current_player_id(snap)

    scenario = snapshot.scenario_from_snapshot_dict(snap["scenario"])
    progress = ProgressState.from_snapshot_dict(snap["progress_state"])
    scenario, tick_events_raw = apply_production_tick_for_player(scenario, ending_player)
    scenario, food_events_raw = apply_food_growth_for_player(scenario, ending_player)
    progress, science_events_raw = apply_science_tick_for_player(progress, scenario, ending_player)

    new_turn = advance_turn_state(snap["turn_state"])
    new_revision = int(snap["revision"]) + 1
    next_player = int(new_turn["players"][int(new_turn["current_index"])])

    scenario, delivery_events_raw = deliver_pending_for_player(scenario, next_player)
    scenario = refresh_movement_for_owner(scenario, next_player)

    new_snap: dict[str, Any] = {
        **snap,
        "revision": new_revision,
        "turn_state": new_turn,  # type: ignore[dict-item]
        "scenario": snapshot.serialize_scenario(scenario),
        "progress_state": snapshot.serialize_progress_state(progress),
    }

    file_store.write_snapshot(match_id, new_snap)

    accepted_at = datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
    base = len(file_store.read_events(match_id))
    engine_before_end = [*tick_events_raw, *food_events_raw, *science_events_raw]
    tick_base = base
    for i, te in enumerate(engine_before_end):
        row = {
            **te,
            "index": tick_base + i,
            "revision": new_revision,
            "accepted_at": accepted_at,
        }
        file_store.append_event(match_id, row)

    end_turn_index = base + len(engine_before_end)
    end_turn_event = {
        "index": end_turn_index,
        "revision": new_revision,
        "schema_version": int(action["schema_version"]),
        "action_type": end_turn.ACTION_TYPE,
        "actor_id": int(action["actor_id"]),
        "turn_number_before": prev_turn_number,
        "next_player_id": next_player,
        "result": "accepted",
        "accepted_at": accepted_at,
    }
    file_store.append_event(match_id, end_turn_event)

    del_base = end_turn_index + 1
    for i, de in enumerate(delivery_events_raw):
        row = {
            **de,
            "index": del_base + i,
            "revision": new_revision,
            "accepted_at": accepted_at,
        }
        file_store.append_event(match_id, row)

    return {
        "accepted": True,
        "reason": "",
        "index": end_turn_index,
        "revision": new_revision,
        "snapshot": new_snap,
        "state_hash": state_hash(new_snap),
        "event": end_turn_event,
    }


def _handle_move_unit(match_id: str, snap: dict[str, Any], action: dict[str, Any]) -> dict[str, Any]:
    gate = _actor_gate(snap, action)
    if gate is not None:
        return _reject(gate)

    scenario = snapshot.scenario_from_snapshot_dict(snap["scenario"])
    vr = move_unit.validate(scenario, action)
    if not vr["ok"]:
        return _reject(_map_move_validate_reason(str(vr["reason"])))

    new_scenario = move_unit.apply_move(scenario, action)
    new_revision = int(snap["revision"]) + 1
    new_snap: dict[str, Any] = {
        **snap,
        "revision": new_revision,
        "scenario": snapshot.serialize_scenario(new_scenario),
    }
    new_snap = player_visibility.apply_visibility_for_actor(
        new_snap, new_scenario, int(action["actor_id"])
    )

    moved = new_scenario.unit_by_id(int(action["unit_id"]))
    if moved is None:
        return _reject("unknown_unit")
    log_index = len(file_store.read_events(match_id))
    accepted_at = datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
    event = {
        "index": log_index,
        "revision": new_revision,
        "schema_version": int(action["schema_version"]),
        "action_type": move_unit.ACTION_TYPE,
        "actor_id": int(action["actor_id"]),
        "unit_id": int(action["unit_id"]),
        "from": [int(action["from"][0]), int(action["from"][1])],
        "to": [int(action["to"][0]), int(action["to"][1])],
        "remaining_movement": int(moved.remaining_movement),
        "result": "accepted",
        "accepted_at": accepted_at,
    }
    file_store.write_snapshot(match_id, new_snap)
    file_store.append_event(match_id, event)
    return {
        "accepted": True,
        "reason": "",
        "index": log_index,
        "revision": new_revision,
        "snapshot": new_snap,
        "state_hash": state_hash(new_snap),
        "event": event,
    }


def _handle_found_city(match_id: str, snap: dict[str, Any], action: dict[str, Any]) -> dict[str, Any]:
    gate = _actor_gate(snap, action)
    if gate is not None:
        return _reject(gate)

    scenario = snapshot.scenario_from_snapshot_dict(snap["scenario"])
    vr = found_city.validate(scenario, action)
    if not vr["ok"]:
        return _reject(_map_move_validate_reason(str(vr["reason"])))

    new_scenario = found_city.apply_found_city(scenario, action)
    new_revision = int(snap["revision"]) + 1
    new_snap: dict[str, Any] = {
        **snap,
        "revision": new_revision,
        "scenario": snapshot.serialize_scenario(new_scenario),
    }
    new_snap = player_visibility.apply_visibility_for_actor(
        new_snap, new_scenario, int(action["actor_id"])
    )

    new_city_id = new_scenario.peek_next_city_id() - 1
    city = new_scenario.city_by_id(new_city_id)
    if city is None:
        return _reject("malformed_action")

    log_index = len(file_store.read_events(match_id))
    accepted_at = datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
    event = {
        "index": log_index,
        "revision": new_revision,
        "schema_version": int(action["schema_version"]),
        "action_type": found_city.ACTION_TYPE,
        "actor_id": int(action["actor_id"]),
        "unit_id": int(action["unit_id"]),
        "city_id": int(city.id),
        "city_name": str(city.city_name),
        "at": [city.position.q, city.position.r],
        "settler_consumed": True,
        "result": "accepted",
        "accepted_at": accepted_at,
    }
    file_store.write_snapshot(match_id, new_snap)
    file_store.append_event(match_id, event)
    return {
        "accepted": True,
        "reason": "",
        "index": log_index,
        "revision": new_revision,
        "snapshot": new_snap,
        "state_hash": state_hash(new_snap),
        "event": event,
    }


def _handle_set_city_production(match_id: str, snap: dict[str, Any], action: dict[str, Any]) -> dict[str, Any]:
    gate = _actor_gate(snap, action)
    if gate is not None:
        return _reject(gate)

    scenario = snapshot.scenario_from_snapshot_dict(snap["scenario"])
    progress = ProgressState.from_snapshot_dict(snap["progress_state"])
    vr = set_city_production.validate(scenario, progress, action)
    if not vr["ok"]:
        return _reject(_map_move_validate_reason(str(vr["reason"])))

    new_scenario = set_city_production.apply_set_city_production(scenario, action)
    new_revision = int(snap["revision"]) + 1
    new_snap: dict[str, Any] = {
        **snap,
        "revision": new_revision,
        "scenario": snapshot.serialize_scenario(new_scenario),
    }

    city = new_scenario.city_by_id(int(action["city_id"]))
    if city is None:
        return _reject("unknown_city")

    log_index = len(file_store.read_events(match_id))
    accepted_at = datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
    ev_progress = set_city_production.project_progress_for_event(city)
    event: dict[str, Any] = {
        "index": log_index,
        "revision": new_revision,
        "schema_version": int(action["schema_version"]),
        "action_type": set_city_production.ACTION_TYPE,
        "actor_id": int(action["actor_id"]),
        "city_id": int(action["city_id"]),
        "project_id": str(action["project_id"]),
        "result": "accepted",
        "accepted_at": accepted_at,
    }
    if ev_progress is not None:
        event["project_progress"] = ev_progress
    else:
        event["project_progress"] = None

    file_store.write_snapshot(match_id, new_snap)
    file_store.append_event(match_id, event)
    return {
        "accepted": True,
        "reason": "",
        "index": log_index,
        "revision": new_revision,
        "snapshot": new_snap,
        "state_hash": state_hash(new_snap),
        "event": event,
    }


def _handle_attack_unit(match_id: str, snap: dict[str, Any], action: dict[str, Any]) -> dict[str, Any]:
    gate = _actor_gate(snap, action)
    if gate is not None:
        return _reject(gate)

    scenario = snapshot.scenario_from_snapshot_dict(snap["scenario"])
    vr = attack_unit.validate(scenario, action)
    if not vr["ok"]:
        return _reject(_map_attack_unit_validate_reason(str(vr["reason"])))

    att_u = scenario.unit_by_id(int(action["attacker_id"]))
    def_u = scenario.unit_by_id(int(action["defender_id"]))
    if att_u is None or def_u is None:
        return _reject("malformed_action")
    atk_pos = [int(att_u.position.q), int(att_u.position.r)]
    def_pos = [int(def_u.position.q), int(def_u.position.r)]

    combat_result = resolve_attack(scenario, action)
    new_scenario = attack_unit.apply_with_result(scenario, action, combat_result)
    new_revision = int(snap["revision"]) + 1
    new_snap: dict[str, Any] = {
        **snap,
        "revision": new_revision,
        "scenario": snapshot.serialize_scenario(new_scenario),
    }
    new_snap = player_visibility.apply_visibility_for_actor(
        new_snap, new_scenario, int(action["actor_id"])
    )

    log_index = len(file_store.read_events(match_id))
    accepted_at = datetime.now(timezone.utc).isoformat().replace("+00:00", "Z")
    event: dict[str, Any] = {
        "index": log_index,
        "revision": new_revision,
        "schema_version": int(action["schema_version"]),
        "action_type": attack_unit.ACTION_TYPE,
        "actor_id": int(action["actor_id"]),
        "attacker_id": int(combat_result["attacker_id"]),
        "defender_id": int(combat_result["defender_id"]),
        "attacker_position": atk_pos,
        "defender_position": def_pos,
        "attacker_strength": int(combat_result["attacker_strength"]),
        "defender_strength": int(combat_result["defender_strength"]),
        "attacker_damage_taken": int(combat_result["attacker_damage_taken"]),
        "defender_damage_taken": int(combat_result["defender_damage_taken"]),
        "attacker_hp_before": int(combat_result["attacker_hp_before"]),
        "defender_hp_before": int(combat_result["defender_hp_before"]),
        "attacker_hp_after": int(combat_result["attacker_hp_after"]),
        "defender_hp_after": int(combat_result["defender_hp_after"]),
        "attacker_killed": bool(combat_result["attacker_killed"]),
        "defender_killed": bool(combat_result["defender_killed"]),
        "retaliated": bool(combat_result["retaliated"]),
        "result": "accepted",
        "accepted_at": accepted_at,
    }
    file_store.write_snapshot(match_id, new_snap)
    file_store.append_event(match_id, event)
    return {
        "accepted": True,
        "reason": "",
        "index": log_index,
        "revision": new_revision,
        "snapshot": new_snap,
        "state_hash": state_hash(new_snap),
        "event": event,
    }


@router.post("/matches/{match_id}/actions")
def post_action(
    match_id: str,
    action: dict[str, Any] = Body(...),
    x_empire_seat_token: str | None = Header(default=None, alias=SEAT_TOKEN_HEADER),
) -> dict[str, Any]:
    with _world_action_lock:
        snap = file_store.read_snapshot(match_id)
        if snap is not None and world_match.is_world_map_snapshot(snap):
            return _post_world_action(match_id, snap, action, x_empire_seat_token)
    if snap is None:
        raise HTTPException(status_code=404, detail="match not found")

    cred_reject = _credential_gate(match_id, action, x_empire_seat_token)
    if cred_reject is not None:
        return cred_reject

    status_reject = _match_status_gate(match_id)
    if status_reject is not None:
        return status_reject

    if action is None or not isinstance(action, dict):
        return _reject("unknown_action_type")
    if "action_type" not in action or not isinstance(action["action_type"], str):
        return _reject("unknown_action_type")

    at = action["action_type"]
    if at == end_turn.ACTION_TYPE:
        return _handle_end_turn(match_id, snap, action)
    if at == move_unit.ACTION_TYPE:
        return _handle_move_unit(match_id, snap, action)
    if at == found_city.ACTION_TYPE:
        return _handle_found_city(match_id, snap, action)
    if at == set_city_production.ACTION_TYPE:
        return _handle_set_city_production(match_id, snap, action)
    if at == attack_unit.ACTION_TYPE:
        return _handle_attack_unit(match_id, snap, action)
    return _reject("unknown_action_type")


@router.get("/matches/{match_id}/legal-actions")
def get_legal_actions(
    match_id: str,
    actor_id: int = Query(..., description="Player requesting legality (mirrors action actor_id)."),
    selected_unit_id: int | None = Query(default=None),
    selected_city_id: int | None = Query(default=None),
    x_empire_seat_token: str | None = Header(default=None, alias=SEAT_TOKEN_HEADER),
) -> dict[str, Any]:
    """Read-only: submit-ready legal actions (no snapshot or revision change).

    Legacy (C7) path is token-free and unchanged. World (N7b) locked order:
    404 -> world-kind branch -> world credential gate (403) -> resolve and
    verify WorldMap identity (500 on drift) -> compute response."""
    snap = file_store.read_snapshot(match_id)
    if snap is None:
        raise HTTPException(status_code=404, detail="match not found")
    if world_match.is_world_map_snapshot(snap):
        _world_legal_actions_credential_gate(match_id, actor_id, x_empire_seat_token)
        world_map = _resolve_world_map_or_500(snap)
        snap = player_knowledge.with_knowledge(
            world_actions.with_territory(snap, world_map), world_map
        )
        return world_legal_actions.compute_world_legal_actions_payload(
            snap,
            player_view.known_match(snap, world_map, actor_id),
            world_map,
            actor_id,
            selected_unit_id,
            selected_city_id,
        )
    return legal_actions.compute_legal_actions_payload(
        snap,
        actor_id,
        selected_unit_id,
        selected_city_id,
    )


@router.get("/matches/{match_id}/events")
def get_events(
    match_id: str,
    since: int | None = Query(default=None),
    actor_id: int | None = Query(default=None, description="World matches: whose view."),
    x_empire_seat_token: str | None = Header(default=None, alias=SEAT_TOKEN_HEADER),
) -> dict[str, Any]:
    snap = file_store.read_snapshot(match_id)
    if snap is None:
        raise HTTPException(status_code=404, detail="match not found")
    events = file_store.read_events(match_id)
    if world_match.is_world_map_snapshot(snap) and match_lifecycle.match_result(snap) is None:
        viewer = _world_viewer(match_id, snap, actor_id, x_empire_seat_token)
        events = player_view.served_events(events, viewer)
    if since is not None:
        events = [e for e in events if int(e["index"]) > since]
    return {"match_id": match_id, "events": events}
