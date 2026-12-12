"""Replay explicit Windows archives and compare them against the signed fourth phase."""
import argparse
from ast import literal_eval
import gzip
import json
import math
from pathlib import Path
import subprocess
import sys
import tempfile

TOOLS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(TOOLS))
from phase4.windows import routes, suite
from verify_phase2_windows import digest, extract_release, write_json
from verify_phase3_regression import comparison, first_diff, packed_files
from verify_motion_candidate import run_game, probe

ROOT = TOOLS.parent
SIGNED = ROOT / "docs/godot/evidence/phase4/signoff"
EXPECTED = "66350531943C23CF740189E9AC350B4C1D1C606D5AF6994E982BC63C59E9B845"


def replay(archive, output, routes_only, *, launch_check=None):
    if not routes_only:
        if launch_check is None:
            suite("phase3/verify_plain_launch.py", "--archive", archive, "--output", output/"launch")
        else:
            launch_check(archive, output/"launch")
        suite("verify_phase2_windows.py", "--archive", archive, "--evidence-dir", output, "--combat-redesign")
        suite("verify_phase2_presentation.py", "--archive", archive, "--evidence-dir", output)
        suite("verify_single_attack_motion.py", "--candidate", archive, "--evidence-dir", output/"motion", "--combat-redesign")
    with tempfile.TemporaryDirectory(prefix="cd-phase5-routes-") as tmp:
        work = Path(tmp)
        exe, _ = extract_release(archive, work/"release")
        routes(exe, work, "candidate", output=output/"routes", package=archive)


def compare(before, after, archive, output):
    signature = digest(archive)
    for proof in ("launch/launch.json", "routes/verification.json"):
        if json.loads((after/proof).read_text(encoding="utf-8-sig"))["archive_sha256"].upper() != signature.upper():
            raise ValueError(f"{proof} belongs to another archive")
    result = comparison(before, after)
    required = ("samples/phase5/air/air_lab.tscn", "samples/phase5/mixed/air_lab.tscn",
                "samples/phase5/motion/motion_lab.tscn", "samples/phase5/motion/stride_extracted.tres")
    result["package"] = packed_files(archive, required=() if before == SIGNED else required,
                                     exclude=("tests/phase1/", "tests/phase4/", "tests/phase5/motion/"))
    old = {f.name for f in (before/"routes").glob("*.json.gz")}
    new = {f.name for f in (after/"routes").glob("*.json.gz")}
    if len(old) != 16 or old != new:
        raise ValueError(f"Expected eight state and trace pairs, missing {old-new}, added {new-old}")
    diffs = {}
    for name in sorted(old):
        def read(folder):
            return json.loads(gzip.decompress((folder/"routes"/name).read_bytes()))
        diffs[name] = first_diff(read(before), read(after), 0 if "-trace." in name else .001)
    result.update(route_differences=diffs, compared_to=str(before), archive_sha256=signature)
    result["passed"] = result["passed"] and result["package"]["passed"] and not any(diffs.values())
    write_json(output, result)
    print(f"{output} passed={result['passed']}")
    if not result["passed"]:
        raise SystemExit(1)


