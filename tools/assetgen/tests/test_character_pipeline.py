"""The character chain (C2t.5): text-to-image, single-image-to-3D, pose_mode.

Same two rules as the other provider suites: count at the outbound boundary, and
assert exact refusal codes. Every transport here is fake and the socket tripwire
in `conftest.py` is armed, so nothing can reach a provider.
"""

from __future__ import annotations

import json
import struct
import zlib
from pathlib import Path

import pytest

from tools.assetgen import cli, command_risk
from tools.assetgen.capability import OperationClass
from tools.assetgen.character_pipeline import (
    CHARACTER_3D_PARAMETERS,
    CHARACTER_3D_SMART_TOPOLOGY_OVERRIDES,
    CHARACTER_IMAGE_PARAMETERS,
    CHARACTER_IMAGE_VISUAL_CHECKS,
    build_character_3d_request,
    build_character_image_request,
    preflight_character_image,
)
from tools.assetgen.errors import ErrorKind, ProviderError
from tools.assetgen.live_gate import LIVE_PROVIDER_MODE_REQUIRED, OPT_IN_ENV_VAR, OPT_IN_REQUIRED_VALUE, PAID_PROVIDER_OPT_IN_REQUIRED
from tools.assetgen.manifest import JobStatus
from tools.assetgen.orchestrator import JobOrchestrator
from tools.assetgen.provider_plan import (
    PLAN_DIGEST_KEY,
    build_meshy_character_3d_plan,
    build_meshy_character_image_plan,
    plan_digest,
)
from tools.assetgen.providers import build_provider
from tools.assetgen.providers.base import ImageInput, JobRequest, TaskType
from tools.assetgen.store import JobStore
from tools.assetgen.tests.authorization_support import granted_authorization, submit_authorized
from tools.assetgen.transport import HttpRequest, HttpResponse, RetryPolicy

MESHY_BASE = "https://api.meshy.test"
T2I_ENDPOINT = f"{MESHY_BASE}/openapi/v1/text-to-image"
I23D_ENDPOINT = f"{MESHY_BASE}/openapi/v1/image-to-3d"
FAKE_MESHY_KEY = "msy_synthetic_test_key_000000000000000"

PROMPT = "A stocky river-valley levy in a quilted vest, neutral A-pose, bare hands, five separated fingers."


# ---------------------------------------------------------------------- fixtures


def _png(path: Path, size: int) -> Path:
    """A structurally valid RGB PNG of `size` x `size` pixels, header readable by probe_image."""
    raw = b"".join(b"\x00" + b"\x7f\x7f\x7f" * size for _ in range(size))

    def chunk(tag: bytes, data: bytes) -> bytes:
        return struct.pack(">I", len(data)) + tag + data + struct.pack(">I", zlib.crc32(tag + data) & 0xFFFFFFFF)

    header = struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0)
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) + chunk(b"IDAT", zlib.compress(raw)) + chunk(b"IEND", b""))
    return path


@pytest.fixture
def prompt_file(tmp_path: Path) -> Path:
    path = tmp_path / "n1_prompt.txt"
    path.write_text(PROMPT + "\n", encoding="utf-8")
    return path


@pytest.fixture
def small_png(tmp_path: Path) -> Path:
    return _png(tmp_path / "small.png", 8)


@pytest.fixture
def reference_png(tmp_path: Path) -> Path:
    return _png(tmp_path / "reference.png", 512)


class FakeTransport:
    """Deterministic transport. Unprimed URLs are a test failure, not a call."""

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


class CountingTransport:
    """Counts at the real outbound boundary and answers nothing."""

    def __init__(self) -> None:
        self.sent: list[HttpRequest] = []

    def send(self, request: HttpRequest) -> HttpResponse:
        self.sent.append(request)
        raise AssertionError(f"an outbound request escaped: {request.method} {request.url}")


def json_response(status: int, payload: dict) -> HttpResponse:
    return HttpResponse(status=status, headers={"Content-Type": "application/json"}, body=json.dumps(payload).encode("utf-8"))


def meshy_adapter():
    return build_provider("meshy", transport=CountingTransport(), require_credential=False, base_url=MESHY_BASE)


def cli_run(argv: list[str], capsys) -> tuple[int, dict]:
    code = cli.main(argv)
    return code, json.loads(capsys.readouterr().out)


# ------------------------------------------------------------ request contracts


