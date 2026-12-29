"""One Basic Warrior, from one definition to a game-ready package (basic-warrior-chain-v1).

A thin entry over the existing chain; it owns no provider code and no barrier:
`render_prompts.render_definition` builds the prompt, `python -m tools.assetgen`
plans, submits and polls, `count_triangles` checks the body, and `bw_prepare.gd`
writes the rig import. One package holds ONE warrior for ONE scenario, reused by
every warrior unit in it.

Offline and free:
    warrior.py check  <definition.json>             validate and print the prompt
    warrior.py lock   <definition.json>             create the package, lock definition and prompt
    warrior.py plan   <package> [--confirm-visual-review]
                                                    what is saved, what is next, dry run of the next job
    warrior.py reuse  <package> <image|mesh|rig> <file> --source TEXT
                                                    store an already paid output instead of buying it again
    warrior.py import <package> --godot <exe>       humanoid import and the game manifest

Paid or network, never without the owner's approval:
    warrior.py approve-budget <package> --meshy-credits N --uthana-usd N --approved-by WHO --approval TEXT
    warrior.py submit <package> <image|mesh|rig> --confirm-plan <sha256> [--confirm-visual-review]
    warrior.py fetch  <package> <image|mesh|rig>    poll the recorded job and store its output

A step whose output is saved, or that already has a job, is never submitted again.
<package> is a directory under game/artifacts/basic_warriors/ (or just its name).
"""
from __future__ import annotations

import argparse
import contextlib
import hashlib
import io
import json
import re
import shutil
import subprocess
import sys
from datetime import date
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[1]
sys.path[:0] = [str(HERE), str(REPO), str(REPO / "server")]

import count_triangles  # noqa: E402
import render_prompts  # noqa: E402
import run_assetgen_with_project_env as project_env  # noqa: E402
from app.domain.content import unit_definitions  # noqa: E402
from tools.assetgen import cli  # noqa: E402

VERSION = "basic-warrior-chain-v1"
PACKAGES = REPO / "game" / "artifacts" / "basic_warriors"
STEPS = ("image", "mesh", "rig")
#: Which downloaded artifact of a job is the step's output.
OUTPUT_KIND = {"image": "image", "mesh": "model_glb", "rig": "rigged_character_glb"}
UNIT_ID = re.compile(r"^bw_[a-z0-9_]{3,60}$")
#: Stats belong to the unit definition, so a warrior definition may not carry any.
STAT_KEYS = {"gameplay_stats", "stats", "hp", "max_hp", "combat_strength", "melee_strength", "max_movement", "movement", "production_cost"}


