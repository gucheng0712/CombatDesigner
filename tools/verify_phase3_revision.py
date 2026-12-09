"""Change a saved test copy while the previous play process is in the middle of a cut."""
import argparse
import json
from pathlib import Path
import shutil
import subprocess
import tempfile
import time


def run(engine, project, variant, restored, output):
    output.mkdir(parents=True, exist_ok=True)
    original = project / "samples/phase2/actions/playable/light_attack.tres"
    with tempfile.TemporaryDirectory(prefix="revision-", dir=project / "tests/phase3") as asset_dir, tempfile.TemporaryDirectory() as temp:
        asset = Path(asset_dir) / original.name
        scratch = Path(temp)
        shutil.copy2(original, asset)
        command = [str(engine), "--headless", "--fixed-fps", "60", "--path", str(project),
                   "res://tests/phase3/revision_probe.tscn", "--",
                   "--review-resource=res://" + asset.relative_to(project).as_posix(), "--probe-out=" + scratch.as_posix()]
        modes = ("record", "replay", "dodge-edited", "restore", "dodge-restored")
        for mode in modes:
            if mode == "restore":
                shutil.copyfile(restored,asset)
            log = output / (mode + ".log")
            with log.open("w", encoding="utf-8") as stream, subprocess.Popen(command + ["--probe-mode=" + mode], stdout=stream, stderr=subprocess.STDOUT) as process:
                try:
                    if mode == "record":
                        deadline = time.monotonic() + 45
                        while not (scratch / "in-flight.json").exists():
                            if process.poll() is not None or time.monotonic() > deadline:
                                raise RuntimeError(log.read_text(encoding="utf-8"))
                            time.sleep(.02)
                        replacement = asset.with_suffix(".tmp")
                        shutil.copyfile(variant, replacement)
                        replacement.replace(asset)
                        (scratch / "continue").touch()
                    if process.wait(timeout=60):
                        raise RuntimeError(log.read_text(encoding="utf-8"))
                finally:
                    if process.poll() is None: process.kill()
            if "ERROR:" in log.read_text(encoding="utf-8"):
                raise RuntimeError(log.read_text(encoding="utf-8"))
        for name in ["in-flight.json","recording.json"]+[mode+".json" for mode in modes]:
            shutil.copyfile(scratch/name, output/name)
    reports = [json.loads((output/(mode+".json")).read_text(encoding="utf-8")) for mode in ("record", "replay")]
    old, new = reports
    cold = json.loads((output/"restore.json").read_text(encoding="utf-8"))
    dodge = {}
    for mode in ("dodge-edited","dodge-restored"):
        steps = json.loads((output/(mode+".json")).read_text(encoding="utf-8"))["steps"]
        dodge[mode] = [(s["step"],e["frame"],s["actors"]["player"]["stamina"]) for s in steps for e in s["events"]
                       if e["kind"] == "input_consume" and e["rule"] == "dodge"]
    results = {}
    for r in reports:
        commits = [(s["step"],e["frame"]) for s in r["steps"] for e in s["events"] if e["kind"] == "transition" and e["id"] == "follow"]
        hits = [(s["step"],e["damage"]) for s in r["steps"] for e in s["events"] if e["kind"] == "hit"]
        results[r["mode"]] = dict(commits=commits, hits=hits, hud_window=r["hud_window"], rules_window=r["rules_window"], revision=r["revision"])
    checks = [results["record"]["commits"] == [(47,40)], results["replay"]["commits"] == [(48,41)],
              results["record"]["hits"] == [(22,8),(62,13)], results["replay"]["hits"] == [(22,8),(63,13)],
              old["hud_window"] == old["rules_window"] == 37, new["hud_window"] == new["rules_window"] == 41,
              new["revision"] != old["revision"] == new["recorded_revision"], "修订不一致" in new["hint"],
              cold["steps"] == old["steps"] and cold["revision"] == old["revision"] and "同修订" in cold["hint"],
              all(route == [(47,40,92)] for route in dodge.values()),
              json.loads((output/"in-flight.json").read_text(encoding="utf-8"))["state"]["behavior"] == "light_attack"]
    report = dict(passed=all(checks), checked=len(checks), runs=results, notice=new["hint"],
                  restored=cold["revision"],restored_steps=len(cold["steps"]),independent_dodge=dodge)
    (output/"verification.json").write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    return 0 if report["passed"] else 1


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("engine","project","variant","restored","output"):
        parser.add_argument("--"+name,type=Path,required=True)
    args = parser.parse_args()
    raise SystemExit(run(*(getattr(args,n).resolve() for n in ("engine","project","variant","restored","output"))))
