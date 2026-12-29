"""Write the Basic Warrior package provenance (basic-warrior-provenance-v1).

    py -3.12 -I tools/basic_warrior/write_provenance.py

Reads the budget ledger and hashes every package file the demo or a later reuse
needs. No credentials or signed URLs are written.
"""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

P = Path(__file__).resolve().parents[2] / "game" / "artifacts" / "basic_warrior_v1"

STATUS = {
    "bw_v1_a_river_valley_militia": "rigged, in demo",
    "bw_v1_b_forest_hunter_warrior": "rigged, in demo",
    "bw_v1_c_highland_village_guard": "rigged, in demo",
    "bw_v1_d_dry_plains_wanderer": "FAILED: humanoid gate neutral_a_or_t_pose (arm span/height 0.80, between the A-pose 0.38-0.72 and T-pose 0.85-1.25 bands); not rigged, no retry",
    "bw_v1_e_coastal_work_warrior": "rigged, in demo",
}


def sha(p: Path) -> str:
    return hashlib.sha256(p.read_bytes()).hexdigest()


def main() -> None:
    ledger = json.loads((P / "budget_ledger.json").read_text(encoding="utf-8"))
    units: dict = {}
    for e in ledger["entries"]:
        reported = e["consumed"] is not None
        units.setdefault(e["unit_id"], {})[e["step"]] = {
            "job_id": e["job_id"],
            "cost": e["consumed"] if reported else e["estimate"],
            "cost_basis": "provider-reported" if reported else "worst-case estimate (Uthana reports no cost; the invoice decides)",
        }
    paths = (
        sorted(P.glob("images/*.png")) + sorted(P.glob("meshes/*/*")) + sorted(P.glob("rigs/*.glb"))
        + sorted(P.glob("rigs/*.jpg")) + sorted(P.glob("definitions/*.json")) + sorted(P.glob("prompts/*"))
        + [P / "animation" / "bw_shared_swing_library.res"]
    )
    files = {p.relative_to(P).as_posix(): sha(p) for p in paths if p.is_file()}
    prov = {
        "provenance_version": "basic-warrior-provenance-v1",
        "package_version": "basic-warrior-package-v1",
        "created_on": "2026-10-24",
        "status": STATUS,
        "units": units,
        "totals": {
            "meshy_credits": sum(u[s]["cost"] for u in units.values() for s in u if s != "rig"),
            "uthana_usd_worst_case": round(sum(u["rig"]["cost"] for u in units.values() if "rig" in u), 2),
        },
        "references": {
            "animation_source": "res://assets/prototype/3d/units/generated_warrior/uthana_a1/import_sources/a1_meshy_walking_source.glb",
            "club": "res://assets/prototype/3d/equipment/wooden_club/wooden_club.glb",
            "attachment": "res://presentation/world/generated_warrior_equipment.gd (MVP palm-socket fallback)",
        },
        "files_sha256": files,
        "note": "No credentials or signed URLs. Raw provider job folders stay under artifacts/assetgen/jobs/ in this worktree.",
    }
    (P / "provenance.json").write_text(json.dumps(prov, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(prov["totals"], len(files), "files")


if __name__ == "__main__":
    main()