class Refused(Exception):
    pass


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def write_json(path: Path, value: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes((json.dumps(value, indent=2, ensure_ascii=False) + "\n").encode("utf-8"))


# ------------------------------------------------------------------ definition


def read_definition(path: Path) -> tuple[dict, dict]:
    """The definition and its rendered prompt, or a refusal."""
    d = json.loads(path.read_text(encoding="utf-8"))
    if not UNIT_ID.match(str(d.get("unit_id", ""))):
        raise Refused(f"unit_id must match {UNIT_ID.pattern}")
    if not str(d.get("name", "")).strip():
        raise Refused("name is missing")
    stats = sorted(STAT_KEYS & (set(d) | set(d.get("fields", {}))))
    if stats:
        raise Refused(f"{stats}: stats come from the unit definition, not from a warrior's appearance")
    if not unit_definitions.is_melee_combatant(str(d.get("unit_type", ""))):
        raise Refused(f"unit_type {d.get('unit_type')!r} is not a decided melee unit")
    try:
        rendered = render_prompts.render_definition(d)
    except (render_prompts.UnresolvedPlaceholder, KeyError) as e:
        raise Refused(f"prompt: {e}") from e
    if "cost_estimates" not in rendered["contract"]:
        raise Refused(f"the chain needs template {render_prompts.CURRENT_TEMPLATE} or later")
    return d, rendered


# --------------------------------------------------------------------- package


class Package:
    def __init__(self, directory: Path):
        self.dir = directory
        self.record_path = directory / "package.json"
        if not self.record_path.is_file():
            raise Refused(f"no locked package at {directory}; run `lock` first")
        self.record = json.loads(self.record_path.read_text(encoding="utf-8"))
        for name in ("definition", "prompt"):
            entry = self.record[name]
            if sha(directory / entry["file"]) != entry["sha256"]:
                raise Refused(f"{entry['file']} no longer matches its lock; make a new unit_id instead")
        for step, entry in self.record["outputs"].items():
            path = directory / entry["file"]
            if not path.is_file() or sha(path) != entry["sha256"]:
                raise Refused(f"saved {step} is missing or changed: {path}; restore it, nothing is bought again")

    @property
    def unit_id(self) -> str:
        return self.record["unit_id"]

    @property
    def provider(self) -> dict:
        return self.record["provider_parameters"]

    def save(self) -> None:
        write_json(self.record_path, self.record)

    def output(self, step: str) -> Path | None:
        entry = self.record["outputs"].get(step)
        return self.dir / entry["file"] if entry else None

    def next_step(self) -> str | None:
        return next((s for s in STEPS if s not in self.record["outputs"]), None)

    def target(self, step: str, suffix: str) -> Path:
        return self.dir / {
            "image": f"images/{self.unit_id}__image{suffix}",
            "mesh": f"meshes/{self.unit_id}__body{suffix}",
            "rig": f"rigs/{self.unit_id}{suffix}",
        }[step]


def package_dir(name: str) -> Path:
    path = Path(name)
    return path if path.is_absolute() or path.is_dir() else PACKAGES / name


def lock(definition_path: Path, directory: Path | None = None) -> Package:
    d, rendered = read_definition(definition_path)
    directory = directory or PACKAGES / d["unit_id"]
    raw = definition_path.read_bytes()
    prompt = rendered["text"].encode("utf-8")
    if (directory / "package.json").exists():
        package = Package(directory)
        if (package.record["definition"]["sha256"], package.record["prompt"]["sha256"]) != (
            hashlib.sha256(raw).hexdigest(), hashlib.sha256(prompt).hexdigest()):
            raise Refused(f"{d['unit_id']} is already locked with another definition or template; use a new unit_id")
        return package
    directory.mkdir(parents=True, exist_ok=True)
    (directory / "definition.json").write_bytes(raw)
    (directory / "prompt.txt").write_bytes(prompt)
    contract = rendered["contract"]
    write_json(directory / "package.json", {
        "chain_version": VERSION,
        "unit_id": d["unit_id"],
        "name": d["name"],
        "locked_on": date.today().isoformat(),
        "status": "MVP chain. The grip is not certified; the visual result is the owner's to judge.",
        "definition": {"file": "definition.json", "sha256": hashlib.sha256(raw).hexdigest()},
        "prompt": {"file": "prompt.txt", "sha256": hashlib.sha256(prompt).hexdigest()},
        "template": rendered["template"],
        "shared_contract": rendered["shared_contract"],
        "unit_definition_at_lock": {
            "source": "server/app/domain/content/unit_definitions.py",
            "note": "Recorded, not chosen here. Appearance never changes a stat.",
            "values": unit_definitions.get_definition(d["unit_type"]),
        },
        "field_roles": contract["field_roles"],
        "provider_parameters": contract["provider_parameters"],
        "triangle_tolerance": contract["triangle_tolerance"],
        "cost_estimates": contract["cost_estimates"],
        "budget": None,
        "jobs": {},
        "outputs": {},
    })
    return Package(directory)


# ------------------------------------------------------------------- provider


def assetgen_arguments(package: Package, step: str, *, reviewed: bool) -> list[str]:
    """The existing CLI command for a step, every setting explicit."""
    if step == "image":
        p = package.provider["character_image"]
        return ["character-image", "--prompt-file", str(package.dir / "prompt.txt"),
                "--prompt-version", f"{package.record['template']['version']}/{package.unit_id}",
                "--ai-model", p["ai_model"], "--aspect-ratio", p["aspect_ratio"], "--pose-mode", p["pose_mode"]]
    if step == "mesh":
        p = package.provider["character_3d"]
        return ["character-3d", "--image", str(package.output("image")),
                "--model-type", p["model_type"], "--ai-model", p["ai_model"],
                "--target-polycount", str(p["target_polycount"]), "--pose-mode", p["pose_mode"],
                *(["--confirm-visual-review"] if reviewed else [])]
    return ["autorig", str(package.output("mesh")), "--name", package.unit_id]


def committed(package: Package, currency: str) -> float:
    estimates = package.record["cost_estimates"]
    return sum(
        float(job["consumed"] if job.get("consumed") is not None else job["estimate"])
        for step, job in package.record["jobs"].items()
        if estimates[step]["currency"] == currency
    )


def require_budget(package: Package, step: str) -> dict:
    budget = package.record["budget"]
    if not budget:
        raise Refused("no approved budget in this package; the owner approves one with `approve-budget`")
    estimate = package.record["cost_estimates"][step]
    left = float(budget[estimate["currency"]]) - committed(package, estimate["currency"])
    if float(estimate["amount"]) > left + 1e-9:
        raise Refused(f"{step} needs {estimate['amount']} {estimate['currency']}, {left:g} left of the approved budget")
    return estimate


def require_ready(package: Package, step: str) -> None:
    if step in package.record["outputs"]:
        raise Refused(f"{step} is already saved and is reused; nothing to buy")
    if step in package.record["jobs"]:
        raise Refused(f"{step} already has job {package.record['jobs'][step]['job_id']}; use `fetch`, not a new job")
    if step != package.next_step():
        raise Refused(f"{package.next_step()} comes before {step}")


def _json_documents(text: str) -> list[dict]:
    decoder, found, at = json.JSONDecoder(), [], 0
    while (start := text.find("{", at)) >= 0:
        try:
            value, at = decoder.raw_decode(text, start)
            found.append(value)
        except json.JSONDecodeError:
            at = start + 1
    return found


def _captured(call) -> tuple[int, list[dict]]:
    buffer = io.StringIO()
    try:
        with contextlib.redirect_stdout(buffer):
            code = int(call() or 0)
    finally:
        print(buffer.getvalue(), end="")
    return code, _json_documents(buffer.getvalue())


def submit(package: Package, step: str, confirm_plan: str, *, reviewed: bool) -> int:
    require_ready(package, step)
    estimate = require_budget(package, step)
    arguments = [*assetgen_arguments(package, step, reviewed=reviewed), "--submit", "--confirm-plan", confirm_plan]
    # `--opt-in` applies to this process only; every assetgen barrier still decides.
    code, documents = _captured(lambda: project_env.main(["--opt-in", "--", "--live", *arguments]))
    job_id = next((d["job_id"] for d in documents if d.get("job_id")), None)
    if job_id:
        package.record["jobs"][step] = {"job_id": job_id, "estimate": estimate["amount"], "consumed": None}
        package.save()
    elif code == 0:
        code = 5
    if code and not job_id:
        print("No job id came back. Look at `python -m tools.assetgen list` before anything else; "
              "assetgen refuses a second submission of the same plan.", file=sys.stderr)
    return code


def fetch(package: Package, step: str) -> int:
    job = package.record["jobs"].get(step)
    if not job:
        raise Refused(f"{step} has no recorded job")
    code, documents = _captured(
        lambda: project_env.main(["--", "--live", "poll", job["job_id"], "--no-ingest-rig"]))
    report = next((d for d in documents if d.get("job_id") == job["job_id"]), None)
    if code or not report or report.get("status") != "DOWNLOADED":
        return code or 5
    job["consumed"] = report.get("reported_credits")
    package.save()
    kind = OUTPUT_KIND[step]
    chosen = next((a for a in report["artifacts"] if str(a["kind"]).startswith(kind)), None)
    if chosen is None:
        raise Refused(f"job {job['job_id']} has no {kind} output; kinds: {[a['kind'] for a in report['artifacts']]}")
    store(package, step, REPO / chosen["relative_path"], f"assetgen job {job['job_id']}")
    return 0


# -------------------------------------------------------------------- outputs


def store(package: Package, step: str, source: Path, origin: str) -> None:
    """Copy one step's output into the package after checking what it is."""
    if step != package.next_step():
        raise Refused(f"cannot store {step}: next step is {package.next_step()}")
    entry: dict = {"origin": origin}
    if step == "image":
        if source.suffix.lower() not in {".png", ".jpg", ".jpeg"}:
            raise Refused(f"not an image: {source}")
    else:
        counted = count_triangles.count(source)
        target = int(package.provider["character_3d"]["target_polycount"])
        if abs(counted["triangles"] - target) > target * float(package.record["triangle_tolerance"]):
            raise Refused(f"{counted['triangles']} triangles is not a ~{target} body; not accepted and not decimated here")
        if counted["skinned"] != (step == "rig"):
            raise Refused(f"{step} must be {'rigged' if step == 'rig' else 'unrigged'}: {source}")
        entry.update({"triangles": counted["triangles"], "requested_triangles": target})
    destination = package.target(step, source.suffix.lower())
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, destination)
    package.record["outputs"][step] = {
        "file": destination.relative_to(package.dir).as_posix(), "sha256": sha(destination), **entry}
    package.save()
    print(f"saved {step}: {destination} ({entry})")