def record_new_scenes(archive, output):
    output.mkdir(parents=True, exist_ok=True)
    checks = {}
    with tempfile.TemporaryDirectory(prefix="phase5-playable-") as tmp:
        work = Path(tmp)
        exe, _ = extract_release(archive, work/"release")
        motion = output/"motion"
        motion.mkdir(exist_ok=True)
        sample_file = motion/"steps.json"
        sample_file.unlink(missing_ok=True)
        run_game(exe, work, "motion", ["--headless", "--quit-after","100"],
                 ["--phase2-check=motion-lab", "--motion-report="+sample_file.as_posix()])
        frames = json.loads(sample_file.read_text(encoding="utf8"))
        def delta(row, actor):
            start = literal_eval(frames[0][actor]["position"])
            end = literal_eval(row[actor]["position"])
            return tuple(b-a for a, b in zip(start, end, strict=True))
        offset_error = max(math.dist(delta(row,"root"),delta(row,"curve")) for row in frames)
        wall_error = max(math.dist(literal_eval(row["blocked"]["actual"]), literal_eval(row["blocked"]["intended"])) for row in frames)
        frozen_ticks = [i for i, row in enumerate(frames) if row["frozen"]]
        held = all(frames[i-1][actor]["position"] == frames[i][actor]["position"] for i in frozen_ticks for actor in ("root","curve","blocked"))
        checks["motion_scene"] = (len(frames) == 89 and len(frozen_ticks) == 8 and held and offset_error < .001 and
                                  wall_error > .01 and math.dist(delta(frames[-1],"root"),(0,0,0)) > 1)
        write_json(motion/"comparison.json", {"passed":checks["motion_scene"],"sample_steps":len(frames),
                    "max_root_curve_difference_m":offset_error,"max_wall_intent_difference_m":wall_error,
                    "held_during_freeze":held,"frozen_steps":frozen_ticks})
        for name in ("air", "mixed", "poses"):
            folder = output/name
            folder.mkdir(exist_ok=True)
            if name == "poses":
                options = []
                params = ["--phase2-check=pose-regions", "--pose-output=" + folder.as_posix()]
                result = folder/"results.json"
            else:
                options = []
                params = ["--phase2-check=air-combo", "--evidence-dir=" + folder.as_posix()]
                if name == "mixed":
                    params.append("--air-mixed")
                result = folder/"air-results.json"
            result.unlink(missing_ok=True)
            run_game(exe, work, name, ["--headless", "--quit-after", "6000", *options], params)
            checks[name] = json.loads(result.read_text(encoding="utf8"))["passed"]
            (folder/"release.log").write_bytes((work/(name+".log")).read_bytes())
            if name != "poses":
                for raw in folder.glob("*.json"):
                    if raw != result:
                        raw.with_suffix(".json.gz").write_bytes(gzip.compress(raw.read_bytes(), mtime=0))
                        raw.unlink()
        for name, case, extra in [("combo","normal",[]), ("guard","guard",[]), ("mixed-combo","normal",["--air-mixed"])]:
            movie = work/(name+".avi")
            run_game(exe, work, name, ["--resolution","960x540", "--disable-vsync", "--write-movie",str(movie),
                                       "--quit-after","185"], ["--phase2-check=air-combo", "--air-case="+case,
                                       "--evidence-dir="+(work/name).as_posix(), *extra])
            target = output/(name+".mp4")
            subprocess.run(["ffmpeg","-y","-loglevel","error","-i",str(movie),"-an","-c:v","libx264","-crf",
                            "21","-pix_fmt","yuv420p",str(target)],check=True)
            checks[name] = int(probe(target)["nb_frames"]) >= 165
    write_json(output/"verification.json", {"passed":all(checks.values()),"archive_sha256":digest(archive),"checks":checks})
    if not all(checks.values()):
        raise SystemExit(1)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("group", choices=("baseline", "candidate", "new-scenes"))
    parser.add_argument("--archive", required=True, type=Path)
    parser.add_argument("--evidence", required=True, type=Path)
    parser.add_argument("--routes-only", action="store_true", help="Reuse existing single-package reports")
    args = parser.parse_args()
    package = args.archive.resolve()
    dest = args.evidence.resolve()
    if args.group == "new-scenes":
        record_new_scenes(package, dest/"new-scenes")
        sys.exit(0)
    if args.group == "baseline" and digest(package).upper() != EXPECTED:
        parser.error("Baseline ZIP does not match the phase-four signoff")
    replay(package, dest/args.group, args.routes_only)
    reference = SIGNED if args.group == "baseline" else dest/"baseline"
    compare(reference, dest/args.group, package, dest/args.group/"comparison.json")
