"""Compare fixed, human-scale key timings without steering on combat outcomes.

Pass --reference <old ZIP> and --archive <new ZIP> to run the same timings on both
release packs. Omit --archive to try the working source. The matrix is a collection
of deterministic schedules, not a statistical estimate of player success.
"""

import argparse
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
from pathlib import Path
import subprocess
import tempfile
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[2]
ENGINE = Path("D:/GitRepo/ProjectSNG/GD-SNG/bin/godot.windows.editor.x86_64.console.exe")
DRIVER = Path(__file__).with_name("air_rhythm_probe.gd").resolve()


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest().upper()


def run(engine, archive, output, flags):
    output.mkdir(parents=True, exist_ok=True)
    trace = output / "trials.jsonl"
    trace.unlink(missing_ok=True)
    with tempfile.TemporaryDirectory(prefix="cd-rhythm-") as temp:
        if archive:
            with ZipFile(archive) as z:
                pck = Path(z.extract("CombatDesigner.pck", temp))
            project = ["--main-pack", str(pck)]
            build = {"archive_sha256": digest(archive), "pck_sha256": digest(pck)}
        else:
            project = ["--path", str(ROOT / "combat-designer")]
            build = {"project": "working tree"}
        command = [
            str(engine),
            *project,
            "--headless",
            "--fixed-fps",
            "60",
            "--script",
            str(DRIVER),
            "--quit-after",
            "32000",
            "--",
            "--out=" + output.as_posix(),
            *flags,
        ]
        result = subprocess.run(
            command, cwd=temp, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=420
        )
        (output / "probe.log").write_bytes(result.stdout)
        if result.returncode or b"ERROR:" in result.stdout or not trace.is_file():
            raise RuntimeError(f"GD-SNG failed. See {output/'probe.log'}")
    rows = [json.loads(line) for line in trace.read_bytes().splitlines()]
    expected = 24 if "--free" in flags else 34 if "--quick" in flags else 116
    if len(rows) != expected or any(row["faults"] or row.get("trace_truncated") for row in rows):
        raise RuntimeError(f"Incomplete or faulty traces in {trace}")
    build.update(trials=len(rows), trace_sha256=digest(trace))
    return rows, build


def matches(row):
    """Count only a continuous chain with the correct attacks and two paid steps."""
    free = row["scene"] == "free"
    hits = [h[1] for h in row["hits"]]
    moves = [m[1] for m in row["moves"]]
    if row["misses"] or row["faults"] or not hits:
        return False
    if row["ground_contact"] and row["ground_contact"][0][0] <= row["hits"][-1][0]:
        return False
    if free:
        hits = ["second_cut" if hit == "delay_cut" else hit for hit in hits]
        moves = ["second" if name == "delay" else name for name in moves]
        return hits == [
            "lift",
            "first_cut",
            "second_cut",
            "first_cut",
            "second_cut",
            "first_cut",
            "second_cut",
            "third_cut",
            "slam_cut",
        ] and moves == [
            "launch",
            "chase",
            "first",
            "second",
            "step",
            "reprise",
            "second",
            "step",
            "reprise",
            "second",
            "third",
            "plunge",
        ]
    return hits == ["lift", "first_cut", "second_cut"] and moves == [
        "launch",
        "chase",
        "first",
        "second",
    ]


def summarize(rows):
    groups = {}
    for r in rows:
        label = r["scene"] + "/" + (r["group"] if r["lock"] else "unlocked")
        group = groups.setdefault(label, {"schedules": 0, "complete": 0, "success_values": []})
        group["schedules"] += 1
        if matches(r):
            group["complete"] += 1
            # Regular = fixed interval. Stretched = extra steps per gap, starting after first cut.
            gap = r["presses"][3] - r["presses"][2]
            if r["group"] == "regular":
                group["success_values"].append(gap)
            elif r["group"] == "stretched":
                group["success_values"].append(gap - 20)
            else:
                group["success_values"].append(r["presses"])
    return groups


def compare(a, b):
    if len(a) != len(b):
        raise ValueError("Different schedule counts")
    details = []
    for x, y in zip(a, b):
        fixed = {k: x[k] for k in ("scene", "group", "lock", "presses")}
        if any(y[k] != value for k, value in fixed.items()):
            raise ValueError("Incompatible inputs")
        fixed.update(before=matches(x), after=matches(y))
        details.append(fixed)
    counts = summarize(b)
    regressions = [d for d in details if d["before"] and not d["after"]]
    checks = {
        "every_nominal_route_with_or_without_lock": all(
            d["after"] for d in details if d["group"] == "nominal"
        ),
        "no_prior_success_lost": not regressions,
        "more_free_air_schedules_complete": sum(
            d["after"] - d["before"] for d in details if d["group"] in ("stretched", "regular")
        )
        > 0,
    }
    return {
        "before": summarize(a),
        "after": counts,
        "improved": sum(not d["before"] and d["after"] for d in details),
        "regressions": regressions,
        "checks": checks,
        "passed": all(checks.values()),
        "outcomes": details,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--engine", type=Path, default=ENGINE)
    parser.add_argument("--reference", type=Path, required=True)
    parser.add_argument("--archive", type=Path)
    parser.add_argument("--output", type=Path, default=ROOT / "build/phase5/assist/rhythm/comparison")
    sub = parser.add_mutually_exclusive_group()
    sub.add_argument("--quick", action="store_true")
    sub.add_argument("--free", action="store_true")
    args = parser.parse_args()
    flags = ["--free"] if args.free else ["--quick"] if args.quick else []
    out = args.output.resolve()
    report = out / "comparison.json"
    report.unlink(missing_ok=True)
    hashes = {"engine_sha256": digest(args.engine), "driver_sha256": digest(DRIVER)}
    with ThreadPoolExecutor(max_workers=2) as pool:
        before = pool.submit(run, args.engine.resolve(), args.reference, out / "before", flags)
        after = pool.submit(run, args.engine.resolve(), args.archive, out / "after", flags)
        (a, old), (b, new) = before.result(), after.result()
    result = compare(a, b)
    if hashes["driver_sha256"] != digest(DRIVER):
        raise RuntimeError("Timing driver changed during comparison")
    if args.archive:
        if new["archive_sha256"] != digest(args.archive):
            raise RuntimeError("Candidate archive changed during comparison")
        result["archive_sha256"] = new["archive_sha256"]
    result.update(
        hashes,
        original=old,
        candidate=new,
        method="GD-SNG 60 Hz headless. Keyboard and mouse via actual scene adapter. No contact injection.",
        units=(
            "World steps. Attack on step 4, then E, first cut, remaining actions. "
            "Q on step 2 except unlocked. Regular = interval. Stretched = extra steps "
            "on each of the nine intervals after first cut. Counts include repeated controls "
            "in separate groups. Each test requires a continuous airborne sequence. "
            "These schedules do not estimate real player success rates."
        ),
        hit_and_miss_columns=[
            "world_step",
            "segment",
            "player_y_m",
            "rival_y_m",
            "horizontal_distance_m",
        ],
    )
    report.write_text(json.dumps(result, indent=2) + "\n", encoding="utf8")
    for key, old in result["before"].items():
        print(key, old["complete"], "->", result["after"][key]["complete"], "/", old["schedules"])
    print("Improvements:", result["improved"], "Regressions:", len(result["regressions"]))
    print(report)
    return 0 if result["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
