"""Replay the signed Windows release and the aerial-assist build on a private desktop.

Run with --output <fresh directory> [--archive <new ZIP>]. Without an archive
the signed rerun can be prepared separately. comparison.json always records
the ordinary, unadjusted comparison. Only revision-audit.json checks the
specific new playable graph separately from the original 13 + 16 checks.
"""
import argparse
import gzip
import json
from pathlib import Path
import subprocess
import tempfile
import time
import traceback

import windows
from verify_isolated_window import find_window, require_private_desktop, run_isolated, user
from verify_plain_launch import title
from verify_phase2_windows import digest, extract_release, write_json
from verify_phase3_regression import first_diff, load


SIGNED_ZIP = windows.SIGNED / "windows/CombatDesigner-phase4-win64.zip"
# Recorded by graph-routes before and after adding double_jump to playable_graph.tres.
SIGNED_REVISION = "583d4937104d081283ce263c60c3e1647355801102d681cb442bcc5ff0b8a31c"
JUMP_REVISION = "03fe1c1f416af92f38d225e18a651e16309a03123bae8d8906a4aea77f09f147"


def isolated_launch(archive, output):
    # Desktop pixels are unavailable. Test a real no-argument launch and normal
    # close, leaving rendered-frame verification to the existing camera suite.
    output.mkdir()
    report = {"passed": False, "archive_sha256": digest(archive), "arguments": [],
              "method": "Private desktop, process-owned visible HWND, no desktop capture"}
    try:
        with tempfile.TemporaryDirectory(prefix="cd-launch-") as tmp, (output/"process.log").open("wb") as stream:
            exe, _ = extract_release(archive, Path(tmp))
            with subprocess.Popen([str(exe)], cwd=exe.parent, stdin=subprocess.DEVNULL,
                                  stdout=stream, stderr=subprocess.STDOUT) as game:
                report.update(pid=game.pid, executable=exe.name, exe_sha256=digest(exe))
                try:
                    start = time.monotonic()
                    while time.monotonic() - start < 40 and game.poll() is None:
                        hwnd = find_window(game.pid)
                        if hwnd and time.monotonic() - start >= 4 and title(hwnd) == "CombatDesigner":
                            report.update(hwnd=hex(hwnd), window_title=title(hwnd), window_visible=True)
                            if not user.PostMessageW(hwnd, 0x0010, 0, 0):
                                raise RuntimeError("WM_CLOSE failed")
                            report.update(close_message="WM_CLOSE", exit_code=game.wait(timeout=15))
                            break
                        time.sleep(.1)
                finally:
                    if game.poll() is None:
                        game.kill()
            report["passed"] = report.get("exit_code") == 0
    finally:
        write_json(output/"launch.json", report)
    if not report["passed"]:
        raise RuntimeError(report)


def check_provenance(folder, archive):
    signature = digest(archive)
    for name in ("launch/launch.json", "integration/package-check.json", "presentation/verification.json",
                 "motion/motion-results.json", "routes/verification.json"):
        data = load(folder/name)
        key = "candidate_sha256" if name.startswith("motion/") else "archive_sha256"
        if not data["passed"] or data[key].lower() != signature:
            raise ValueError(f"Unverified release report: {folder/name}")


def trace_audit(before, after):
    """Substitute only the signed graph identity. Require all its occurrences to agree."""
    def read(path):
        return json.loads(gzip.decompress(path.read_bytes()))

    old, new = read(before), read(after)
    count = 0
    for trace, expected in ((old, SIGNED_REVISION), (new, JUMP_REVISION)):
        locations = [(trace, "revision"), (trace["revision_by_actor"], "player"),
                     (trace["revision_by_actor"], "rival")]
        locations.extend((row, "revision") for row in trace["records"])
        for obj, key in locations:
            if obj[key] != expected:
                return {"revision_match": False, "expected": expected, "found": obj[key]}
            if trace is old:
                obj[key] = JUMP_REVISION
                count += 1
    return {"revision_match": True, "fields_changed": count,
            "first_remaining_difference": first_diff(old, new, 0)}


def revision_audit(baseline, candidate):
    raw = load(candidate/"comparison.json")
    routes = raw["route_differences"]
    traces = {name: trace_audit(baseline/"routes"/name, candidate/"routes"/name)
              for name in routes if name.endswith("-trace.json.gz")}
    reports_ok = sum(r["first_difference"] is None for r in raw["reports"].values())
    states_ok = sum(v is None for k, v in routes.items() if k not in traces)
    traces_ok = sum(t["revision_match"] and t["first_remaining_difference"] is None for t in traces.values())
    verdict = (reports_ok == len(raw["reports"]) == 13 and raw["package"]["passed"]
               and states_ok == traces_ok == len(traces) == 8 and len(routes) == 16)
    return {"passed_except_graph_revision": verdict, "unadjusted_passed": raw["passed"],
            "archive_sha256": raw["archive_sha256"], "signed_sha256": windows.EXPECTED,
            "reports_passed": reports_ok, "states_passed": states_ok,
            "traces_passed_except_revision": traces_ok, "signed_revision": SIGNED_REVISION,
            "candidate_revision": JUMP_REVISION, "traces": traces}


def run(output, archive):
    if digest(SIGNED_ZIP).upper() != windows.EXPECTED:
        raise ValueError("Invalid signed archive")
    baseline = output/"baseline"
    if not baseline.exists():
        baseline.mkdir()
        windows.replay(SIGNED_ZIP, baseline, False, launch_check=isolated_launch)
    check_provenance(baseline, SIGNED_ZIP)
    windows.compare(windows.SIGNED, baseline, SIGNED_ZIP, baseline/"comparison.json")
    if archive is None:
        return
    candidate = output/"candidate"
    candidate.mkdir()
    windows.replay(archive, candidate, False, launch_check=isolated_launch)
    check_provenance(candidate, archive)
    try:
        windows.compare(baseline, candidate, archive, candidate/"comparison.json")
    except SystemExit as error:
        if error.code != 1 or not (candidate/"comparison.json").is_file():
            raise
    audit = revision_audit(baseline, candidate)
    write_json(candidate/"revision-audit.json", audit)
    if not audit["passed_except_graph_revision"]:
        raise RuntimeError("Unexpected differences, see comparison.json and revision-audit.json")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=Path)
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--worker", help=argparse.SUPPRESS)
    args = parser.parse_args()
    dest = args.output.resolve()
    if dest.is_relative_to(windows.SIGNED.resolve()):
        parser.error("Use a new output directory outside the signoff")
    if not args.worker:
        raise SystemExit(run_isolated())
    require_private_desktop(args.worker)
    dest.mkdir(parents=True, exist_ok=True)
    try:
        run(dest, args.archive.resolve() if args.archive else None)
    except BaseException:
        (dest/"isolated-error.log").write_text(traceback.format_exc(), encoding="utf8")
        raise
