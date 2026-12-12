"""Pair signed, unchanged, UI-edited and UI-restored Windows builds by case and fixed step."""
import argparse
from collections import defaultdict
import gzip
import io
import json
import math
from pathlib import Path
import struct
import tempfile
import zipfile

from verify_motion_candidate import run_game
from verify_single_attack_motion import encode_video
from verify_phase2_windows import digest, extract_release, write_json

ROOT = Path(__file__).resolve().parents[1]
E = ROOT / "docs/godot/evidence/phase3"
SIGNED = E.parent / "phase2-redesign"
RULE_BASELINE = E.parent / "phase1"
REPORTS = {
    "fight/fight.json":.025, "collision/collision.json":.01, "gameplay/controls.json":.001,
    "spatial/directional-motion.json":.001, "ground/ground-chain.json":.001, "air/air-rhythm.json":.001,
    "pointer/pointer.json":.001, "devices/equivalence/results.json":.001,
    "devices/equivalence/intent-pairs.jsonl":.001, "presentation/observations.json":.001,
    "presentation/profile-trace.jsonl":.001, "presentation/profile.json":.001, "motion/pose-steps.jsonl.gz":.001,
}


def load(path):
    if path.suffix == ".gz":
        with gzip.open(path, "rt", encoding="utf-8") as stream: return [json.loads(s) for s in stream]
    if path.suffix == ".jsonl":
        with path.open(encoding="utf-8-sig") as stream: return [json.loads(s) for s in stream]
    return json.loads(path.read_text(encoding="utf-8-sig"))


def capture_window():
    output = E/"window/motion"
    output.mkdir(parents=True, exist_ok=True)
    archive = next((E/"window/windows").glob("*.zip"))
    with tempfile.TemporaryDirectory() as temp:
        work = Path(temp).resolve()
        release = work/"release"
        release.mkdir()
        exe, _ = extract_release(archive,release)
        run_game(exe,work,"window",["--disable-vsync","--resolution","1152x648","--write-movie",str(work/"window.avi")],
                 ["--phase2-check=motion","--motion-out="+work.as_posix()])
        trace = (work/"pose-steps.jsonl").read_bytes()
        (output/"pose-steps.jsonl.gz").write_bytes(gzip.compress(trace,mtime=0))
        (output/"engine.log").write_bytes((work/"window.log").read_bytes())
        video = encode_video(work/"window.avi",[json.loads(s) for s in trace.splitlines()],work,output/"window.mp4")
        write_json(output/"capture.json", {"archive_sha256":digest(archive),"world_steps":len(trace.splitlines()),"video":video})


def first_diff(a,b,tolerance,where=""):
    # All integer counters, identifiers, booleans and ordered event arrays require exact equality.
    if isinstance(a,dict) and isinstance(b,dict):
        def keep(k): return k != "executable" and not k.endswith("_us")
        keys = {k for k in a if keep(k)}
        other = {k for k in b if keep(k)}
        if keys != other: return {"at":where,"before":sorted(keys-other),"after":sorted(other-keys)}
        for k in sorted(keys):
            issue = first_diff(a[k],b[k],tolerance,where+"/"+k)
            if issue: return issue
        return None
    if isinstance(a,list) and isinstance(b,list):
        if len(a)!=len(b): return {"at":where+"/length","before":len(a),"after":len(b)}
        vector = len(a) == 3 and any(isinstance(v,float) for v in a) and all(type(v) in (int,float) for v in a+b)
        if vector and math.dist(a,b)>tolerance: return {"at":where,"before":a,"after":b}
        for index,(x,y) in enumerate(zip(a,b)):
            here = str(index)
            if isinstance(x,dict): here = ",".join(str(x[k]) for k in ("case","name","step","actor","execution") if k in x) or here
            issue = first_diff(x,y,tolerance,where+"["+here+"]")
            if issue: return issue
        return None
    same = (a == b) if not (type(a) is float and type(b) is float) else math.isclose(a,b,rel_tol=0,abs_tol=tolerance)
    return None if same else {"at":where,"before":a,"after":b}


def comparison(left,right):
    paired = {}
    for filename,tolerance in REPORTS.items():
        a,b = load(left/filename),load(right/filename)
        exact = first_diff(a,b,0.0)
        paired[filename] = {"tolerance_m":tolerance,"first_difference":first_diff(a,b,tolerance) if exact else None,
                            "exact_after_excluding_provenance_and_timings":exact is None}
    for folder in (left,right):
        for filename in ("integration/package-check.json","presentation/verification.json","motion/motion-results.json"):
            if not load(folder/filename)["passed"]: raise ValueError(f"Failed suite: {folder/filename}")
    return {"passed":all(v["first_difference"] is None for v in paired.values()),"reports":paired}


def by_route(folder):
    routes = defaultdict(list)
    for row in load(folder/"motion/pose-steps.jsonl.gz"):
        routes[row["case"]].append(row)
    return dict(routes)


def ledger(rows):
    result = {"hits":[],"commits":[],"presses":[]}
    for r in rows:
        for e in r["events"]:
            if e["kind"]=="hit":
                result["hits"].append([r["step"],e["damage"],e["id"],e["part"]])
            if e["actor"]=="player" and e["kind"]=="input_consume":
                result["commits"].append([r["step"],e["frame"],e["rule"],r["state"]["stamina"]])
            if e["actor"]=="player" and e["kind"]=="input" and e.get("pressed"):
                result["presses"].append([r["step"],e["id"],e["input_id"]])
    return result