def test_image_request_body_matches_the_documented_text_to_image_contract(prompt_file):
    request = build_character_image_request(provider="meshy", prompt_path=prompt_file, prompt_version="c2t5-n1-prompt-v1")
    adapter = meshy_adapter()
    adapter.validate_request(request)
    described = adapter.describe_submission(request)
    body = described["body"]
    assert described["url"] == T2I_ENDPOINT
    assert body["ai_model"] == "gpt-image-2"
    assert body["prompt"] == PROMPT
    assert body["aspect_ratio"] == "3:4"
    assert body["pose_mode"] == "a-pose"
    assert body["remove_background"] is True
    assert "reference_image_urls" not in body and "image_url" not in body
    assert described["estimated_credits"] == 9
    assert request.label == "character_image"
    assert adapter.paid_operation_name(request) == "character_text_to_image"


def test_an_override_of_none_removes_a_default_key(prompt_file):
    request = build_character_image_request(provider="meshy", prompt_path=prompt_file, parameters={"pose_mode": None})
    assert "pose_mode" not in request.parameters
    assert request.parameters["aspect_ratio"] == CHARACTER_IMAGE_PARAMETERS["aspect_ratio"]


def test_an_empty_prompt_file_is_refused_before_any_request_exists(tmp_path):
    empty = tmp_path / "empty.txt"
    empty.write_text("   \n", encoding="utf-8")
    with pytest.raises(ValueError):
        build_character_image_request(provider="meshy", prompt_path=empty)


def test_pose_mode_is_accepted_only_where_the_documentation_lists_it(small_png, prompt_file):
    adapter = meshy_adapter()
    # documented: text-to-image and image-to-3d
    adapter.validate_request(build_character_image_request(provider="meshy", prompt_path=prompt_file))
    adapter.validate_request(build_character_3d_request(provider="meshy", image_path=small_png))
    # undocumented: image-to-image and multi-image-to-3d
    undocumented = (
        JobRequest(provider="meshy", task_type=TaskType.IMAGE_TO_IMAGE, model_version="nano-banana-pro", prompt_text="x", inputs=(ImageInput(order=0, role="ref", path=small_png),), parameters={"ai_model": "nano-banana-pro", "pose_mode": "a-pose"}),
        JobRequest(provider="meshy", task_type=TaskType.IMAGES_TO_3D, model_version="latest", inputs=(ImageInput(order=0, role="front", path=small_png),), parameters={"ai_model": "latest", "pose_mode": "a-pose"}),
    )
    for request in undocumented:
        with pytest.raises(ProviderError) as caught:
            adapter.validate_request(request)
        assert caught.value.kind is ErrorKind.INVALID_REQUEST
        assert "pose_mode" in str(caught.value)


def test_an_invalid_pose_mode_value_is_refused_before_spending(prompt_file):
    adapter = meshy_adapter()
    request = build_character_image_request(provider="meshy", prompt_path=prompt_file, parameters={"pose_mode": "sitting"})
    with pytest.raises(ProviderError) as caught:
        adapter.validate_request(request)
    assert caught.value.kind is ErrorKind.INVALID_REQUEST
    assert "sitting" in str(caught.value)


def test_remove_background_is_boolean_and_text_to_image_only(prompt_file, small_png):
    adapter = meshy_adapter()
    with pytest.raises(ProviderError):
        adapter.validate_request(build_character_image_request(provider="meshy", prompt_path=prompt_file, parameters={"remove_background": "yes"}))
    with pytest.raises(ProviderError):
        adapter.validate_request(build_character_3d_request(provider="meshy", image_path=small_png, parameters={"remove_background": True}))


def test_3d_request_body_matches_the_documented_image_to_3d_contract(reference_png):
    adapter = meshy_adapter()
    request = build_character_3d_request(provider="meshy", image_path=reference_png)
    adapter.validate_request(request)
    described = adapter.describe_submission(request)
    body = described["body"]
    assert described["url"] == I23D_ENDPOINT
    assert body["image_url"].startswith("<data-uri:character_reference:")
    assert body["pose_mode"] == "a-pose"
    assert body["should_remesh"] is True and body["target_polycount"] == 30000
    assert body["save_pre_remeshed_model"] is True
    assert body["enable_pbr"] is False and body["should_texture"] is True
    assert described["estimated_credits"] == 30
    assert adapter.paid_operation_name(request) == "character_image_to_3d"
    chained = build_character_3d_request(provider="meshy", image_path=reference_png, input_task_id="task-t2i-1")
    chained_body = adapter.describe_submission(chained)["body"]
    assert chained_body["input_task_id"] == "task-t2i-1"
    assert "image_url" not in chained_body


