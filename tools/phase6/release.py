"""Export the phase 6 release, replay both builds and audit complete input schedules."""
import argparse
import gzip
import json
from pathlib import Path
import sys
import traceback
from zipfile import ZIP_DEFLATED, ZipFile

TOOLS = Path(__file__).resolve().parents[1]
ROOT = TOOLS.parent
sys.path[:0] = [str(TOOLS / "phase5"), str(TOOLS)]
from export_phase3_variants import export, SOURCE
import compare_air_rhythm as rhythm
import windows
from verify_assist_regression import check_provenance, isolated_launch
from verify_isolated_window import require_private_desktop, run_isolated
from verify_phase3_regression import REPORTS, first_diff, load

EVIDENCE = ROOT / "docs/godot/evidence"
REFERENCE = EVIDENCE / "phase5/air-assist/candidate/windows/CombatDesigner-phase5-win64.zip"
EXPECTED = "5FDB406986D057EDE9480EFC1CD7BA104EE870800238FCAC4446B90483E4A2C5"
OLD_GRAPH = "03fe1c1f416af92f38d225e18a651e16309a03123bae8d8906a4aea77f09f147"
NEW_GRAPH = "97810210108e19df53ae266abe3d680d30f13a60777a1ae28945fbe958b0d2ab"


def read(path):
    return json.loads(path.read_bytes())


def write(path, report):
    path.parent.mkdir(exist_ok=True, parents=True)
    path.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf8")


def replay(folder, archive):
    # No system-wide input. All game windows run on the test desktop.
    folder.mkdir(parents=True)
    windows.replay(archive, folder, False, launch_check=isolated_launch)
    check_provenance(folder, archive)


def schedules(output, archive):
    folder = output / "rhythm"
    baseline = read(folder / "baseline.json")
    path = folder / "before/trials.jsonl"
    if (baseline["archive_sha256"] != EXPECTED or baseline["trace_sha256"] != rhythm.digest(path)
            or baseline["driver_sha256"] != rhythm.digest(rhythm.DRIVER)
            or baseline["engine_sha256"] != rhythm.digest(rhythm.ENGINE)):
        raise ValueError("Stale baseline")
    before = [json.loads(line) for line in path.read_bytes().splitlines()]
    after, candidate = rhythm.run(rhythm.ENGINE, archive, folder/"after", [])
    # Phase 5 required an improvement over its predecessor. Phase 6 must keep
    # all of those wins while adding new restrictions after the third cut.
    result = rhythm.compare(before, after)
    checks = {
        "all_schedules": len(before) == len(after) == 116,
        "baseline_verified": sum(rhythm.matches(r) for r in before) == 114,
        "all_previous_wins_preserved": not result["regressions"],
        "no_faults": not any(r["faults"] or r.get("trace_truncated") for r in after),
    }
    result.update(checks=checks, passed=all(checks.values()), original=baseline, candidate=candidate,
                  archive_sha256=candidate["archive_sha256"], driver_sha256=rhythm.digest(rhythm.DRIVER))
    write(folder / "comparison.json", result)
    print(checks)
    if not result["passed"]:
        raise SystemExit(1)


def audit_route(before, after):
    old, new = [json.loads(gzip.decompress(f.read_bytes())) for f in [before, after]]
    # These eight ground routes never spend a jump. A changed value, an
    # additional gameplay event or a modified rejection must fail the audit.
    trace = "-trace." in before.name
    if trace:
        for obj, signature in [(old, OLD_GRAPH), (new, NEW_GRAPH)]:
            for block, key in ([(obj, "revision")] +
                               [(obj["revision_by_actor"], actor) for actor in ("player", "rival")] +
                               [(row, "revision") for row in obj["records"]]):
                if block.pop(key) != signature:
                    raise ValueError(f"Unexpected graph revision in {before.name}")
        entries = new["records"]
    else:
        entries = [actor for row in new for actor in row["state"].values()]
    for entry in entries:
        if entry.pop("variables", None) != {"air_jumps_left": 1}:
            raise ValueError(f"Unexpected variable state in {after.name}")
    return {"first_remaining_difference": first_diff(old, new, 0),
            "variable_snapshots": len(entries), "revision_fields": len(entries) + 3 if trace else 0}


