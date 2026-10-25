"""Tests for the Basic Warrior prompt renderer and the locked package (offline)."""
from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path

import pytest

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import render_prompts  # noqa: E402

PACKAGE = HERE.parents[1] / "game" / "artifacts" / "basic_warrior_v1"


def test_unresolved_placeholder_is_refused():
    with pytest.raises(render_prompts.UnresolvedPlaceholder):
        render_prompts.render("A {{x}} and {{y}}", {"x": "1"})


def test_empty_value_is_refused():
    with pytest.raises(render_prompts.UnresolvedPlaceholder):
        render_prompts.render("A {{x}}", {"x": "  "})


def test_render_fills_every_field():
    assert render_prompts.render("A {{x}}.", {"x": " one "}) == "A one."


def test_template_covers_exactly_the_documented_fields():
    template = render_prompts.TEMPLATE.read_text(encoding="utf-8")
    names = {m.group(1) for m in render_prompts.PLACEHOLDER.finditer(template)}
    contract = json.loads(render_prompts.CONTRACT.read_text(encoding="utf-8"))
    for d in sorted((PACKAGE / "definitions").glob("bw_v1_*.json")):
        fields = set(json.loads(d.read_text(encoding="utf-8"))["fields"]) | set(contract["fields"])
        assert names == fields, d.name


def test_locked_prompts_match_their_manifest_and_have_no_placeholder():
    manifest = json.loads((PACKAGE / "prompts" / "prompt_lock_manifest.json").read_text(encoding="utf-8"))
    assert len(manifest["units"]) == 5
    assert manifest["template"]["sha256"] == hashlib.sha256(render_prompts.TEMPLATE.read_bytes()).hexdigest()
    for u in manifest["units"]:
        raw = (PACKAGE / "prompts" / u["prompt"]["file"]).read_bytes()
        assert hashlib.sha256(raw).hexdigest() == u["prompt"]["sha256"]
        assert b"{{" not in raw and b"}}" not in raw
        d = (PACKAGE / "definitions" / u["definition"]["file"]).read_bytes()
        assert hashlib.sha256(d).hexdigest() == u["definition"]["sha256"]


def test_definitions_keep_warrior_stats():
    for d in sorted((PACKAGE / "definitions").glob("bw_v1_*.json")):
        s = json.loads(d.read_text(encoding="utf-8"))["gameplay_stats"]
        assert (s["hp"], s["production_cost"], s["movement"], s["melee_strength"]) == (100, 40, 2, 20)
