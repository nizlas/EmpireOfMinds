"""Basic Warrior batch budget ledger (version basic-warrior-budget-v1).

Approved by the owner on 2026-10-24: hard cap 195 Meshy credits and 4.50 USD at
Uthana; at most five image jobs, five mesh jobs (2K texture) and five rigs; no
paid retries, top-ups or subscriptions.

    py -3.12 -I budget_ledger.py check <step> <estimate>   # exit 0 only if it fits
    py -3.12 -I budget_ledger.py record <step> <unit_id> <job_id> <estimate> [consumed]
    py -3.12 -I budget_ledger.py show

<step> is image | mesh | rig. Meshy steps count credits, the rig step USD
(worst-case 0.90 per rig until the invoice says otherwise).
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

LEDGER = Path(__file__).resolve().parents[2] / "game" / "artifacts" / "basic_warrior_v1" / "budget_ledger.json"
CAPS = {"meshy_credits": 195.0, "uthana_usd": 4.50}
MAX_JOBS = {"image": 5, "mesh": 5, "rig": 5}
CURRENCY = {"image": "meshy_credits", "mesh": "meshy_credits", "rig": "uthana_usd"}


def load() -> dict:
    if LEDGER.exists():
        return json.loads(LEDGER.read_text(encoding="utf-8"))
    return {"version": "basic-warrior-budget-v1", "approved_on": "2026-10-24", "caps": CAPS,
            "max_jobs": MAX_JOBS, "retries_allowed": 0, "entries": []}


def spent(ledger: dict, currency: str) -> float:
    total = 0.0
    for e in ledger["entries"]:
        if CURRENCY[e["step"]] == currency:
            total += float(e["consumed"] if e.get("consumed") is not None else e["estimate"])
    return total


def main(argv: list[str]) -> int:
    ledger = load()
    cmd = argv[0]
    if cmd == "show":
        print(json.dumps({c: {"cap": CAPS[c], "committed": spent(ledger, c)} for c in CAPS}, indent=1))
        for e in ledger["entries"]:
            print(e)
        return 0
    step = argv[1]
    currency = CURRENCY[step]
    if cmd == "check":
        estimate = float(argv[2])
        jobs = sum(1 for e in ledger["entries"] if e["step"] == step)
        if jobs >= MAX_JOBS[step]:
            print(f"REFUSED: {step} already has {jobs} of {MAX_JOBS[step]} jobs")
            return 2
        left = CAPS[currency] - spent(ledger, currency)
        if estimate > left + 1e-9:
            print(f"REFUSED: {step} needs {estimate} {currency}, {left} left")
            return 2
        print(f"OK: {step} {estimate} {currency} fits, {left - estimate} left after it")
        return 0
    if cmd == "record":
        unit, job, estimate = argv[2], argv[3], float(argv[4])
        consumed = float(argv[5]) if len(argv) > 5 else None
        for e in ledger["entries"]:
            if e["step"] == step and e["unit_id"] == unit:
                e.update({"job_id": job, "estimate": estimate, "consumed": consumed})
                break
        else:
            ledger["entries"].append({"step": step, "unit_id": unit, "job_id": job, "estimate": estimate, "consumed": consumed})
        LEDGER.write_text(json.dumps(ledger, indent=2) + "\n", encoding="utf-8")
        print(f"recorded {step} {unit} {job}")
        return 0
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