def audit_report(name, before, after):
    prior, candidate = load(before/name), load(after/name)
    count = 0
    # Only the three prior reports containing full actor snapshots gain
    # a field. Never discard a changed value, event or extra stat.
    if name in ("presentation/observations.json", "presentation/profile-trace.jsonl", "motion/pose-steps.jsonl.gz"):
        for row in candidate:
            if name == "motion/pose-steps.jsonl.gz":
                actors = [row["state"]]
            else:
                actors = row.get("report", row).get("actors", {}).values()
            for actor in actors:
                if actor.pop("variables", None) != {"air_jumps_left": 1}:
                    raise ValueError(f"Unexpected variable in {name}")
                count += 1
    return {"first_remaining_difference": first_diff(prior, candidate, REPORTS[name]),
            "variable_snapshots": count}


def audit(work, output, archive):
    target = output/"regression"
    target.mkdir(exist_ok=True)
    old, new = work/"baseline", work/"candidate"
    check_provenance(old, REFERENCE)
    check_provenance(new, archive)
    raw_path = target/"comparison.json"
    try:
        windows.compare(old, new, archive, raw_path)
    except SystemExit as exc:
        if exc.code != 1 or not raw_path.is_file():
            raise
    raw = read(raw_path)
    routes = {name: audit_route(old/"routes"/name, new/"routes"/name) for name in raw["route_differences"]}
    reports = {name: audit_report(name, old, new) for name in raw["reports"]}
    passed = (raw["package"]["passed"] and len(reports) == 13
              and all(not item["first_remaining_difference"] for item in reports.values())
              and len(routes) == 16 and all(not item["first_remaining_difference"] for item in routes.values()))
    with ZipFile(target/"reports.zip", "w", compression=ZIP_DEFLATED) as bag:
        for folder in [old, new]:
            for path in sorted(folder.rglob("*")):
                if path.is_file() and (path.suffix in (".json", ".jsonl", ".gz") or path.name == "launch.log"):
                    bag.write(path, path.relative_to(work).as_posix())
    write(target/"audit.json", {"passed": passed, "raw_passed": raw["passed"], "reports": reports, "routes": routes,
          "old_revision": OLD_GRAPH, "new_revision": NEW_GRAPH, "reference_sha256": EXPECTED,
          "archive_sha256": rhythm.digest(archive), "evidence_sha256": rhythm.digest(target/"reports.zip")})
    print("Ground regression except graph identity and declared variable snapshots:", passed)
    if not passed:
        raise SystemExit(1)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("group", choices=["export", "baseline", "reference-inputs", "candidate", "rhythm", "audit"])
    parser.add_argument("--output", type=Path, default=EVIDENCE / "phase6")
    parser.add_argument("--work", type=Path, default=ROOT / "build/phase6/regression")
    parser.add_argument("--worker", help=argparse.SUPPRESS)
    args = parser.parse_args()
    output, work = args.output.resolve(), args.work.resolve()
    archive = output / "candidate/windows/CombatDesigner-phase6-win64.zip"
    if rhythm.digest(REFERENCE) != EXPECTED:
        raise ValueError("Incorrect phase-five archive")
    if args.group == "export":
        graph = Path("samples/phase5/free_air/free_graph.tres")
        export("candidate", rhythm.ENGINE.parent, output, phase=6, action=graph, resource=SOURCE/graph)
    elif args.group == "reference-inputs":
        rows, build = rhythm.run(rhythm.ENGINE, REFERENCE, output/"rhythm/before", [])
        build.update(driver_sha256=rhythm.digest(rhythm.DRIVER), engine_sha256=rhythm.digest(rhythm.ENGINE))
        if build["trace_sha256"] != rhythm.digest(REFERENCE.parents[2]/"rhythm/after/trials.jsonl"):
            raise ValueError("Replayed input baseline differs from phase five")
        write(output/"rhythm/baseline.json", build)
    elif args.group == "rhythm":
        schedules(output, archive)
    elif args.group == "audit":
        audit(work, output, archive)
    else:
        if not args.worker:
            raise SystemExit(run_isolated())
        require_private_desktop(args.worker)
        work.mkdir(parents=True, exist_ok=True)
        try:
            replay(work / args.group, REFERENCE if args.group == "baseline" else archive)
        except BaseException:
            (work / (args.group + "-error.log")).write_text(traceback.format_exc(), encoding="utf8")
            raise


if __name__ == "__main__":
    main()
