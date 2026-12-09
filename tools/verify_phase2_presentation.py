"""Verify the release's default window and collect two-camera and CPU evidence."""
import argparse
import json
import math
import os
import platform
import subprocess
import tempfile
from pathlib import Path

from verify_phase2_windows import GODOT_ERROR, digest, extract_release, write_json


def distribution(values):
    ordered = sorted(values)
    return {name: ordered[math.ceil(len(ordered) * quantile) - 1]
            for name, quantile in (("median", 0.50), ("p95", 0.95), ("max", 1.00))}


def measure(path):
    rows = json.loads(path.read_text(encoding="utf-8"))
    if len(rows) != 300:
        raise ValueError("Incomplete playable-scene profile")
    groups = {}
    for trace in (False, True):
        samples = [r for r in rows if r["trace"] == trace and (r["tick"] - 1) % 150 >= 30]
        if len(samples) != 120:
            raise ValueError("Missing profile steps")
        groups["detailed" if trace else "normal"] = {
            "warmup_steps": 30, "sample_steps": len(samples),
            "actors": max(r["space"]["actors"] for r in samples),
            "shapes_max": max(r["space"]["shapes"] for r in samples),
            "total_queries": sum(r["space"]["queries"] for r in samples),
            "world_us": distribution([r["world_us"] for r in samples]),
            "rules_and_world_report_us": distribution([
                r["world_us"] - r["space"]["movement_us"] - r["space"]["query_us"] for r in samples]),
            "movement_us": distribution([r["space"]["movement_us"] for r in samples]),
            "query_us": distribution([r["space"]["query_us"] for r in samples]),
            "pose_us": distribution([r["pose_us"] for r in samples]),
            "overlay_us": distribution([r["overlay_us"] for r in samples]),
            "serialize_and_buffer_write_us": distribution([r["record_us"] for r in samples]),
        }
    return groups


def inspect_pictures(output):
    rows = json.loads((output / "observations.json").read_text(encoding="utf-8"))
    by_camera = {camera: {r["step"]: r for r in rows if r["camera"] == camera} for camera in ("top", "follow")}
    if len(rows) != 14 or by_camera["top"].keys() != by_camera["follow"].keys():
        raise ValueError("Incomplete camera sequence")
    max_position_error = 0.0
    for step, top in by_camera["top"].items():
        other = by_camera["follow"][step]
        for actor, state in top["actors"].items():
            corresponding = other["actors"][actor]
            error = math.dist(state["position"], corresponding["position"])
            max_position_error = max(error, max_position_error)
            if error > 0.001 or any(v != corresponding[k] for k,v in state.items() if k != "position"):
                raise ValueError(f"Camera changes {actor} at step {step}, position error {error} m")
    for row in rows:
        picture = output / ("step-%03d.png" % row["sample"])
        data = picture.read_bytes()
        if data[:8] != b"\x89PNG\r\n\x1a\n" or len(data) < 4096:
            raise ValueError(f"Invalid viewport image: {picture}")
    return {"world_steps_each": sorted(by_camera["top"]), "matching_states": True, "pictures": len(rows),
            "position_tolerance_m":0.001, "max_position_error_m":max_position_error}


def verify(archive, evidence):
    output = evidence / "presentation"
    output.mkdir(parents=True, exist_ok=True)
    report = {"passed": False, "archive_sha256": digest(archive), "host": platform.platform(),
              "input_source": "fixed world intentions for camera and CPU comparison", "runs": {}}
    try:
        with tempfile.TemporaryDirectory(prefix="CD-P2-visual-") as tmp:
            stage = Path(tmp)
            release = stage / "release"
            release.mkdir()
            exe, _ = extract_release(archive, release)
            for mode, arg in (("cameras", "--arena-capture=" + output.as_posix()),
                              ("profile", "--arena-profile=" + (output / "profile.json").as_posix())):
                log = output / (mode + ".log")
                args = [str(exe), "--fixed-fps", "60", "--resolution", "1152x648",
                        "--log-file", str(log), "--", arg]
                environment = os.environ | {"APPDATA": str(stage / "profile"), "LOCALAPPDATA": str(stage / "profile")}
                result = subprocess.run(args, cwd=release, env=environment, timeout=100, check=False,
                                        stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
                contents = log.read_text(encoding="utf-8", errors="replace") + result.stdout.decode(errors="replace")
                report["runs"][mode] = {"args": args, "cwd": str(release), "exit_code": result.returncode,
                                        "errors": list(dict.fromkeys(GODOT_ERROR.findall(contents)))}
                if result.returncode or report["runs"][mode]["errors"]:
                    raise ValueError(f"Release window failure: {mode}")
        report["cameras"] = inspect_pictures(output)
        report["profile_us"] = measure(output / "profile.json")
        report["passed"] = True
    finally:
        write_json(output / "verification.json", report)
    print(json.dumps({"passed": report["passed"], "cameras": report["cameras"], "profile_us":report["profile_us"]}))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=Path, required=True)
    parser.add_argument("--evidence-dir", type=Path, required=True)
    args = parser.parse_args()
    verify(args.archive.resolve(), args.evidence_dir.resolve())
