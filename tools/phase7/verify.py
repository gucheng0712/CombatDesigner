"""Read-only validation of the Phase 7 delivery. No engine or desktop required."""
from pathlib import Path
from zipfile import ZipFile
import argparse
import gzip
import json
from archive import read, check_source
from replay import sha

here = Path(__file__).resolve().parent
repo = here.parents[1]
evidence = repo/"docs/godot/evidence/phase7-r3"


def require(test, label):
    if not test:
        raise ValueError(label)


def verify(dest, source):
    manifest = read(dest/"manifest.json")
    for name, expected in manifest["files"].items():
        require(sha(dest/name) == expected, name)
    summary = read(dest/"verification.json")
    require(summary["passed"] and all(summary["checks"].values()), "verification")
    candidate = dest/"candidate/windows"
    count = summary.get("project_files", 315)
    if source:
        for name, expected in manifest["drivers"].items():
            require(sha(here/name) == expected, name)
        require(check_source(repo/"combat-designer", candidate/"project-files.json", count), "source manifest")
    for side, index in [("base",6), ("final",7)]:
        ver = summary["versions"][side]
        folder = dest/"regression"/side
        windows = candidate if index == 7 else dest.parent/"phase6/candidate/windows"
        archive = windows/f"CombatDesigner-phase{index}-win64.zip"
        require(sha(archive) == ver["zip_sha256"], archive)
        with ZipFile(archive) as z:
            require(z.testzip() is None and sha(z.read("CombatDesigner.pck")) == ver["pck_sha256"], "pck")
        with ZipFile(folder.parent/f"phase{index}-replay.zip") as z:
            require(z.testzip() is None, "replay")
            def report(path):
                return json.loads(z.read(side+"/"+path))
            require(report("ground/launch/launch.json")["arguments"] == [], "plain launch")
            require(report("audit.json") == read(folder/"audit.json"), "audit")
            require(len(report("comparison.json")["reports"]) == 13, "ground")
            require(len(report("comparison.json")["route_differences"]) == 16, "routes")
            pairs = json.loads(z.read("pairs/"+side+"/verification.json"))
            require(pairs == read(folder/"source-pairs.json") and pairs["passed"], "source replay")
            require(len(pairs["diffs"]) == 99 and not any(pairs["diffs"].values()), "source disagreements")
            trials = z.read(side+"/rhythm/trials.jsonl")
            require(len(trials.splitlines()) == 116 and sha(trials) == report("audit.json")["rhythm"], "rhythm")
            chains = report("chains/verification.json")["cases"]
            require(len(chains) == 3 and all(x["passed"] and len(x["hits"]) == 9 for x in chains.values()), "chains")
    with ZipFile(dest/"cases/steps.zip") as z:
        rules = read(dest/"cases/rules.json")
        require(rules == json.loads(z.read("rules.json")) == json.loads(z.read("packrules.json")), "rules mismatch")
        require(len(rules["checks"]) == 64 and all(c["passed"] for c in rules["checks"]), "rules")
        if "ground_checks" in summary:
            ground = read(dest/"cases/ground_feel.json")
            require(ground == json.loads(z.read("ground_feel.json")) == json.loads(z.read("packground_feel.json")), "ground data")
            require(ground["passed"] and len(ground["checks"]) == 23 and all(ground["checks"].values()), "ground feedback")
        if "air_checks" in summary:
            report = read(dest/"cases/air_feel.json")
            air = json.loads(z.read("new.json"))
            require(air == json.loads(z.read("pack.json")) and report["checks"] == air["checks"], "air mismatch")
            require(len(air["checks"]) == summary["air_checks"] == 64 and all(air["checks"].values()), "air checks")
            require(report["new_pck"] == summary["versions"]["final"]["pck_sha256"], "air release")
            require(json.loads(z.read("old.json"))["summary"].keys() == air["summary"].keys(), "air inputs")
        cases = read(dest/"cases/summary.json")
        require(len(cases) == summary["field"] and all(c["passed"] for c in cases.values()), "field")
        for case in [*cases, "summary"]:
            require(json.loads(z.read(f"field/{case}.json")) == json.loads(z.read(f"packfield/{case}.json")), case)
    counts = sum(len(gzip.decompress(f.read_bytes()).splitlines()) for f in (dest/"performance").glob("*.jsonl.gz"))
    require(counts == summary["measured_steps"], "samples")
    print(f'PASS {len(manifest["files"])} artifacts, 2 releases, 64 rules, {len(cases)} spatial cases, {counts} measured steps')
    if source:
        print(f'PASS {count} project files, {len(manifest["drivers"])} drivers')


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--evidence",type=Path,default=evidence)
    parser.add_argument("--source",action="store_true",help="also require matching current project and drivers")
    args = parser.parse_args()
    verify(args.evidence, args.source)