def test_the_image_preflight_separates_mechanical_from_visual(small_png, reference_png, tmp_path):
    small = preflight_character_image(small_png)
    assert small["upload_allowed"] is False
    assert small["blocking_checks"] == ["image_resolution"]
    good = preflight_character_image(reference_png)
    assert good["upload_allowed"] is True
    assert good["visual_checks_requiring_human"] == list(CHARACTER_IMAGE_VISUAL_CHECKS)
    missing = preflight_character_image(tmp_path / "nope.png")
    assert "image_exists" in missing["blocking_checks"]


# ------------------------------------------------------------------------ plans


def test_the_image_plan_binds_the_prompt_bytes_and_the_pose_mode(prompt_file, tmp_path):
    plan = build_meshy_character_image_plan(repo_root=tmp_path, prompt_path=prompt_file, prompt_version="v1")
    assert plan["executable"] is True
    assert plan["operation"] == "character_text_to_image"
    assert plan["operation_parameters"]["pose_mode"] == "a-pose"
    assert plan["operation_parameters"]["prompt_sha256"] == plan["input"]["sha256"]
    assert plan["cost"] == {"known": True, "value": 9, "unit": "credits", "note": plan["cost"]["note"]}
    assert plan["input_classification"]["role"] == "text_prompt_file"
    assert plan["local_steps_after_download"][0] == "download"
    assert plan["credentials"]["env_vars"] == ["MESHY_API_KEY"]
    assert plan_digest(plan) == plan[PLAN_DIGEST_KEY]

    edited = tmp_path / "edited.txt"
    edited.write_text(PROMPT + " Add a helmet.\n", encoding="utf-8")
    assert build_meshy_character_image_plan(repo_root=tmp_path, prompt_path=edited)[PLAN_DIGEST_KEY] != plan[PLAN_DIGEST_KEY]
    reposed = build_meshy_character_image_plan(repo_root=tmp_path, prompt_path=prompt_file, prompt_version="v1", parameters={"pose_mode": "t-pose"})
    assert reposed[PLAN_DIGEST_KEY] != plan[PLAN_DIGEST_KEY]


def test_the_image_plan_is_not_executable_for_a_contract_violation(prompt_file, tmp_path):
    plan = build_meshy_character_image_plan(repo_root=tmp_path, prompt_path=prompt_file, parameters={"pose_mode": "sitting"})
    assert plan["executable"] is False
    assert "provider_contract_validation" in plan["not_executable_because"]


def test_the_3d_plan_refuses_a_small_image_and_accepts_a_reviewed_one(small_png, reference_png, tmp_path):
    refused = build_meshy_character_3d_plan(repo_root=tmp_path, image_path=small_png)
    assert refused["executable"] is False
    assert "image_resolution" in refused["not_executable_because"]
    accepted = build_meshy_character_3d_plan(repo_root=tmp_path, image_path=reference_png, input_task_id="task-t2i-1")
    assert accepted["executable"] is True
    assert accepted["operation"] == "character_image_to_3d"
    assert accepted["operation_parameters"]["input_task_id"] == "task-t2i-1"
    assert accepted["cost"]["value"] == 30
    assert accepted["input"]["sha256"] == __import__("hashlib").sha256(reference_png.read_bytes()).hexdigest()
    unchained = build_meshy_character_3d_plan(repo_root=tmp_path, image_path=reference_png)
    assert unchained[PLAN_DIGEST_KEY] != accepted[PLAN_DIGEST_KEY]


# ------------------------------------------------------------------- registry


def test_both_commands_are_declared_paid_and_submit_gated():
    for command in ("character-image", "character-3d"):
        assert command_risk.COMMAND_RISK[command] is OperationClass.PAID_CREATE
        assert command in command_risk.PAID_ONLY_WITH_SUBMIT
        assert command_risk.PAID_COMMAND_PROVIDER[command] == "meshy"


# ------------------------------------------------------------------------- CLI


def test_cli_dry_runs_print_a_digest_and_send_nothing(monkeypatch, capsys, prompt_file, reference_png):
    transport = CountingTransport()
    monkeypatch.setattr(cli, "UrllibTransport", lambda: transport)

    code, payload = cli_run(["character-image", "--prompt-file", str(prompt_file), "--prompt-version", "v1"], capsys)
    assert code == 0
    assert payload["mode"] == "dry-run"
    assert payload["provider_plan"]["executable"] is True
    assert payload["confirm_with"] == f"--confirm-plan {payload['provider_plan'][PLAN_DIGEST_KEY]}"
    assert payload["plan"]["would_submit"] is False  # no credential configured in the suite

    code, payload = cli_run(["character-3d", "--image", str(reference_png)], capsys)
    assert code == 0
    assert payload["blocked"] == "AWAITING_HUMAN_VISUAL_CONFIRMATION"
    assert "provider_plan" not in payload, "no digest may be shown before the visual review"

    code, payload = cli_run(["character-3d", "--image", str(reference_png), "--confirm-visual-review"], capsys)
    assert code == 0
    assert payload["provider_plan"]["executable"] is True
    assert transport.sent == []