def changed_window():
    original,variant = by_route(E/"baseline"),by_route(E/"window")
    expected = {"combo":(47,[(22,8),(63,13)],[(4,0),(48,41)]),
                "special":(47,[(22,8),(56,20)],[(4,0),(48,41)]),
                "triple":(46,[(22,8),(63,13),(105,18)],[(4,0),(48,41),(84,32)])}
    results = {}
    for case,rows in original.items():
        after = variant[case]
        before_ledger,after_ledger = ledger(rows),ledger(after)
        first = next((a["step"] for a,b in zip(rows,after) if first_diff(a,b,.001)),None)
        ok = len(rows)==len(after) and before_ledger["presses"]==after_ledger["presses"]
        if case in expected:
            first_expected,hits,commits = expected[case]
            ok &= first==first_expected and [tuple(h[:2]) for h in after_ledger["hits"]]==hits
            ok &= [tuple(c[:2]) for c in after_ledger["commits"]]==commits
            ok &= [h[1:] for h in before_ledger["hits"]]==[h[1:] for h in after_ledger["hits"]]
            ok &= [c[2:] for c in before_ledger["commits"]]==[c[2:] for c in after_ledger["commits"]]
        else: ok &= first is None
        results[case] = {"passed":ok,"first_different_step":first,"steps":len(rows),"signed":before_ledger,"edited":after_ledger}
    return {"passed":original.keys()==variant.keys() and all(r["passed"] for r in results.values()),"routes":results}


def packed_files(archive, *, required=(), exclude=()):
    with zipfile.ZipFile(archive) as z:
        data = io.BytesIO(z.read("CombatDesigner.pck"))
    magic,version = struct.unpack("<4sI",data.read(8))
    if magic != b"GDPC" or version not in (3,4): raise ValueError("Unsupported pack directory")
    data.seek(32)
    directory, = struct.unpack("<Q",data.read(8))
    data.seek(directory)
    count, = struct.unpack("<I",data.read(4))
    entries = []
    for _ in range(count):
        size, = struct.unpack("<I",data.read(4))
        entries.append(data.read(size).rstrip(b"\0").decode())
        data.seek(36,1)
    forbidden = [s for s in entries if any(key in s for key in ("addons/combat_designer/editor/","samples/phase3/","tests/phase3/", *exclude))]
    starts = [s for s in entries if s.endswith("samples/phase2/arena.tscn.remap")]
    result = {"passed":not forbidden and bool(starts),"entries":count,"editor_or_lab_files":forbidden,"arena":starts,"archive_sha256":digest(archive)}
    if required:
        result["required_resources"] = {key:any(s.endswith(key) or s.endswith(key+".remap") for s in entries) for key in required}
        result["passed"] = result["passed"] and all(result["required_resources"].values())
    return result


def compare():
    group = E/"comparison"
    group.mkdir(exist_ok=True)
    pairs = {"signed_archive_vs_rerun":(SIGNED,E/"baseline"),
             "signed_vs_candidate":(E/"baseline",E/"candidate"),"signed_vs_restored":(E/"baseline",E/"restored"),
             "candidate_vs_restored":(E/"candidate",E/"restored")}
    result = {k:comparison(a,b) for k,(a,b) in pairs.items()}
    result["window"] = changed_window()
    for name in ("candidate","window","restored"):
        result["pck_"+name] = packed_files(next((E/name/"windows").glob("*.zip")))
    provenance = {}
    archives = {"baseline":SIGNED/"windows/CombatDesigner-redesign-win64.zip"}
    archives.update({k:next((E/k/"windows").glob("*.zip")) for k in ("candidate","window","restored")})
    for name,archive in archives.items():
        actual = digest(archive)
        if name == "window":
            attest = [load(E/name/"motion/capture.json")["archive_sha256"]]
        else:
            attest = [load(E/name/"integration/package-check.json")["archive_sha256"],
                      load(E/name/"presentation/verification.json")["archive_sha256"],
                      load(E/name/"motion/motion-results.json")["candidate_sha256"]]
        if name != "baseline":
            exported = E/name/"windows"
            attest.append(load(exported/"export-result.json")["archive_sha256"])
            lineage = load(exported/"action-input.json")
            if digest(ROOT/lineage["resource"]) != lineage["sha256"]: raise ValueError("UI resource changed after export")
        provenance[name] = {"sha256":actual,"passed":all(x.lower()==actual for x in attest)}
    result["archives"] = {"passed":all(v["passed"] for v in provenance.values()),"groups":provenance}
    rule_files = ["rules/results.json","rules/steps.jsonl"] + [f"render/trace-{fps}.json.gz" for fps in (30,60,120,144)]
    rule_hashes = {f:digest(E/"phase1"/f) for f in rule_files}
    result["phase1"] = {"passed":load(E/"phase1/render/T10.json")["passed"] and load(E/"phase1/rules/results.json")["pass"]
                        and all(h==digest(RULE_BASELINE/f) for f,h in rule_hashes.items()),
                        "matched_signed_sha256":rule_hashes}
    result["passed"] = all(s["passed"] for s in result.values())
    write_json(group/"regression.json",result)
    print({k:v.get("passed") for k,v in result.items() if isinstance(v,dict)})
    return 0 if result["passed"] else 1


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--capture-window",action="store_true")
    parser.add_argument("--evidence",type=Path,default=E)
    args = parser.parse_args()
    E = args.evidence.resolve()
    if args.capture_window: capture_window()
    else: raise SystemExit(compare())
