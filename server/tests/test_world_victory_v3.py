"""The whole tech tree and the victory by Exoplanet Expedition on the world path."""

from __future__ import annotations

import re
import threading
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from app.domain import science_availability
from app.domain.content import city_project_definitions as cpd
from app.domain.content import progress_definitions as pd
from app.domain.progress_state import ProgressState
from app.main import app
from app.storage import file_store
from test_world_found_city_v3 import _get_legal
from test_world_map_actions_v3 import _assert_reject, _move, _post, _start_world_match
from test_world_production_v3 import _end_turn
from test_world_research_hearth_v3 import _ok, _progress, _research, _round
from test_world_set_city_production_v3 import _found_capital, _set_prod

GAME = Path(__file__).resolve().parents[2] / "game"
EXPEDITION = "exoplanet_expedition"


def _gd_definitions() -> dict[str, tuple[int, set[str]]]:
    text = (GAME / "domain/content/progress_definitions.gd").read_text(encoding="utf-8")
    rows = re.findall(
        r'"id": "(\w+)",.*?"cost": (\d+),\s*"prerequisites": \[(.*?)\]', text, re.S
    )
    return {i: (int(cost), set(re.findall(r'"(\w+)"', pre))) for i, cost, pre in rows}


def _decided_connections() -> dict[str, set[str]]:
    text = (GAME / "presentation/tech_tree_node_layout.gd").read_text(encoding="utf-8")
    by_title = {pd.get_definition(i)["display_name"]: i for i in pd.ids()}
    out: dict[str, set[str]] = {i: set() for i in pd.ids()}
    for a, b in re.findall(r'\{"from": "([^"]+)", "to": "([^"]+)"', text):
        out[by_title[b]].add(by_title[a])
    return out


def _state(done: list[str]) -> ProgressState:
    ps = ProgressState.with_default_unlocks_for_players([0])
    for i in done:
        ps = ps.with_progress_id_completed(0, i)
    return ps


def test_prerequisites_are_the_decided_connections_on_both_sides() -> None:
    server = {i: set(pd.prerequisites(i)) for i in pd.ids()}
    assert len(server) == 21 and sum(map(len, server.values())) == 22
    assert server == _decided_connections()
    assert _gd_definitions() == {i: (pd.cost(i), server[i]) for i in pd.ids()}
    assert (pd.cost("fishing_methods"), pd.cost(EXPEDITION)) == (18, 30)


def test_graph_is_acyclic_and_the_expedition_needs_every_other_tech() -> None:
    done: list[str] = []
    while True:
        opened = science_availability.available_for(_state(done), 0)
        if not opened:
            break
        done += opened
    assert set(done) == set(pd.ids()) and done[-1] == EXPEDITION
    needed: set[str] = set()
    todo = [EXPEDITION]
    while todo:
        for p in pd.prerequisites(todo.pop()):
            if p not in needed:
                needed.add(p)
                todo.append(p)
    assert needed == set(pd.ids()) - {EXPEDITION}


@pytest.mark.parametrize("tech", [i for i in pd.ids() if len(pd.prerequisites(i)) > 1])
def test_every_prerequisite_is_needed(tech: str) -> None:
    required = pd.prerequisites(tech)
    assert science_availability.is_available(_state(required), 0, tech)
    for missing in required:
        rest = [r for r in required if r != missing]
        assert not science_availability.is_available(_state(rest), 0, tech), missing


def _play_to_expedition(client, match_id, tokens, actor: int = 0) -> dict:
    """Every tech at its ordinary cost, one legal choice at a time; stops with one
    contribution left on the expedition, on the actor's turn."""
    snap: dict = {}
    while True:
        rows = _get_legal(client, match_id, actor, token=tokens[actor]).json()["research_actions"]
        choice = rows[0]
        snap = _ok(client, match_id, choice, tokens)
        last = choice["science_id"] == EXPEDITION
        for _ in range(pd.cost(choice["science_id"]) - (1 if last else 0)):
            snap = _round(client, match_id, tokens, actor)
        if last:
            return snap


