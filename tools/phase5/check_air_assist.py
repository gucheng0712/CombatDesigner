"""Audit the assist trial independently of the archived phase-five release."""
import hashlib
import json
from pathlib import Path
from zipfile import ZipFile

import sys


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
E = ROOT / "docs/godot/evidence/phase5/air-assist"
sys.path.insert(0, str(HERE.parent))
from verify_phase3_regression import packed_files


def read(file):
    return json.loads((E / file).read_bytes())


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest().upper()


def main():
    folder = E / "candidate/windows"
    build = read(folder / "export-result.json")
    archive = folder / build["archive_name"]
    signature = sha(archive)
    manifest = folder / "project-files.json"
    rows = read(manifest)
    changes = [r["path"] for r in rows if sha(ROOT / "combat-designer" / r["path"]) != r["sha256"]]
    # The updated readme and source-only graph regression were added after
    # the tested ZIP was built. Neither file is shipped in the release.
    excluded = {"samples/phase5/air/README.md", "tests/phase5/motion/run.gd"}
    with ZipFile(archive) as z:
        pck = hashlib.sha256(z.read("CombatDesigner.pck")).hexdigest().upper()
    checks = {
        "export": signature == build["archive_sha256"] and sha(manifest) == build["project_files_sha256"]
                  and len(rows) == build["project_file_count"] and build["architecture"] == "x86_64",
        "source": set(changes) <= excluded,
        "package": packed_files(archive, exclude=("tests/phase5/motion/", "samples/phase5/air/README.md"))["passed"],
    }
    for name in ["jump/comparison", "free-air/pack/comparison", "rhythm/comparison", "playable/verification",
                 "chains/verification", "new-scenes/verification"]:
        data = read(name + ".json")
        checks[name] = data["passed"] and data["archive_sha256"].upper() == signature
    for group, result, key, driver in [
        ("jump", "comparison", "probe", "verify_double_jump.gd"),
        ("free-air", "pack/comparison", "driver", "free_air_trial.gd"),
        ("rhythm", "comparison", "driver", "air_rhythm_probe.gd"),
    ]:
        data = read(f"{group}/{result}.json")
        checks[group + "_input"] = (sha(HERE / driver) == data[key + "_sha256"].upper()
                                    and data.get("candidate", data)["pck_sha256"].upper() == pck)
    rhythm = read("rhythm/comparison.json")
    checks["timing"] = (not rhythm["regressions"] and len(rhythm["outcomes"]) == 116
                        and rhythm["original"]["archive_sha256"] == sha(E.parent / "candidate/windows" / archive.name)
                        and all(sha(E / "rhythm" / part / "trials.jsonl") == rhythm[version]["trace_sha256"]
                                for part, version in [("before", "original"), ("after", "candidate")]))
    for name, count, entries in [("death", 7, "cases"), ("controls", 27, "checks")]:
        result = read(f"{name}/pack/{name}.json")
        checks[name] = result["passed"] and len(result[entries]) == count and result == read(f"{name}/source/{name}.json")
    free = read("free-air/pack/comparison.json")
    checks["all_steps"] = len(free["traces"]) == 21 and all(
        read(f"free-air/source/{name}.json") == read(f"free-air/pack/{name}.json") and trace["same_all_steps"]
        for name, trace in free["traces"].items())
    for scene in ["air", "mixed"]:
        tests = read(f"new-scenes/{scene}/air-results.json")
        match = read("new-scenes/source-comparison.json")[scene]
        checks[scene] = (tests["passed"] and len(tests["routes"]) == 16 and match["summary"]
                         and len(match["raw"]) == 33 and all(match["raw"].values())
                         and tests["routes"]["soft_away"]["hits"] == ["lift", "first_cut", "second_cut"])
    recording = read("chains/verification.json")
    checks["nine_hits"] = (len(recording["cases"]) == 3 and recording["cases"]["soft_chain"]["checks"]["no_manual_lock"]
                           and all(len(case["hits"]) == 9 and case["passed"] for case in recording["cases"].values())
                           and sha(E / "chains/soft-chain.mp4") == recording["soft_chain_video"]["sha256"].upper()
                           and sha(E / "chains/window-recordings.zip") == recording["recording_sha256"])
    checks["phase1"] = read("rules/phase1/results.json")["pass"]
    for path in ["rules/phase4/results", "rules/motion/results", "rules/poses/bindings", "editor/edit",
                 "editor/cold", "editor/verification", "regression/baseline-comparison"]:
        checks[path] = read(path + ".json")["passed"]
    fields = read("editor/edit.json")["air_assists"]
    checks["timeline"] = len(fields["checks"]) == 7 and all(fields["checks"].values())
    audit = read("regression/revision-audit.json")
    raw = read("regression/candidate-comparison.json")
    checks["regression_except_graph_revision"] = (
        audit["archive_sha256"].upper() == signature == raw["archive_sha256"].upper()
        and audit["passed_except_graph_revision"] and audit["reports_passed"] == 13
        and audit["states_passed"] == audit["traces_passed_except_revision"] == 8
        and all(r["revision_match"] and not r["first_remaining_difference"] for r in audit["traces"].values()))
    result = {"archive_sha256": signature, "pck_sha256": pck, "checks": checks,
              "source_changes_outside_package": changes, "raw_phase4_comparison_passed": raw["passed"],
              "passed_except_graph_revision": all(checks.values())}
    (E / "verification.json").write_text(json.dumps(result, indent=2) + "\n", encoding="utf8")
    print(f"{sum(checks.values())} / {len(checks)} checks passed, raw phase 4 comparison: {raw['passed']}")
    if not all(checks.values()):
        raise SystemExit([name for name, ok in checks.items() if not ok])


if __name__ == "__main__":
    main()
