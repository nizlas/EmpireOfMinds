"""Render the Basic Warrior image prompts from the locked definitions.

Version basic-warrior-render-prompts-v1.

    py -3.12 -I tools/basic_warrior/render_prompts.py <definitions dir> <prompts out dir>

Fills every {{field}} of the fixed template from the unit definition plus the
shared contract, refuses to write a prompt that still contains a placeholder or
whose definition is missing a field, and writes a lock manifest binding each
prompt to the SHA-256 of its definition, the template and the shared contract.
Writes nothing to any provider; the rendered file is what `character-image
--prompt-file` later sends.
"""
from __future__ import annotations

import hashlib
import json
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
TEMPLATE = HERE / "basic_warrior_image_prompt_v1.txt"
CONTRACT = HERE / "basic_warrior_shared_contract_v1.json"
PLACEHOLDER = re.compile(r"\{\{\s*([a-z_]+)\s*\}\}")
RENDER_VERSION = "basic-warrior-render-prompts-v1"


class UnresolvedPlaceholder(ValueError):
    pass


def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def render(template: str, values: dict[str, str]) -> str:
    missing = sorted({m.group(1) for m in PLACEHOLDER.finditer(template)} - set(values))
    if missing:
        raise UnresolvedPlaceholder(f"no value for {missing}")
    for name, value in values.items():
        if not isinstance(value, str) or not value.strip():
            raise UnresolvedPlaceholder(f"empty value for {name}")
    out = PLACEHOLDER.sub(lambda m: values[m.group(1)].strip(), template)
    if "{{" in out or "}}" in out:
        raise UnresolvedPlaceholder("a placeholder survived rendering")
    return out


def main(argv: list[str]) -> int:
    defs_dir, out_dir = Path(argv[0]), Path(argv[1])
    out_dir.mkdir(parents=True, exist_ok=True)
    template_bytes = TEMPLATE.read_bytes()
    contract_bytes = CONTRACT.read_bytes()
    template = template_bytes.decode("utf-8")
    contract = json.loads(contract_bytes)
    manifest = {
        "render_version": RENDER_VERSION,
        "template": {"path": "tools/basic_warrior/" + TEMPLATE.name, "sha256": sha256_bytes(template_bytes)},
        "shared_contract": {"path": "tools/basic_warrior/" + CONTRACT.name, "sha256": sha256_bytes(contract_bytes)},
        "units": [],
    }
    definitions = sorted(defs_dir.glob("bw_v1_*.json"))
    if len(definitions) != 5:
        print(f"refused: expected 5 definitions, found {len(definitions)}", file=sys.stderr)
        return 2
    for path in definitions:
        raw = path.read_bytes()
        d = json.loads(raw)
        values = dict(contract["fields"])
        values.update(d["fields"])
        try:
            text = render(template, values)
        except UnresolvedPlaceholder as e:
            print(f"refused {path.name}: {e}", file=sys.stderr)
            return 3
        prompt_path = out_dir / f"{d['unit_id']}__prompt.txt"
        prompt_path.write_bytes(text.encode("utf-8"))
        manifest["units"].append({
            "unit_id": d["unit_id"],
            "profile": d["profile"],
            "definition": {"file": path.name, "sha256": sha256_bytes(raw)},
            "prompt": {"file": prompt_path.name, "sha256": sha256_bytes(text.encode("utf-8")), "bytes": len(text.encode("utf-8"))},
            "prompt_version": f"{d['template_version']}/{d['unit_id']}",
        })
        print(f"rendered {prompt_path.name} ({len(text)} chars)")
    (out_dir / "prompt_lock_manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