def write_game_manifest(package: Package) -> Path:
    """The manifest the game's figure module reads: one slot, every warrior."""
    rig = "res://" + package.output("rig").resolve().relative_to(REPO / "game").as_posix()
    path = package.dir / "game_manifest.json"
    write_json(path, {
        "package_version": VERSION,
        "note": "One warrior for one scenario, used by every warrior unit. Read-only for the game; no provider access.",
        "slots": [{
            "unit_id": package.unit_id,
            "label": package.record["name"],
            "rig": rig,
            "grip_blocker": "MVP grip, not certified",
            "triangles": package.record["outputs"]["rig"]["triangles"],
        }],
    })
    return path


def import_package(package: Package, godot: str) -> int:
    if package.output("rig") is None:
        raise Refused("no rig saved yet")
    manifest = write_game_manifest(package)
    rig = "res://" + package.output("rig").resolve().relative_to(REPO / "game").as_posix()
    base = [godot, "--headless", "--path", str(REPO / "game")]
    for extra in (["--import"],
                  ["-s", "res://dev/basic_warrior_demo/bw_prepare.gd", "--", f"--write-rig-import={rig}"],
                  ["--import"]):
        code = subprocess.run([*base, *extra], check=False).returncode
        if code:
            print(f"godot {extra} exited {code}", file=sys.stderr)
            return code
    print("ready. Start the client with:\n"
          f'  $env:EOM_BASIC_WARRIOR_MODELS="1"; $env:EOM_BASIC_WARRIOR_PACKAGE="res://{manifest.resolve().relative_to(REPO / "game").as_posix()}"')
    return 0


