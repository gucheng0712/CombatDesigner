"""Replay the Phase 11 regression set in a clean copy of the working tree."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
EVIDENCE = ROOT / "docs/godot/evidence/phase11"
EVENTS = ("step=", "CONTACT ", "BOUNCE ", "CAST ", "RETURN ", "END ")


def invocation(name, work):
    if name == "phase10/sky":
        return name + "_check", ["--evidence-dir=" + str(work / "sky")]
    if not name.startswith("phase11/"):
        return name if name == "phase9/impact_camera" else name + "_check", []
    if name in ("phase11/iris", "phase11/assassin"):
        return "phase11/role_duel", ["--" + name.split("/")[1]]
    if name == "phase11/mage_air_duel_fire":
        return "phase11/mage_air_duel", ["--manual", "--fire"]
    if name.endswith("_manual"):
        return name[:-7], ["--manual"]
    return name, []


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("godot", type=Path, help="Path to the Godot editor binary")
    args = parser.parse_args()
    baseline = json.loads((EVIDENCE / "final-checks.json").read_text())
    parent = ROOT / "build/phase11"
    parent.mkdir(exist_ok=True, parents=True)
    work = Path(tempfile.mkdtemp(dir=parent, prefix="combat."))
    print("Logs:", work, flush=True)
    game = work / "game"
    shutil.copytree(ROOT / "combat-designer", game, ignore=shutil.ignore_patterns(".godot", ".DS_Store"))
    home = work / "home"
    home.mkdir()
    env = dict(os.environ, HOME=str(home), XDG_DATA_HOME=str(home), XDG_CONFIG_HOME=str(home),
               XDG_CACHE_HOME=str(home), APPDATA=str(home), LOCALAPPDATA=str(home))

    def run(name, *flags):
        log = work / (name.replace("/", "-") + ".log")
        with log.open("w") as out:
            result = subprocess.run([str(args.godot.resolve()), "--headless", "--path", str(game), *flags],
                                    env=env, stdout=out, stderr=subprocess.STDOUT, timeout=180)
        body = log.read_text(encoding="utf-8")
        if result.returncode or re.search(r"^(?:SCRIPT ERROR:|ERROR:|FAIL )", body, re.M):
            raise SystemExit(f"Failed {name}. See {log}")
        return body

    run("import", "--editor", "--import")
    counts, events = {}, {}
    for name in [*baseline["suites"], "phase11/mage_weave_check"]:
        script, options = invocation(name, work)
        body = run(name, "--fixed-fps", "60", "--script", f"res://tests/{script}.gd", "--", *options)
        result = re.search(r"\bchecks=(\d+) failures=0\b", body)
        if not result or int(result[1]) < baseline["suites"].get(name, 1):
            raise SystemExit(f"Incomplete checks in {name}")
        counts[name] = int(result[1])
        print(name, counts[name], flush=True)
        events[name] = [line for line in body.splitlines() if line.startswith(EVENTS)]

    for name, lines in events.items():
        if name.endswith("_manual") and (not lines or lines != events[name[:-7]]):
            raise SystemExit(f"Keyboard/mouse replay diverged in {name}")
    for role, video in baseline["videos"].items():
        name = "phase11/mage_final_duel" if role == "mage" else "phase11/" + role
        if events[name] != video["events"]:
            raise SystemExit(f"Combat events differ from recording for {role}")
        if hashlib.sha256((EVIDENCE / video["file"]).read_bytes()).hexdigest() != video["sha256"]:
            raise SystemExit(f"Recording hash mismatch for {role}")
    (work / "suites.json").write_text(json.dumps(counts, indent=2) + "\n")
    print(f"PASS suites={len(counts)} checks={sum(counts.values())} failures=0")


if __name__ == "__main__":
    main()
