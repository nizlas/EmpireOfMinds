"""Offline tests for template v2 and the one-warrior chain. No provider access."""
from __future__ import annotations

import json
import struct
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import render_prompts  # noqa: E402
import warrior  # noqa: E402

EXAMPLE = warrior.HERE / "examples" / "bw_example_upland_raider.json"
V1 = warrior.REPO / "game" / "artifacts" / "basic_warrior_v1"


@pytest.fixture(autouse=True)
def no_paid_process(monkeypatch):
    def forbidden(argv):
        raise AssertionError(f"provider process started: {argv}")
    monkeypatch.setattr(warrior.project_env, "main", forbidden)


@pytest.fixture
def package(tmp_path):
    return warrior.lock(EXAMPLE, tmp_path / "pkg")


def definition(tmp_path, **changes):
    d = json.loads(EXAMPLE.read_text(encoding="utf-8"))
    d.update(changes)
    path = tmp_path / "definition.json"
    path.write_text(json.dumps(d), encoding="utf-8")
    return path


def glb(path, triangles, *, skinned):
    doc = {"asset": {"version": "2.0"}, "accessors": [{"count": triangles * 3}],
           "meshes": [{"primitives": [{"attributes": {"POSITION": 0}}]}],
           "nodes": [{"mesh": 0, **({"skin": 0} if skinned else {})}]}
    body = json.dumps(doc).encode()
    body += b" " * (-len(body) % 4)
    path.write_bytes(struct.pack("<4sII", b"glTF", 2, 20 + len(body)) + struct.pack("<II", len(body), 0x4E4F534A) + body)
    return path


def fill(package, tmp_path, *steps):
    for step in steps:
        if step == "image":
            source = tmp_path / "i.png"
            source.write_bytes(b"png")
        else:
            source = glb(tmp_path / f"{step}.glb", 6100, skinned=step == "rig")
        warrior.store(package, step, source, "test")


def test_v2_is_what_the_builder_renders():
    _, rendered = warrior.read_definition(EXAMPLE)
    assert rendered["template"]["version"] == render_prompts.CURRENT_TEMPLATE == "basic-warrior-template-v2"
    text = rendered["text"]
    assert "weather-beaten" in text and "not a townsperson" in text and "tunics included" in text
    assert "{{" not in text
    fields = {m.group(1) for m in render_prompts.PLACEHOLDER.finditer(render_prompts.TEMPLATES[render_prompts.CURRENT_TEMPLATE][0].read_text(encoding="utf-8"))}
    assert set(rendered["contract"]["field_roles"]) == fields - set(rendered["contract"]["fields"])


def test_the_general_builder_reproduces_the_locked_v1_prompts():
    for path in sorted((V1 / "definitions").glob("*.json")):
        d = json.loads(path.read_text(encoding="utf-8"))
        locked = (V1 / "prompts" / f"{d['unit_id']}__prompt.txt").read_bytes()
        assert render_prompts.render_definition(d)["text"].encode("utf-8") == locked


@pytest.mark.parametrize("changes", [
    {"gameplay_stats": {"hp": 200}}, {"unit_type": "settler"}, {"template_version": "latest"},
    {"unit_id": "../x"}, {"fields": {"body_build": "x"}},
])
def test_bad_definitions_are_refused(tmp_path, changes):
    with pytest.raises(warrior.Refused):
        warrior.read_definition(definition(tmp_path, **changes))


def test_lock_is_idempotent_and_refuses_a_changed_definition(package, tmp_path):
    assert warrior.lock(EXAMPLE, package.dir).record == package.record
    with pytest.raises(warrior.Refused, match="already locked"):
        warrior.lock(definition(tmp_path, name="Other"), package.dir)


def test_requests_carry_the_locked_provider_settings(package, tmp_path):
    fill(package, tmp_path, "image")
    args = warrior.cli.build_parser().parse_args(warrior.assetgen_arguments(package, "mesh", reviewed=False))
    request = warrior.cli.build_character_3d_request(
        provider="meshy", image_path=package.output("image"), parameters=warrior.cli._character_3d_overrides(args))
    sent = request.parameters
    assert (sent["model_type"], sent["ai_model"], sent["target_polycount"], sent["topology"], sent["texture_resolution"]) == (
        "smart-topology", "meshy-t2.5", 6000, "triangle", "2k")
    assert "should_remesh" not in sent
    assert not args.confirm_visual_review and not args.submit


def test_no_paid_step_without_budget_or_when_output_or_job_exists(package, tmp_path):
    with pytest.raises(warrior.Refused, match="no approved budget"):
        warrior.submit(package, "image", "digest", reviewed=False)
    package.record["budget"] = {"meshy_credits": 8, "uthana_usd": 0}
    with pytest.raises(warrior.Refused, match="needs 9"):
        warrior.submit(package, "image", "digest", reviewed=False)
    package.record["budget"]["meshy_credits"] = 100
    with pytest.raises(warrior.Refused, match="image comes before mesh"):
        warrior.submit(package, "mesh", "digest", reviewed=True)
    fill(package, tmp_path, "image")
    with pytest.raises(warrior.Refused, match="already saved"):
        warrior.submit(package, "image", "digest", reviewed=False)
    package.record["jobs"]["mesh"] = {"job_id": "j", "estimate": 15, "consumed": None}
    with pytest.raises(warrior.Refused, match="use `fetch`"):
        warrior.submit(package, "mesh", "digest", reviewed=True)


def test_submit_records_the_job_and_never_confirms_the_review_itself(package, tmp_path, monkeypatch):
    fill(package, tmp_path, "image")
    package.record["budget"] = {"meshy_credits": 15, "uthana_usd": 0.9}
    seen = []

    def fake(argv):
        seen.append(argv)
        print(json.dumps({"job_id": "meshy_job", "status": "SUBMITTED"}))
        return 0
    monkeypatch.setattr(warrior.project_env, "main", fake)
    assert warrior.submit(package, "mesh", "abc", reviewed=False) == 0
    assert seen[0][-3:] == ["--submit", "--confirm-plan", "abc"] and "--confirm-visual-review" not in seen[0]
    assert warrior.Package(package.dir).record["jobs"]["mesh"]["job_id"] == "meshy_job"


def test_high_poly_or_unrigged_results_are_refused(package, tmp_path):
    fill(package, tmp_path, "image")
    with pytest.raises(warrior.Refused, match="31000 triangles"):
        warrior.store(package, "mesh", glb(tmp_path / "x.glb", 31000, skinned=False), "test")
    fill(package, tmp_path, "mesh")
    with pytest.raises(warrior.Refused, match="must be rigged"):
        warrior.store(package, "rig", glb(tmp_path / "y.glb", 6000, skinned=False), "test")


def test_changed_saved_output_stops_instead_of_buying_again(package, tmp_path):
    fill(package, tmp_path, "image")
    package.output("image").write_bytes(b"other")
    with pytest.raises(warrior.Refused, match="nothing is bought again"):
        warrior.Package(package.dir)
