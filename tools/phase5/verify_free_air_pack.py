"""Replay all free-air cases from source and the untouched Windows PCK, then compare each tick."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile
from zipfile import ZipFile


ROOT = Path(__file__).resolve().parents[2]
EVIDENCE = ROOT / "docs/godot/evidence/phase5"
ENGINE = Path("D:/GitRepo/ProjectSNG/GD-SNG/bin/godot.windows.editor.x86_64.console.exe")
DRIVER = Path(__file__).resolve().with_name("free_air_trial.gd")


def digest(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest().upper()


def read(path):
    return json.loads(path.read_bytes())


def run(engine, directory, cwd, project):
    directory.mkdir(parents=True, exist_ok=True)
    for test, limit, extra, report in (("run", 5000, [], "verification"), ("pace", 400, ["--pace"], "pace")):
        summary = directory / (report + ".json")
        summary.unlink(missing_ok=True)
        command = [str(engine), "--headless", "--fixed-fps", "60", *project,
                   "--script", str(DRIVER), "--quit-after", str(limit), "--",
                   "--out=" + directory.as_posix(), *extra]
        result = subprocess.run(command, cwd=cwd, timeout=180, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        log = directory / (test + ".log")
        log.write_bytes(result.stdout)
        if result.returncode != 0 or b"ERROR:" in result.stdout or not summary.exists() or not read(summary)["passed"]:
            raise RuntimeError(f"Replay failed, see {log}")
        print(directory.name, report, "passed", flush=True)


def main(args):
    output = args.output.resolve()
    source, pack = output / "source", output / "pack"
    report = pack / "comparison.json"
    report.unlink(missing_ok=True)
    engine = args.engine.resolve()
    data = {"archive_sha256":digest(args.archive), "driver_sha256":digest(DRIVER),
            "engine_sha256":digest(engine), "host":"GD-SNG headless, 60 Hz, external input driver"}
    with tempfile.TemporaryDirectory(prefix="cd-free-air-") as tmp:
        with ZipFile(args.archive) as package:
            pck = Path(package.extract("CombatDesigner.pck", tmp))
        data["pck_sha256"] = digest(pck)
        run(engine, source, ROOT, ["--path", str(ROOT / "combat-designer")])
        run(engine, pack, tmp, ["--main-pack", str(pck)])
    a, b = (read(folder / "verification.json") for folder in (source, pack))
    clock = read(source / "pace.json")
    checks = {"same_summary":a == b, "complete_routes":len(a["cases"]) == 20,
              "same_pace":clock == read(pack / "pace.json"),
              "same_archive":data["archive_sha256"] == digest(args.archive),
              "same_driver":data["driver_sha256"] == digest(DRIVER)}
    totals = {name:case["steps"] for name, case in a["cases"].items()}
    data["world_steps"] = sum(totals.values())
    data["pace_physics_ticks"] = totals["pace-steps"] = clock["physical_ticks"]
    data["traces"] = {}
    for name, length in totals.items():
        left, right = (read(folder / (name + ".json")) for folder in (source, pack))
        key = "physics_tick" if name == "pace-steps" else "step"
        same = left == right and len(left) == length and all(row[key] == i for i, row in enumerate(left, 1))
        data["traces"][name] = {"same_all_steps":same, "steps":length}
        checks[name] = same
    data.update(engine=a["engine"], checks=checks, passed=all(checks.values()))
    report.write_text(json.dumps(data, indent=2) + "\n", encoding="utf8")
    print("Free-air comparison:", data["passed"], report)
    return 0 if data["passed"] else 1


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--engine", type=Path, default=ENGINE)
    parser.add_argument("--archive", type=Path, default=EVIDENCE / "candidate/windows/CombatDesigner-phase5-win64.zip")
    parser.add_argument("--output", type=Path, default=EVIDENCE / "free-air")
    raise SystemExit(main(parser.parse_args()))