def test_cli_submit_without_the_barriers_sends_nothing(monkeypatch, capsys, prompt_file):
    transport = CountingTransport()
    monkeypatch.setattr(cli, "UrllibTransport", lambda: transport)
    monkeypatch.setenv("MESHY_API_KEY", FAKE_MESHY_KEY)

    code, payload = cli_run(["character-image", "--prompt-file", str(prompt_file), "--submit"], capsys)
    assert code == 4
    assert payload["error"] == LIVE_PROVIDER_MODE_REQUIRED

    monkeypatch.delenv(OPT_IN_ENV_VAR, raising=False)
    code, payload = cli_run(["--live", "character-image", "--prompt-file", str(prompt_file), "--submit"], capsys)
    assert code == 4
    assert payload["error"] == PAID_PROVIDER_OPT_IN_REQUIRED

    monkeypatch.setenv(OPT_IN_ENV_VAR, OPT_IN_REQUIRED_VALUE)
    code, payload = cli_run(["--live", "character-image", "--prompt-file", str(prompt_file), "--submit"], capsys)
    assert code == 4
    assert payload["error"] in {"PROVIDER_PLAN_CONFIRMATION_REQUIRED", "PROVIDER_PLAN_NOT_EXECUTABLE"}
    assert transport.sent == []


# ------------------------------------------------------------------ lifecycle


def test_text_to_image_lifecycle_against_a_fake_transport(monkeypatch, tmp_path, prompt_file):
    monkeypatch.setenv("MESHY_API_KEY", FAKE_MESHY_KEY)
    monkeypatch.setenv("MESHY_API_BASE", MESHY_BASE)
    transport = FakeTransport()
    transport.prime("POST", T2I_ENDPOINT, json_response(202, {"result": "task-t2i-1"}))
    transport.prime(
        "GET",
        f"{T2I_ENDPOINT}/task-t2i-1",
        json_response(200, {"id": "task-t2i-1", "status": "IN_PROGRESS", "progress": 50}),
        json_response(200, {"id": "task-t2i-1", "status": "SUCCEEDED", "progress": 100, "consumed_credits": 9, "image_urls": ["https://cdn.meshy.test/n1.png"]}),
    )
    transport.prime("GET", "https://cdn.meshy.test/n1.png", HttpResponse(status=200, body=b"\x89PNG-bytes"))
    store = JobStore.create(repo_root=tmp_path, artifact_root=tmp_path / "artifacts")
    cache: dict = {}

    def factory(name: str):
        if name not in cache:
            cache[name] = build_provider(name, transport=transport, retry_policy=RetryPolicy(max_attempts=2, base_delay_s=0.0, max_delay_s=0.0), require_credential=False)
        return cache[name]

    orch = JobOrchestrator(store=store, provider_factory=factory, authorization=granted_authorization(), sleep=lambda _s: None)
    request = build_character_image_request(provider="meshy", prompt_path=prompt_file, prompt_version="c2t5-n1-prompt-v1")
    manifest = submit_authorized(orch, request)
    assert manifest.provider_task_id == "task-t2i-1"
    sent = json.loads(transport.calls[0].body.decode("utf-8"))
    assert sent["pose_mode"] == "a-pose" and sent["prompt"] == PROMPT
    final = orch.poll(manifest.job_id, interval_s=0.0)
    assert final.status == JobStatus.DOWNLOADED.value
    assert final.reported_credits == 9
    assert final.prompt_version == "c2t5-n1-prompt-v1" and len(final.prompt_hash) == 64
    assert [ref.kind for ref in final.outputs] == ["image_view_1"]
    assert (tmp_path / final.outputs[0].relative_path).is_file()
    assert final.visual_status == "PENDING_USER_REVIEW"
    assert CHARACTER_3D_PARAMETERS["save_pre_remeshed_model"] is True


# ------------------------------------------------- Smart Topology (Basic Warrior v2)

SMART_6K = {**CHARACTER_3D_SMART_TOPOLOGY_OVERRIDES, "ai_model": "meshy-t2.5", "target_polycount": 6000}


