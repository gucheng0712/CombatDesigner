"""Validate the collected fixed-step, authoring UI, charge and independent-project reports."""
import argparse
import hashlib
import json
from pathlib import Path
import zipfile

ROOT = Path(__file__).resolve().parents[2]
SIGNED_RULES = ROOT / "docs/godot/evidence/phase4/phase1"


def check(output):
    checks = []

    def record(file, ok, observations):
        checks.append({"evidence": str(file), "passed": bool(ok), "observations": observations})

    def read(file):
        return json.loads((output / file).read_text(encoding="utf-8-sig"))

    # The signed files carry the same GD-SNG version and the same fixture.
    for rel in ["rules/results.json", "rules/steps.jsonl"] + [
        f"render/trace-{fps}.json.gz" for fps in (30, 60, 120, 144)
    ]:
        path = f"phase1/{rel}"
        fresh = (output / path).read_bytes()
        record(path, fresh == (SIGNED_RULES / rel).read_bytes(), hashlib.sha256(fresh).hexdigest())
    timing = read("phase1/render/T10.json")
    record("phase1/render/T10.json", timing["passed"], [m["observed_fps"] for m in timing["measurements"]])
    schedule = read("actor-schedule.json")
    record("actor-schedule.json", schedule["passed"] and len(schedule["checks"]) == 9 and
           all(row["passed"] for row in schedule["checks"]), len(schedule["checks"]))
    for path, table, count in [
        ("timeline/document/document.json", "checks", 17),
        ("timeline/preview/pose-preview.json", "checks", 10),
        ("graph/core/results.json", "assertions", 115),
    ]:
        value = read(path)
        record(path, value["passed"] and len(value[table]) == count, len(value[table]))
    revision_path = "timeline/revision/verification.json"
    revision = read(revision_path)
    record(revision_path, revision["passed"] and revision["checked"] == 11, revision["checked"])
    groups = {
        "timeline/editor/edit": 19, "timeline/editor/reopen": 3, "timeline/editor/restore": 9,
        "timeline/editor/cold": 3, "timeline/forms/forms": 16, "timeline/forms/files": 15, "timeline/cancel": 29,
        "graph/editor/edit": 18, "graph/editor/reopen": 10, "graph/editor/restored": 10,
        "graph/editor/linked": 13, "graph/navigation/navigation": 130,
        "graph/miss/trace": 9, "graph/interrupt/trace": 9,
    }
    for group, expected in groups.items():
        path = f"{group}/observations.json"
        rows = read(path)["checks"]
        record(path, len(rows) == expected and all(r["pass"] for r in rows), len(rows))
    for group, names in {
        "charge": ["boundaries", "timeline-edit", "edited-boundaries"],
        "reuse": ["baseline", "edit", "edited", "missing", "restored"],
    }.items():
        for name in names:
            path = f"{group}/{name}.json"
            results = read(path)
            record(path, results["errors"] == [], results["mode"])
    for path in ["charge/verification.json", "reuse/dependency-manifest.json"]:
        manifest = read(path)
        cmds = manifest["commands"]
        record(path, cmds and all(c["exit_code"] == 0 for c in cmds) and not manifest.get("unresolved_paths"), len(cmds))
    relay = read("reuse/dependency-manifest.json")
    archive = output / "reuse" / relay["archive"]
    changed = []
    with zipfile.ZipFile(archive) as project:
        for name, expected in relay["plugin_files_sha256"].items():
            current = (ROOT / "combat-designer" / name).read_bytes()
            if hashlib.sha256(current).hexdigest() != expected or project.read(name) != current:
                changed.append(name)
    archive_matches = hashlib.sha256(archive.read_bytes()).hexdigest() == relay["zip_sha256"]
    record("reuse/" + relay["archive"], archive_matches and not changed, {"sha256": relay["zip_sha256"], "changed": changed})
    result = {"passed": all(c["passed"] for c in checks), "checks": checks}
    (output / "verification.json").write_text(json.dumps(result, indent=2, ensure_ascii=False) + "\n", encoding="utf8")
    return 0 if result["passed"] else 1


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "docs/godot/evidence/phase5/legacy")
    raise SystemExit(check(parser.parse_args().output))
