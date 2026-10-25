"""A signed artifact URL is a credential until it expires (C2t.5).

Meshy answers every image and model task with signed CDN URLs, and the job
manifest records output URLs. These tests prove the access part of such a URL
never reaches disk or output, while the download that needs it still works.
"""

from __future__ import annotations

import json
from pathlib import Path

from tools.assetgen.character_pipeline import build_character_image_request
from tools.assetgen.manifest import JobStatus
from tools.assetgen.orchestrator import JobOrchestrator
from tools.assetgen.providers import build_provider
from tools.assetgen.secret_guard import REDACTED, scrub, scrub_obj
from tools.assetgen.store import JobStore
from tools.assetgen.tests.authorization_support import granted_authorization, submit_authorized
from tools.assetgen.transport import HttpRequest, HttpResponse, RetryPolicy

MESHY_BASE = "https://api.meshy.test"
T2I_ENDPOINT = f"{MESHY_BASE}/openapi/v1/text-to-image"
SIGNED = (
    "https://assets.meshy.test/0a1b/tasks/task-t2i-1/output/image.png"
    "?Expires=1893456000&Signature=AbCdEf0123456789-_~xyz&Key-Pair-Id=K2EXAMPLEPAIR"
)


def test_signed_query_strings_are_redacted_and_the_path_is_kept():
    cases = {
        SIGNED: "https://assets.meshy.test/0a1b/tasks/task-t2i-1/output/image.png",
        "https://bucket.s3.amazonaws.com/a/b.glb?X-Amz-Algorithm=AWS4&X-Amz-Signature=deadbeef": "https://bucket.s3.amazonaws.com/a/b.glb",
        "https://storage.googleapis.com/b/o.glb?X-Goog-Signature=abc123&X-Goog-Expires=600": "https://storage.googleapis.com/b/o.glb",
        "https://cdn.example.test/x.png?sv=2024&sig=abcdef0123": "https://cdn.example.test/x.png",
        "https://cdn.example.test/x.png?token=abcdef0123": "https://cdn.example.test/x.png",
    }
    for url, kept in cases.items():
        out = scrub(f"download failed for {url} (HTTP 403)")
        assert out == f"download failed for {kept}?{REDACTED} (HTTP 403)", out
        assert "Signature" not in out and "sig=" not in out and "token=" not in out


def test_unsigned_urls_and_ordinary_queries_are_untouched():
    for url in (
        "https://uthana.com/motion/bundle/cgW3FTh9abKC/character.glb",
        "https://api.meshy.test/openapi/v1/text-to-image?page_num=1&page_size=10",
        "https://uthana.com/motion/bundle/x?name=/tmp/file.glb",
    ):
        assert scrub(url) == url


def test_nested_structures_are_scrubbed():
    payload = {"output_urls": {"image_view_1": {"url": SIGNED}}, "list": [SIGNED]}
    text = json.dumps(scrub_obj(payload))
    assert "Signature=" not in text and "Expires=" not in text and "Key-Pair-Id" not in text
    assert "assets.meshy.test/0a1b/tasks/task-t2i-1/output/image.png" in text


class _FakeTransport:
    def __init__(self) -> None:
        self.queues: dict[tuple[str, str], list[HttpResponse]] = {}
        self.calls: list[HttpRequest] = []

    def prime(self, method: str, url: str, *responses: HttpResponse) -> None:
        self.queues.setdefault((method.upper(), url), []).extend(responses)

    def send(self, request: HttpRequest) -> HttpResponse:
        self.calls.append(request)
        queue = self.queues.get((request.method.upper(), request.url))
        if not queue:
            raise AssertionError(f"unprimed request {request.method} {request.url}")
        return queue[0] if len(queue) == 1 else queue.pop(0)


def _json(status: int, payload: dict) -> HttpResponse:
    return HttpResponse(status=status, headers={"Content-Type": "application/json"}, body=json.dumps(payload).encode())


def test_poll_downloads_through_the_live_url_but_disk_never_holds_the_signature(monkeypatch, tmp_path):
    monkeypatch.setenv("MESHY_API_KEY", "msy_synthetic_test_key_000000000000000")
    monkeypatch.setenv("MESHY_API_BASE", MESHY_BASE)
    prompt = tmp_path / "prompt.txt"
    prompt.write_text("one full-body humanoid in a neutral A-pose\n", encoding="utf-8")
    transport = _FakeTransport()
    transport.prime("POST", T2I_ENDPOINT, _json(202, {"result": "task-t2i-1"}))
    transport.prime(
        "GET",
        f"{T2I_ENDPOINT}/task-t2i-1",
        _json(200, {"id": "task-t2i-1", "status": "SUCCEEDED", "progress": 100, "consumed_credits": 9, "image_urls": [SIGNED]}),
    )
    transport.prime("GET", SIGNED, HttpResponse(status=200, body=b"\x89PNG-bytes"))
    store = JobStore.create(repo_root=tmp_path, artifact_root=tmp_path / "artifacts")
    cache: dict = {}

    def factory(name: str):
        if name not in cache:
            cache[name] = build_provider(name, transport=transport, retry_policy=RetryPolicy(max_attempts=2, base_delay_s=0.0, max_delay_s=0.0), require_credential=False)
        return cache[name]

    orch = JobOrchestrator(store=store, provider_factory=factory, authorization=granted_authorization(), sleep=lambda _s: None)
    manifest = submit_authorized(orch, build_character_image_request(provider="meshy", prompt_path=prompt))
    final = orch.poll(manifest.job_id, interval_s=0.0)

    assert final.status == JobStatus.DOWNLOADED.value
    assert [c.url for c in transport.calls if c.method == "GET" and "assets.meshy.test" in c.url] == [SIGNED]
    assert (tmp_path / final.outputs[0].relative_path).read_bytes() == b"\x89PNG-bytes"
    assert final.outputs[0].source_url_host == "assets.meshy.test"
    for path in (tmp_path / "artifacts").rglob("*.json"):
        text = path.read_text(encoding="utf-8")
        assert "Signature=" not in text, path
        assert "Expires=" not in text, path
        assert "Key-Pair-Id" not in text, path
    on_disk = json.loads((store.job_dir(manifest.job_id) / "manifest.json").read_text(encoding="utf-8"))
    assert on_disk["output_urls"]["image_view_1"]["url"].endswith(f"image.png?{REDACTED}")