def test_full_path_wins_once_and_the_match_stays_finished(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    _found_capital(client, match_id, tokens[0])
    snap = _play_to_expedition(client, match_id, tokens)
    assert "match_result" not in snap
    assert snap["turn_state"]["turn_number"] == 1 + sum(pd.cost(i) for i in pd.ids()) - 1
    assert _progress(snap, 1)["completed_progress_ids"] == []  # separate research
    projects = {
        a["project_id"]
        for a in _get_legal(client, match_id, 0, token=tokens[0], selected_city_id=1).json()["actions"]
    }
    assert projects == set(cpd.ids())  # only working content, nothing from old unlock rows

    won = _ok(client, match_id, _end_turn(0), tokens)
    assert won["match_result"] == {
        "winner_id": 0, "reason": EXPEDITION, "revision": won["revision"]
    }
    events = file_store.read_events(match_id)
    assert [e["action_type"] for e in events[-4:]] == [
        "science_progress", "science_completed", "end_turn", "match_finished"
    ]
    assert events[-1]["winner_id"] == 0 and events[-1]["index"] == len(events) - 1

    unit = next(u for u in won["units"] if u["owner_id"] == 1)
    for action in [
        _end_turn(0), _end_turn(1), _research(1, "stone_tools"), _set_prod(0, 1, "build:hearth"),
        _move(1, unit["id"], unit["position"], [0, 0]),
        {"schema_version": 1, "action_type": "found_city", "actor_id": 1,
         "unit_id": unit["id"], "position": unit["position"]},
        {"schema_version": 1, "action_type": "attack_unit", "actor_id": 1,
         "attacker_id": unit["id"], "defender_id": 2},
    ]:
        _assert_reject(_post(client, match_id, action, tokens[action["actor_id"]]), "match_finished")
    assert file_store.read_events(match_id) == events

    # A restarted server and reconnecting seats read the same stored result.
    with TestClient(app) as again:
        assert again.get(f"/v1/matches/{match_id}").json()["snapshot"] == won
        for actor in (0, 1):
            body = _get_legal(again, match_id, actor, token=tokens[actor]).json()
            assert body["actions"] == [] and "research_actions" not in body
        listed = again.get("/v1/matches?status=finished").json()["matches"]
        assert [m["match_id"] for m in listed] == [match_id]
        assert listed[0]["match_result"] == won["match_result"]
        assert again.get("/v1/matches?status=ongoing").json()["matches"] == []


def test_the_other_player_can_win(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    snap = file_store.read_snapshot(match_id)
    ps = ProgressState.from_snapshot_dict(snap["progress_state"])
    for i in pd.ids():
        if i != EXPEDITION:
            ps = ps.with_progress_id_completed(1, i)
    ps = ps.with_science_progress_added(1, EXPEDITION, pd.cost(EXPEDITION) - 1)
    snap["progress_state"] = ps.to_snapshot_dict()
    snap["cities"] = [{"id": 1, "owner_id": 1, "position": [3, 3], "name": "Capital",
                       "current_project": None, "building_ids": ["palace"],
                       "population": 1, "food_stored": 0, "locked_tiles": []}]
    snap["next_city_id"] = 2
    file_store.write_snapshot(match_id, snap)
    _ok(client, match_id, _end_turn(0), tokens)
    _ok(client, match_id, _research(1, EXPEDITION), tokens)
    won = _ok(client, match_id, _end_turn(1), tokens)
    assert won["match_result"]["winner_id"] == 1


# ---------------------------------------------------------------- giving up


def _give_up(actor: int, **extra) -> dict:
    return {"schema_version": 1, "action_type": "give_up", "actor_id": actor, **extra}


def _host_token(match_id: str) -> str:
    return file_store.read_meta(match_id)["host_token"]


@pytest.mark.parametrize("own_turn", [True, False])
@pytest.mark.parametrize("quitter", [0, 1])
def test_giving_up_hands_the_match_to_the_opponent(
    client: TestClient, quitter: int, own_turn: bool
) -> None:
    match_id, tokens, _ = _start_world_match(client)
    before = _found_capital(client, match_id, tokens[0])
    before = file_store.read_snapshot(match_id)
    if own_turn != (quitter == 0):
        before = _ok(client, match_id, _end_turn(0), tokens)
    count = len(file_store.read_events(match_id))

    ended = _ok(client, match_id, _give_up(quitter), tokens)
    revision = before["revision"] + 1
    result = {"winner_id": 1 - quitter, "reason": "gave_up", "revision": revision}
    # Nothing but the result: cities, units and the turn are as they were.
    assert ended == {**before, "revision": revision, "match_result": result}
    events = file_store.read_events(match_id)[count:]
    assert [e["action_type"] for e in events] == ["give_up", "match_finished"]
    assert events[0]["actor_id"] == quitter and events[1]["winner_id"] == 1 - quitter
    assert [e["index"] for e in events] == [count, count + 1]
    assert {e["revision"] for e in events} == {revision}

    # Repeated, by the other player, by the host, and ordinary play: all refused.
    for action, token in [
        (_give_up(quitter), tokens[quitter]), (_give_up(1 - quitter), tokens[1 - quitter]),
        (_give_up(1 - quitter), _host_token(match_id)),
        (_end_turn(0), tokens[0]), (_end_turn(1), tokens[1]),
    ]:
        _assert_reject(_post(client, match_id, action, token), "match_finished")
    with TestClient(app) as again:
        assert again.get(f"/v1/matches/{match_id}").json()["snapshot"] == ended
        listed = again.get("/v1/matches?status=finished").json()["matches"]
        assert [(m["match_id"], m["match_result"]) for m in listed] == [(match_id, result)]
        assert again.get("/v1/matches?status=ongoing").json()["matches"] == []


def test_only_ones_own_player_can_give_up(client: TestClient) -> None:
    match_id, tokens, _ = _start_world_match(client)
    before = file_store.read_snapshot(match_id)
    for action, token, reason in [
        (_give_up(0), tokens[1], "seat_not_allowed"),
        (_give_up(1), tokens[0], "seat_not_allowed"),
        (_give_up(0), None, "missing_seat_token"),
        (_give_up(0), "st_wrong", "invalid_seat_token"),
        (_give_up(7), _host_token(match_id), "seat_not_allowed"),
        (_give_up(True), tokens[1], "malformed_action"),
        (_give_up(0, schema_version=2), tokens[0], "unsupported_schema_version"),
        # Other actions still belong to the player whose turn it is.
        (_end_turn(1), tokens[1], "not_current_player"),
    ]:
        _assert_reject(_post(client, match_id, action, token), reason)
    assert file_store.read_snapshot(match_id) == before


@pytest.mark.parametrize("actor", [0, 1])
def test_the_host_credential_gives_up_for_the_named_player(client: TestClient, actor: int) -> None:
    """One-PC debug plays both sides with the host credential."""
    match_id, _, _ = _start_world_match(client)
    body = _post(client, match_id, _give_up(actor), _host_token(match_id)).json()
    assert body["snapshot"]["match_result"]["winner_id"] == 1 - actor


def test_giving_up_needs_a_running_match_of_two(client: TestClient) -> None:
    staging = client.post("/v1/matches", json={"match_kind": "world_map"}).json()
    _assert_reject(
        _post(client, staging["match_id"], _give_up(0), staging["host_token"]), "match_not_ongoing"
    )
    match_id, tokens, _ = _start_world_match(client)
    snap = file_store.read_snapshot(match_id)
    snap["turn_state"]["players"] = [0, 1, 2]
    file_store.write_snapshot(match_id, snap)
    _assert_reject(_post(client, match_id, _give_up(0), tokens[0]), "not_a_two_player_match")


def test_simultaneous_actions_leave_one_result(client: TestClient) -> None:
    """Both give up while the current player also ends the turn."""
    match_id, tokens, _ = _start_world_match(client)
    replies: list[dict] = []
    start = threading.Barrier(6)

    def send(action: dict) -> None:
        start.wait()
        replies.append(_post(client, match_id, action, tokens[action["actor_id"]]).json())

    threads = [
        threading.Thread(target=send, args=(a,))
        for a in [_give_up(0), _give_up(1), _end_turn(0)] * 2
    ]
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    won = [r for r in replies if r["accepted"] and r["event"]["action_type"] == "give_up"]
    assert len(replies) == 6 and len(won) == 1
    assert file_store.read_snapshot(match_id) == won[0]["snapshot"]
    events = file_store.read_events(match_id)
    assert [e["index"] for e in events] == list(range(len(events)))
    assert [e["action_type"] for e in events].count("match_finished") == 1
