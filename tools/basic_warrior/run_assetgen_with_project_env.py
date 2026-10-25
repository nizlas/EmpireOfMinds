"""Run `python -m tools.assetgen` with the project's provider keys in THIS process only.

Copied from the C2t.5 experiment helper (c2t5-run-with-project-env-v1) for the
Basic Warrior MVP; version basic-warrior-run-with-project-env-v1. Only the repo
root depth changed.

The repository's documented credential path is the environment of the process
that runs the command (`secret_guard.load_credential` -> `os.environ`). The keys
live in the main checkout's git-ignored `.env`. This helper:

  * reads exactly `MESHY_API_KEY` and `UTHANA_API_KEY` from that file and nothing
    else (an `*_API_BASE` or an opt-in line in the file is ignored);
  * sets them in `os.environ` of this Python process, so they never appear on a
    command line, in a child process's argv, in a copied file or in output;
  * sets `EOM_ALLOW_PAID_PROVIDER_CALLS=1` for this process only when `--opt-in`
    is given (it is never read from the file);
  * disables HTTP and logging debug output;
  * runs the assetgen CLI of the experiment worktree in-process with the
    remaining arguments, whose own output is already scrubbed.

It never parses the file as shell code, never prints a value, and reports each
key only as present / absent / empty / same-as-the-example-placeholder.

Usage:
  py -3.12 run_assetgen_with_project_env.py [--opt-in] -- <assetgen arguments>
"""
from __future__ import annotations

import http.client
import logging
import os
import sys
from pathlib import Path

ENV_FILE = Path(r"C:\Users\nicla\development\EmpireOfMinds\.env")
EXAMPLE_FILE = Path(r"C:\Users\nicla\development\EmpireOfMinds\.env.example")
WANTED = ("MESHY_API_KEY", "UTHANA_API_KEY")
EXPERIMENT_ROOT = Path(__file__).resolve().parents[2]


def _parse(path: Path) -> dict[str, str]:
    """`NAME=value` lines only; comments and blanks skipped; never evaluated."""
    found: dict[str, str] = {}
    if not path.is_file():
        return found
    for raw in path.read_text(encoding="utf-8-sig").splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if line.startswith("export "):
            line = line[len("export "):].lstrip()
        if "=" not in line:
            continue
        name, _, value = line.partition("=")
        name = name.strip()
        if name not in WANTED:
            continue
        value = value.strip()
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "'\"":
            value = value[1:-1]
        else:
            value = value.split(" #", 1)[0].strip()
        found[name] = value
    return found


def main(argv: list[str]) -> int:
    opt_in = False
    if "--" in argv:
        split = argv.index("--")
        own, rest = argv[:split], argv[split + 1:]
    else:
        own, rest = [], argv
    if "--opt-in" in own:
        opt_in = True

    http.client.HTTPConnection.debuglevel = 0
    logging.disable(logging.DEBUG)

    values = _parse(ENV_FILE)
    placeholders = _parse(EXAMPLE_FILE)
    states = {}
    for name in WANTED:
        value = values.get(name)
        if value is None:
            states[name] = "absent"
        elif not value:
            states[name] = "empty"
        elif placeholders.get(name) and value == placeholders[name]:
            states[name] = "example-placeholder"
        else:
            states[name] = "present"
            os.environ[name] = value
    # Nothing else from the environment may redirect authenticated traffic.
    for name in ("MESHY_API_BASE", "UTHANA_API_BASE"):
        os.environ.pop(name, None)
    if opt_in:
        os.environ["EOM_ALLOW_PAID_PROVIDER_CALLS"] = "1"
    else:
        os.environ.pop("EOM_ALLOW_PAID_PROVIDER_CALLS", None)
    print(
        "[env] "
        + ", ".join(f"{k}: {v}" for k, v in states.items())
        + f" | opt-in for this process: {'set' if opt_in else 'not set'}",
        file=sys.stderr,
    )
    values.clear()

    sys.path.insert(0, str(EXPERIMENT_ROOT))
    from tools.assetgen import cli  # noqa: E402 - imported after the environment is prepared

    return int(cli.main(rest) or 0)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
