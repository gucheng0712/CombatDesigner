"""Collect only the evidence belonging to this release and its signed reference."""
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED
import json
import shutil
import sys
from replay import save, sha


def read(path):
    return json.loads(path.read_bytes())


def check_source(project, manifest, total):
    rows = read(manifest)
    return len({row["path"] for row in rows}) == len(rows) == total and all(
        sha(project / item["path"]) == item["sha256"] for item in rows)


def bundle(base, dest, entries):
    with ZipFile(dest, "w", ZIP_DEFLATED, compresslevel=6) as z:
        for name in entries:
            path = base/name
            for item in sorted(path.rglob("*")) if path.is_dir() else [path]:
                if item.is_file():
                    key = item.relative_to(base).as_posix()
                    if key == "base/windows-error.log":
                        key = "initial-retry/windows-error.log"
                    z.write(item, key)


def collect(build, dest, signed_source=None):
    repo = Path(__file__).resolve().parents[2]
    signed = repo/"docs/godot/evidence/phase6/candidate/windows"
    candidate = build/"release/candidate/windows"
    checks = {}
    original = read(build/"base/integrity.json")
    checks["signed"] = original["passed"] and len(original["checks"]) == 29 and all(original["checks"].values())
    checks["sources_303"] = check_source((signed_source or build/"old")/"combat-designer", signed/"project-files.json", 303)
    checks["sources_322"] = check_source(repo/"combat-designer", candidate/"project-files.json", 322)
    export = read(candidate/"export-result.json")
    packed = read(candidate/"packed.json")
    package = candidate/export["archive_name"]
    checks["packed"] = packed["passed"] and packed["archive_sha256"].upper() == sha(package) == export["archive_sha256"]
    evidence = {}
    for side, archive in [("base", signed/"CombatDesigner-phase6-win64.zip"), ("final", package)]:
        report = read(build/side/"audit.json")
        same = read(build/"pairs"/side/"verification.json")
        checks[side+"_paired"] = same["passed"] and len(same["diffs"]) == 99 and not any(same["diffs"].values())
        checks[side+"_audit"] = report["passed"] and len(report["first_differences"]) == 113 and not any(report["first_differences"].values())
        with ZipFile(archive) as z:
            pck = sha(z.read("CombatDesigner.pck"))
            checks[side+"_files"] = sorted(z.namelist()) == ["CombatDesigner.exe","CombatDesigner.pck","D3D12Core.dll"] and z.testzip() is None
        archive_sha = sha(archive)
        rhythm = read(build/side/"rhythm-run.json")
        checks[side+"_rhythm"] = rhythm["wins"] == 114 and report["rhythm"] == report["reference_rhythm"] == "88B84195E05ED28C687E403C57F9249EF371E7988639AE548F670C66E2D6A5C9"
        runs = [read(f) for f in (build/side).glob("*-run.json")]
        checks[side+"_provenance"] = (len(runs) == 7 and same["archive"] == report["archive"] == archive_sha
            and all(r["passed"] and r["archive_sha256"] == archive_sha and r["pck"] == pck for r in runs))
        evidence[side] = dict(zip_sha256=archive_sha, pck_sha256=pck, console_sha256=rhythm["engine"],
                              paired=len(same["diffs"]), audited=len(report["first_differences"]))
    rules = read(build/"rules.json")
    checks["rules"] = (len(rules["checks"]) == 64 and not rules["failures"] and all(r["passed"] for r in rules["checks"])
                       and rules == read(build/"packrules.json"))
    field = read(build/"field/summary.json")
    cases = [k+".json" for k in field] + ["summary.json"]
    checks["field"] = len(field) == 48 and all(c["passed"] for c in field.values()) and all(
        read(build/"field"/k) == read(build/"packfield"/k) for k in cases)
    ground = read(build/"ground_feel.json")
    checks["ground_feel"] = (ground["passed"] and len(ground["checks"]) == 23
                             and all(ground["checks"].values()) and ground == read(build/"packground_feel.json"))
    air = read(build/"new.json")
    prior = read(build/"old.json")
    with ZipFile(repo/"docs/godot/evidence/phase7-r2/candidate/windows/CombatDesigner-phase7-win64.zip") as previous:
        old_hash = sha(previous.read("CombatDesigner.pck"))
    checks["air_feel"] = (air == read(build/"pack.json") and len(air["checks"]) == 64 and all(air["checks"].values())
                         and prior["summary"].keys() == air["summary"].keys()
                         and sha(build/"previous/CombatDesigner.pck") == old_hash
                         and sha(build/"newpack/CombatDesigner.pck") == evidence["final"]["pck_sha256"]
                         and all(b"ERROR:" not in (build/log).read_bytes() for log in ("old.log","new.log","pack.log")))
    for name in ("play","production","reuse"):
        checks[name] = read(build/name/"verification.json")["passed"]
    checks["trace"] = (read(build/"play/verification.json")["archive"] == sha(package)
                       and all(sha(build/"play"/(k+".json")) == sha(build/"production"/(k+".json"))
                               for k in ("soft","strict","sweep","interrupt")))
    checks["workshop"] = sha(build/"reuse/CombatDesigner-multi-workshop.zip") == read(build/"reuse/verification.json")["archive"]
    perf = read(build/"performance/summary.json")
    checks["performance"] = (perf["passed"] and perf["samples"] >= 57600 and perf["candidate"] == sha(package)
                             and perf["baseline"] == original["archive_sha256"])
    if not all(checks.values()):
        raise RuntimeError([key for key in checks if not checks[key]])
    print("Verified", len(checks), "checks", flush=True)
    for src, folder in [(candidate,"candidate/windows"),(build/"play","play"),(build/"production","editor"),
                        (build/"reuse","reuse"),(build/"performance","performance")]:
        shutil.copytree(src, dest/folder, dirs_exist_ok=True)
    (dest/"cases").mkdir(exist_ok=True)
    shutil.copyfile(build/"field/summary.json", dest/"cases/summary.json")
    shutil.copyfile(build/"rules.json", dest/"cases/rules.json")
    shutil.copyfile(build/"ground_feel.json", dest/"cases/ground_feel.json")
    def summarize(report):
        completion = {}
        travel = {}
        for key, row in report["summary"].items():
            if "[" in key:
                target = key[1]
                hits = [hit[2] for hit in row["hits"] if hit[1] == target]
                step = any(move[1:] == ["enemy_step", target] for move in row["moves"])
                chase = any(move[1:] == ["pursuit", target] for move in row["moves"])
                counters = completion.setdefault(key[0], {"complete":0,"total":0})
                counters["total"] += 1
                counters["complete"] += int(step and chase and len(hits)==4 and hits[-1]=="third_cut")
            else:
                travel[key] = dict(control=row["-1"][0], attack_max=max(v[0] for k,v in row.items() if k!="-1"))
        return dict(chains=completion, jump=travel, camera_max=max(sample[-1] for key,frames in report["detail"].items()
                    if key.startswith("3") for sample in frames), quick_step=report["summary"]["2b[26, 38, 58, 78, 90]"],
                    pull=report["pull"])
    save(dest/"cases/air_feel.json",dict(passed=True, checks=air["checks"], camera=air["camera"],
        old_pck=old_hash, new_pck=evidence["final"]["pck_sha256"], previous=summarize(prior), current=summarize(air)))
    bundle(build, dest/"cases/steps.zip", ["old.json","new.json","pack.json","old.log","new.log","pack.log","field","packfield","rules.json","packrules.json",
                                            "ground_feel.json","packground_feel.json","feel.log","packfeel.log",
                                            "rr.log","prr.log","field.log","packfield.log"])
    for side,num in [("base",6),("final",7)]:
        folder = dest/"regression"/side
        folder.mkdir(exist_ok=True,parents=True)
        for name in ["audit","raw-differences","comparison","ground-run"] + (["integrity","original"] if num == 6 else []):
            shutil.copyfile(build/side/(name+".json"),folder/(name+".json"))
        shutil.copyfile(build/"pairs"/side/"verification.json",folder/"source-pairs.json")
        bundle(build,folder.parent/f"phase{num}-replay.zip",[side,"pairs/"+side])
    summary = dict(passed=True, checks=checks, versions=evidence, engine=export["engine_version"],
                   platform=rhythm["platform"], cpu=perf["groups"]["old0"]["cpu"],
                   graphics=(build/"play/godot.log").read_text(encoding="utf8").splitlines()[1],
                   rules=len(rules["checks"]), field=len(field), measured_steps=perf["samples"],
                   air_checks=len(air["checks"]), ground_checks=len(ground["checks"]), project_files=export["project_file_count"],
                   input=read(build/"play/verification.json")["inputs"])
    save(dest/"verification.json",summary)
    drivers = {f.name:sha(f) for f in sorted(Path(__file__).parent.iterdir()) if f.suffix in (".gd",".py")}
    files = {f.relative_to(dest).as_posix():sha(f) for f in sorted(dest.rglob("*")) if f.is_file() and f.name != "manifest.json"}
    save(dest/"manifest.json",dict(files=files,drivers=drivers))
    print(len(files),"artifacts", len(drivers),"drivers")


if __name__ == "__main__":
    collect(Path(sys.argv[1]),Path(sys.argv[2]),Path(sys.argv[3]) if len(sys.argv)>3 else None)

