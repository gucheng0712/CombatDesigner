"""Compare the editor movement reader with resolved positions captured from the Windows release."""
import argparse
import hashlib
import json
import math
from pathlib import Path
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[2]
E = ROOT / "docs/godot/evidence/phase5"
ENGINE = Path("D:/GitRepo/ProjectSNG/GD-SNG/bin/godot.windows.editor.x86_64.console.exe")


def local_points(raw):
    points = []
    rows = []
    execution = None
    for line in raw.splitlines():
        report = json.loads(line)["report"]
        motion = report.get("diagnostics", {}).get("paths", {}).get("player", {})
        if not motion.get("points") or "actual" not in motion:
            continue
        for row in report["events"]:
            if (row["kind"], row["actor"], row["id"]) != ("frame", "player", "launcher"):
                continue
            if row["frame"] == 0:
                origin = motion["points"][0]
                yaw = motion["yaw1"]
                execution = row["execution"]
                rows = []
                points = [[0,0,0]]
            if row["execution"] != execution:
                continue
            x, y, z = (v-u for v,u in zip(motion["actual"], origin))
            points.append([x*math.cos(yaw)-z*math.sin(yaw),y,x*math.sin(yaw)+z*math.cos(yaw)])
            rows.append({"world_step":report["step"],"frame":row["frame"],"world_position":motion["actual"]})
    return points, rows, execution, origin, yaw


def main():
    parser = argparse.ArgumentParser(__doc__)
    parser.add_argument("--engine", type=Path, default=ENGINE)
    args = parser.parse_args()
    win = E / "playable"
    verification = json.loads((win/"verification.json").read_text(encoding="utf8"))
    package = E / "candidate/windows" / verification["archive"]
    with package.open("rb") as f:
        checksum = hashlib.file_digest(f, "sha256").hexdigest().upper()
    assert verification["passed"] and checksum == verification["archive_sha256"]
    result = {"passed":False,"archive":package.name,"archive_sha256":checksum,
              "recorder":"Native Windows release recording started by --device-capture. The guard session is stopped by Windows SendInput F8.",
              "position_frame":"Inverse initial yaw applied to resolved world foot position minus first frame starting foot position; metres",
              "cases":{}}
    with zipfile.ZipFile(win/"window-recordings.zip") as z, tempfile.TemporaryDirectory(prefix="cd-path-") as tmp:
        info = Path(tmp) / "points.json"
        for variation in ("standard","mixed","guard"):
            member = verification[variation]["session"] + "/steps.jsonl"
            if variation == "guard":
                assert verification["guard"]["rejected_record"]["reason"] == "required_hit"
                assert verification[variation]["session"] + "/graph-trace.json" in z.namelist()
            data = z.read(member)
            steps = Path(tmp) / "steps.jsonl"
            steps.write_bytes(data)
            subprocess.run([str(args.engine), "--headless", "--path", str(ROOT/"combat-designer"), "--script",
                            str(Path(__file__).with_name("read_recorded_path.gd").resolve()), "--",str(steps),"launcher",str(info)],check=True)
            observed = json.loads(info.read_text())
            expected, rows, execution, origin, yaw = local_points(data)
            assert len(observed) == len(expected) and len(observed) > 10
            error = max(math.dist(a,b) for a,b in zip(observed,expected))
            assert error <= 1e-5, error
            result["cases"][variation] = {"source":"../playable/window-recordings.zip","member":member,"sha256":hashlib.sha256(data).hexdigest(),
                    "execution":execution,"origin_world_m":origin,"yaw_rad":yaw,"sample_count":len(observed),
                    "max_error_m":error,"actual_local_points_m":observed,"source_world_samples":rows}
    assert math.dist(result["cases"]["mixed"]["actual_local_points_m"][-1], [0,0,0]) > 0.01
    result["passed"] = True
    (E/"animation-editor/recorded-path.json").write_text(json.dumps(result,indent=2)+"\n",encoding="utf8")


if __name__ == "__main__":
    main()