def plan(package: Package, *, reviewed: bool = False) -> int:
    """Offline. Saved steps are reused; the next one is dry-run through assetgen."""
    step = package.next_step()
    print(json.dumps({
        "package": str(package.dir),
        "template": package.record["template"]["version"],
        "saved_and_reused": sorted(package.record["outputs"], key=STEPS.index),
        "jobs": package.record["jobs"],
        "budget": package.record["budget"] or "NOT APPROVED",
        "next": step or "nothing to generate; run `import`",
        "estimate": package.record["cost_estimates"][step] if step else None,
        "network_used": False,
    }, indent=2, ensure_ascii=False))
    if step is None:
        return 0
    if step in package.record["jobs"]:
        print(f"{step} is submitted; run `fetch`.")
        return 0
    code = cli.main(assetgen_arguments(package, step, reviewed=reviewed))
    if step == "mesh" and not reviewed:
        print("The mesh plan digest is shown once a person has checked the image: add --confirm-visual-review.")
    if step == "rig" and code == 0:
        code = cli.main(["provider-plan", str(package.output("mesh")), "--name", package.unit_id])
    return code


# ------------------------------------------------------------------------ CLI


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(prog="warrior.py", description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)
    for name in ("check", "lock"):
        sub.add_parser(name).add_argument("definition", type=Path)
    for name in ("plan", "import", "approve-budget", "submit", "fetch", "reuse"):
        sub.add_parser(name).add_argument("package")
    node = sub.choices
    for name in ("submit", "fetch", "reuse"):
        node[name].add_argument("step", choices=STEPS)
    node["reuse"].add_argument("file", type=Path)
    node["reuse"].add_argument("--source", required=True, help="where the output came from, e.g. a job id")
    node["import"].add_argument("--godot", required=True)
    node["submit"].add_argument("--confirm-plan", required=True)
    for name in ("plan", "submit"):
        node[name].add_argument("--confirm-visual-review", action="store_true", help="a person has checked the image")
    node["approve-budget"].add_argument("--meshy-credits", type=float, required=True)
    node["approve-budget"].add_argument("--uthana-usd", type=float, required=True)
    node["approve-budget"].add_argument("--approved-by", required=True)
    node["approve-budget"].add_argument("--approval", required=True, help="the approval in the owner's words")
    args = parser.parse_args(argv)
    try:
        if args.command == "check":
            print(read_definition(args.definition)[1]["text"])
            return 0
        if args.command == "lock":
            print(f"locked: {lock(args.definition).dir}")
            return 0
        package = Package(package_dir(args.package))
        if args.command == "plan":
            return plan(package, reviewed=args.confirm_visual_review)
        if args.command == "reuse":
            store(package, args.step, args.file, args.source)
            return 0
        if args.command == "import":
            return import_package(package, args.godot)
        if args.command == "submit":
            return submit(package, args.step, args.confirm_plan, reviewed=args.confirm_visual_review)
        if args.command == "fetch":
            return fetch(package, args.step)
        if package.record["budget"]:
            raise Refused("a budget is already approved for this package")
        package.record["budget"] = {
            "meshy_credits": args.meshy_credits, "uthana_usd": args.uthana_usd,
            "approved_by": args.approved_by, "approval": args.approval,
            "approved_on": date.today().isoformat(), "retries_allowed": 0}
        package.save()
        return 0
    except Refused as e:
        print(f"refused: {e}", file=sys.stderr)
        return 3


if __name__ == "__main__":
    sys.exit(main())
