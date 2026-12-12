"""Verify the retained artifacts and the source manifest without starting the engine."""
import hashlib
import json
from pathlib import Path
from zipfile import ZipFile

TOOLS = Path(__file__).resolve().parents[1]
ROOT = TOOLS.parent
OUT = ROOT / "docs/godot/evidence/phase6"
HOST = ROOT / "combat-designer"


def read(path):
    return json.loads((OUT / path).read_bytes())


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest().upper()


def main():
    results = {}
    windows = OUT / "candidate/windows"
    export = read(windows/"export-result.json")
    archive = windows/export["archive_name"]
    signature = sha(archive)
    with ZipFile(archive) as package:
        pck = hashlib.sha256(package.read("CombatDesigner.pck")).hexdigest().upper()
        results["package"] = (export["architecture"] == "x86_64" and export["archive_sha256"] == signature
                              and set(package.namelist()) == {"CombatDesigner.exe", "CombatDesigner.pck", "D3D12Core.dll"}
                              and package.testzip() is None)
    manifest = windows/"project-files.json"
    rows = read(manifest)
    delta = [f["path"] for f in rows if sha(HOST/f["path"]) != f["sha256"]]
    results["source_manifest"] = (len(rows) == export["project_file_count"] and not delta
                                  and sha(manifest) == export["project_files_sha256"])
    for key in ["reuse/verification", "air/comparison", "rhythm/comparison", "free-air/pack/comparison",
                "monitor/verification", "chains/verification", "playable/verification", "scenes/verification",
                "regression/audit"]:
        data = read(key+".json")
        results[key] = data["passed"] and data["archive_sha256"].upper() == signature
        if key.split("/")[0] in ("air","reuse","free-air","rhythm"):
            results[key] &= data.get("candidate", data)["pck_sha256"].upper() == pck
    editor = read("editor/verification.json")
    results["editor"] = (editor["passed"] and editor["initial_checks"] >= 24 and editor["cold_checks"] >= 12
                         and all(sha(OUT/"editor"/f) == value for f, value in editor["files"].items()))
    reuse = read("reuse/verification.json")
    results["workshop"] = (sha(OUT/"reuse"/reuse["workshop"]) == reuse["workshop_sha256"]
                           and sha(TOOLS/"phase6/rules.gd") == reuse["rules_sha256"])
    for group, proof in reuse["projects"].items():
        folder = OUT/"reuse"/group
        results["core_"+group] = (proof["checks"] >= 119 and proof == reuse["projects"]["host"]
                                   and sha(folder/"results.json") == proof["results_sha256"]
                                   and sha(folder/"trace.json") == proof["trace_sha256"])
    combos = read("air/comparison.json")
    results["air_cases"] = (combos["air_cases"] == 13 and combos["air_checks"] == 68
                            and read("air/source/air-variables.json") == read("air/pack/air-variables.json")
                            and combos["pack_jump_checks"] == 36 and not combos["jump_differences"]
                            and all(sha(TOOLS/("phase5" if name == "verify_double_jump.gd" else "phase6")/name) == value
                                    for name, value in combos["drivers"].items()))
    results["archived_resources"] = read("air/legacy/comparison.json")["passed"]
    for group in ("air", "mixed"):
        test = read("scenes/"+group+"/air-results.json")
        results[group] = test["passed"] and len(test["routes"]) == 16
    results["phase1"] = read("rules/phase1/results.json")["pass"]
    for group in ["rules/phase4/results","rules/motion/results","rules/poses/bindings"]:
        results[group] = read(group+".json")["passed"]
    rhythm = read("rhythm/comparison.json")
    reference = OUT.parent/"phase5/air-assist/candidate/windows/CombatDesigner-phase5-win64.zip"
    results["input_matrix"] = (sha(reference) == rhythm["original"]["archive_sha256"]
                               and sha(TOOLS/"phase5/air_rhythm_probe.gd") == rhythm["driver_sha256"]
                               and len(rhythm["outcomes"]) == 116 and not rhythm["regressions"]
                               and all(sha(OUT/"rhythm"/part/"trials.jsonl") == rhythm[build]["trace_sha256"]
                                       for part, build in [("before","original"), ("after","candidate")]))
    free = read("free-air/pack/comparison.json")
    results["all_steps"] = (len(free["traces"]) == 21 and free["world_steps"] == 4450
                            and sha(TOOLS/"phase5/free_air_trial.gd") == free["driver_sha256"]
                            and all(read("free-air/pack/"+name+".json") == read("free-air/source/"+name+".json")
                                    for name in free["traces"]))
    movie = read("chains/verification.json")
    results["windows_nine_hits"] = (len(movie["cases"]) == 3 and movie["cases"]["soft_chain"]["checks"]["no_manual_lock"]
                                    and all(len(c["hits"]) == 9 and c["passed"] for c in movie["cases"].values())
                                    and sha(OUT/"chains/window-recordings.zip") == movie["recording_sha256"]
                                    and sha(OUT/"chains/soft-chain.mp4") == movie["soft_chain_video"]["sha256"].upper())
    results["windows_monitor"] = sha(OUT/"monitor/session.zip") == read("monitor/verification.json")["session_sha256"].upper()
    audit = read("regression/audit.json")
    raw = read("regression/comparison.json")
    results["baseline"] = (raw["archive_sha256"].upper() == signature and sha(reference) == audit["reference_sha256"]
                           and audit["raw_passed"] == raw["passed"] and sha(OUT/"regression/reports.zip") == audit["evidence_sha256"]
                           and len(audit["routes"]) == 16 and len(audit["reports"]) == 13
                           and all(row["first_remaining_difference"] is None
                                   for section in ("routes","reports") for row in audit[section].values()))
    summary = dict(passed=all(results.values()), archive_sha256=signature, pck_sha256=pck, checks=results,
                   baseline_raw_comparison=raw["passed"], baseline_audit="Only declared graph revisions and air_jumps_left=1 filtered.",
                   source_manifest_count=len(rows), source_mismatches=delta)
    (OUT/"verification.json").write_text(json.dumps(summary, indent=2)+"\n", encoding="utf8")
    print(f"{sum(results.values())}/{len(results)} checks passed. Raw baseline comparison: {raw['passed']}.")
    if not summary["passed"]:
        raise SystemExit([k for k, ok in results.items() if not ok])


if __name__ == "__main__":
    main()
