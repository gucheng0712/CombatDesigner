"""Run the same timed button presses against two extracted, unmodified release resource packs."""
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
DRIVER = Path(__file__).with_name("verify_air_lift_timing.gd").resolve()
ORIGINAL = "E79F920D16A183A812A1A8D9B62DF58AFC000A380BAC034D2FE5D5702438F13A"


def digest(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest().upper()


def replay(engine, archive, output):
    output.mkdir(parents=True, exist_ok=True)
    report = output / "timing.json"
    report.unlink(missing_ok=True)
    with tempfile.TemporaryDirectory(prefix="cd-lift-") as tmp:
        with ZipFile(archive) as package:
            pack = Path(package.extract("CombatDesigner.pck", tmp))
        command = [str(engine), "--headless", "--fixed-fps", "60", "--main-pack", str(pack),
                   "--script", str(DRIVER), "--quit-after", "1900", "--", "--out=" + output.as_posix()]
        result = subprocess.run(command, cwd=tmp, timeout=90, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        (output / "run.log").write_bytes(result.stdout)
        if not report.exists() or b"ERROR:" in result.stdout:
            raise RuntimeError(f"Missing or invalid replay. See {output / 'run.log'}")
        data = json.loads(report.read_bytes())
        if result.returncode != (0 if data["passed"] else 1):
            raise RuntimeError("Exit status did not match the timing report")
        source = {"archive_sha256":digest(archive), "pck_sha256":digest(pack), "engine":data["engine"],
                  "exit_code":result.returncode, "timing_passed":data["passed"],
                  "report":output.name + "/timing.json", "report_sha256":digest(report)}
    return data, source


def main(args):
    if digest(args.before) != ORIGINAL or digest(args.after) == ORIGINAL:
        raise ValueError("Expected the original phase 5 archive followed by a distinct tuning build")
    output = args.output.resolve()
    before, old = replay(args.engine.resolve(), args.before, output / "before")
    after, new = replay(args.engine.resolve(), args.after, output / "after")
    expected = {f"{variant}_{step}" for variant in ("standard", "mixed") for step in (56,64,74,77)}
    if set(before["cases"]) != expected or set(after["cases"]) != expected:
        raise ValueError("Missing air timing routes")
    report = {"source":"Same GD-SNG headless game host, original release PCKs and external input driver",
              "engine_sha256":digest(args.engine), "driver_sha256":digest(DRIVER),
              "before":old, "after":new, "cases":{}}
    for name in sorted(expected):
        a, b = before["cases"][name], after["cases"][name]
        complete = all(len(json.loads((output / group / case["step_file"]).read_bytes())) == 165
                       for group, case in (("before", a), ("after", b)))
        checks = {"same_inputs":a["commits"] == b["commits"] and a["checks"]["fixed_inputs"],
                  "same_hits":a["hit_steps"] == b["hit_steps"] and a["checks"]["three_hits"],
                  "old_hit_descends":a["impact_vy_m_s"] is not None and a["impact_vy_m_s"] < 0,
                  "new_hit_rises":b["impact_vy_m_s"] is not None and b["impact_vy_m_s"] > 0,
                  "full_records":complete, "new_timing":b["passed"]}
        fields = ("entry_y_m", "hit_y_m", "target_hit_y_m", "impact_vy_m_s", "rise_m",
                  "pre_hit_drop_m", "peak_m", "landed_step", "idle_step")
        report["cases"][name] = {"passed":all(checks.values()), "checks":checks,
            "hit_steps":b["hit_steps"], "first_action_input_frame":b["first_action_input_frame"],
            "before":{k:a[k] for k in fields}, "after":{k:b[k] for k in fields}}
    report["passed"] = (not before["passed"] and after["passed"] and old["engine"] == new["engine"]
                        and all(row["passed"] for row in report["cases"].values()))
    (output / "comparison.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf8")
    print("Air lift comparison:", report["passed"], output / "comparison.json")
    return 0 if report["passed"] else 1


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--engine", type=Path, default=ENGINE)
    parser.add_argument("--before", type=Path, default=EVIDENCE / "air-lift/before/CombatDesigner-phase5-win64.zip")
    parser.add_argument("--after", type=Path, default=EVIDENCE / "candidate/windows/CombatDesigner-phase5-win64.zip")
    parser.add_argument("--output", type=Path, default=EVIDENCE / "air-lift/timing-packs")
    raise SystemExit(main(parser.parse_args()))