def test_smart_topology_body_carries_the_locked_settings_and_no_remesh_fields(reference_png):
    adapter = meshy_adapter()
    request = build_character_3d_request(provider="meshy", image_path=reference_png, parameters=SMART_6K)
    adapter.validate_request(request)
    described = adapter.describe_submission(request)
    body = described["body"]
    assert body["model_type"] == "smart-topology"
    assert body["ai_model"] == "meshy-t2.5"
    assert body["target_polycount"] == 6000
    assert body["topology"] == "triangle"
    assert body["texture_resolution"] == "2k" and body["should_texture"] is True
    assert body["pose_mode"] == "a-pose"
    for absent in ("should_remesh", "save_pre_remeshed_model", "decimation_mode", "image_enhancement", "remove_lighting"):
        assert absent not in body
    assert described["estimated_credits"] == 15
    assert request.model_version == "meshy-t2.5"


@pytest.mark.parametrize(
    "change, fragment",
    [
        ({"ai_model": "latest"}, "explicit ai_model"),
        ({"ai_model": "meshy-6"}, "explicit ai_model"),
        ({"target_polycount": 31000}, "outside the documented meshy-t2.5 range"),
        ({"target_polycount": None}, "explicit target_polycount"),
        ({"topology": "quad"}, "only topology triangle"),
        ({"should_remesh": True}, "should_remesh"),
        ({"save_pre_remeshed_model": True}, "save_pre_remeshed_model"),
        ({"remove_lighting": True}, "remove_lighting"),
    ],
)
def test_smart_topology_refuses_a_silent_substitution_before_spending(reference_png, change, fragment):
    adapter = meshy_adapter()
    params = dict(SMART_6K)
    params.update(change)
    request = build_character_3d_request(provider="meshy", image_path=reference_png, parameters=params)
    with pytest.raises(ProviderError) as info:
        adapter.validate_request(request)
    assert info.value.kind == ErrorKind.INVALID_REQUEST
    assert fragment in str(info.value)


def test_smart_topology_models_are_refused_without_the_model_type(reference_png):
    request = build_character_3d_request(provider="meshy", image_path=reference_png, parameters={"ai_model": "meshy-t2.5"})
    with pytest.raises(ProviderError):
        meshy_adapter().validate_request(request)


def test_cli_smart_topology_plan_binds_the_settings(monkeypatch, capsys, reference_png):
    transport = CountingTransport()
    monkeypatch.setattr(cli, "UrllibTransport", lambda: transport)
    argv = ["character-3d", "--image", str(reference_png), "--model-type", "smart-topology",
            "--ai-model", "meshy-t2.5", "--target-polycount", "6000", "--confirm-visual-review"]
    code, payload = cli_run(argv, capsys)
    assert code == 0
    plan = payload["provider_plan"]
    assert plan["executable"] is True
    params = plan["operation_parameters"]
    assert params["model_type"] == "smart-topology" and params["ai_model"] == "meshy-t2.5"
    assert params["target_polycount"] == 6000 and "should_remesh" not in params
    _, standard = cli_run(["character-3d", "--image", str(reference_png), "--confirm-visual-review"], capsys)
    assert standard["provider_plan"][PLAN_DIGEST_KEY] != plan[PLAN_DIGEST_KEY]
    assert transport.sent == []


def test_smart_topology_serialized_request_reaches_the_wire(monkeypatch, tmp_path, reference_png):
    monkeypatch.setenv("MESHY_API_KEY", FAKE_MESHY_KEY)
    monkeypatch.setenv("MESHY_API_BASE", MESHY_BASE)
    transport = FakeTransport()
    transport.prime("POST", I23D_ENDPOINT, json_response(202, {"result": "task-st-1"}))
    store = JobStore.create(repo_root=tmp_path, artifact_root=tmp_path / "artifacts")
    adapter = build_provider("meshy", transport=transport, retry_policy=RetryPolicy(max_attempts=1, base_delay_s=0.0, max_delay_s=0.0), require_credential=False)
    orch = JobOrchestrator(store=store, provider_factory=lambda _n: adapter, authorization=granted_authorization(), sleep=lambda _s: None)
    request = build_character_3d_request(provider="meshy", image_path=reference_png, parameters=SMART_6K)
    manifest = submit_authorized(orch, request)
    assert manifest.provider_task_id == "task-st-1"
    assert manifest.provider_model_version == "meshy-t2.5"
    sent = json.loads(transport.calls[0].body.decode("utf-8"))
    assert sent["model_type"] == "smart-topology" and sent["ai_model"] == "meshy-t2.5"
    assert sent["target_polycount"] == 6000 and sent["topology"] == "triangle"
    assert sent["texture_resolution"] == "2k" and sent["pose_mode"] == "a-pose"
    assert sent["image_url"].startswith("data:image/png;base64,")
    assert "should_remesh" not in sent and "save_pre_remeshed_model" not in sent
