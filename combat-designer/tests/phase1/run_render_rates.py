"""Run the T10 scene at four measured frame rates and compare complete world traces."""
import argparse
import gzip
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile


def trace_bytes(steps):
    return json.dumps(steps, sort_keys=True, ensure_ascii=False, separators=(",", ":")).encode("utf-8")


def run(engine, project, output):
    output.mkdir(parents=True, exist_ok=True)
    report = {"case": "T10", "relative_fps_tolerance": 0.03, "measurements": [], "passed": False}
    report_path = output / "T10.json"
    # If a window fails to start, a previous run's success cannot survive as the latest verdict.
    report_path.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    reference = None
    with tempfile.TemporaryDirectory() as directory:
        for target in (30, 60, 120, 144):
            raw_file = Path(directory) / f"raw-{target}.json"
            command = [
                str(engine), "--path", str(project), "--resolution", "480x180", "--disable-vsync",
                "--max-fps", str(target), "--audio-driver", "Dummy",
                "res://tests/phase1/render_probe.tscn", "--", str(raw_file),
            ]
            result = subprocess.run(command, capture_output=True, timeout=60)
            log = result.stdout + result.stderr
            (output / f"engine-{target}.log").write_bytes(log)
            if not raw_file.exists():
                raise RuntimeError(f"No measurement for {target} FPS; see engine-{target}.log")
            measurement = json.loads(raw_file.read_text(encoding="utf-8"))
            steps = measurement.pop("steps")
            payload = trace_bytes(steps)
            (output / f"trace-{target}.json.gz").write_bytes(gzip.compress(payload, mtime=0))
            measurement["trace_sha256"] = hashlib.sha256(payload).hexdigest()
            if reference is None:
                reference = steps
            difference = next((i + 1 for i, pair in enumerate(zip(steps, reference))
                               if pair[0] != pair[1]), None)
            if difference is None and len(steps) != len(reference):
                difference = min(len(steps), len(reference)) + 1
            measurement["first_different_world_step"] = difference
            measurement["passed"] = (
                result.returncode == 0 and b"SCRIPT ERROR" not in log and b"ERROR:" not in log
                and measurement["target_fps"] == target and measurement["display"] != "headless"
                and measurement["physics_hz"] == 60 and len(steps) == measurement["world_steps"] == 180
                and abs(measurement["observed_fps"] / target - 1) <= report["relative_fps_tolerance"]
                and difference is None and not measurement["scenario_errors"]
            )
            report["measurements"].append(measurement)
            report["passed"] = len(report["measurements"]) == 4 and all(
                item["passed"] for item in report["measurements"])
            report_path.write_text(
                json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
            print(f"{target}: {measurement['observed_fps']:.3f} FPS, passed={measurement['passed']}",
                  flush=True)
    return 0 if report["passed"] else 1


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--engine", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    raise SystemExit(run(args.engine.resolve(), Path(__file__).resolve().parents[2], args.output.resolve()))
