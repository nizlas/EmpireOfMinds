"""Reading a running world match needs a credential: tests read with the host's."""

from __future__ import annotations

from fastapi.testclient import TestClient

from app.storage import file_store


def read(client: TestClient, match_id: str, what: str = "", **params):
    """GET the match, or a part of it such as "/events"."""
    token = file_store.read_meta(match_id)["host_token"]
    return client.get(
        f"/v1/matches/{match_id}{what}", params=params, headers={"X-Empire-Seat-Token": token}
    )
