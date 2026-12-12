"""Export from saved graphs, replay a release outside the project, or compare the four builds."""
import argparse
import gzip
import json
import math
from pathlib import Path
import subprocess
import sys
import tempfile

TOOLS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(TOOLS))
from export_phase3_variants import export
from verify_motion_candidate import probe, run_game
from verify_phase2_windows import digest, extract_release, write_json
from verify_phase3_regression import REPORTS, comparison, first_diff, load, packed_files

ROOT = TOOLS.parent
E = ROOT / "docs/godot/evidence/phase4"
P3 = E.parent / "phase3/candidate"
SIGNED = P3 / "windows/CombatDesigner-phase3-win64.zip"
GRAPH = Path("samples/phase4/playable_graph.tres")
ENGINE = Path("D:/GitRepo/ProjectSNG/GD-SNG/bin")
GROUPS = ("baseline", "candidate", "edited", "restored")


def archive(group):
    if group == "baseline":
        return SIGNED
    suffix = "" if group == "candidate" else "-" + group
    return E / group / "windows" / f"CombatDesigner-phase4{suffix}-win64.zip"


def export_group(group, engine):
    if group == "baseline":
        raise ValueError("The signed baseline is immutable")
    source = ROOT / "combat-designer" / GRAPH if group == "candidate" else E / "editor" / group / GRAPH.name
    export(group, engine, E, phase=4, action=GRAPH, resource=source)


def suite(tool, *args, expected=0):
    result = subprocess.run([sys.executable, "-B", str(TOOLS/tool), *map(str, args)])
    if result.returncode != expected:
        raise RuntimeError(f"{tool} exited {result.returncode}, expected {expected}")


def routes(exe, work, group, *, output=None, package=None):
    directory = work / "routes"
    run_game(exe, work, "routes", ["--headless", "--quit-after", "900"],
             ["--phase2-check=graph-routes", "--evidence-dir=" + directory.as_posix()])
    out = output if output is not None else E/group/"routes"
    ledgers, cases = {}, {}
    for path in sorted(directory.glob("*.json")):
        data = load(path)
        if path.stem.endswith("-trace"):
            continue
        name = path.stem
        cases[name] = data
        trace = load(directory/(name+"-trace.json"))
        chosen = [r for r in trace["records"] if r["actor"] == "player" and r["world_step"] == 47 and r["rule"]]
        ledgers[name] = {"steps":len(data), "commits":[], "hits":[], "decision_at_47":chosen,
                         "retained":len(trace["records"]), "truncated":trace["truncated"], "revision":trace["revision"]}
        for row in data:
            for event in row["events"]:
                if event["kind"] == "input_consume" and event["actor"] == "player":
                    ledgers[name]["commits"].append([row["step"],event["frame"],event["rule"]])
                if event["kind"] == "hit":
                    ledgers[name]["hits"].append([row["step"],event["actor"],event["id"],event["damage"]])
        out.mkdir(parents=True, exist_ok=True)
        for label, value in ((name,data),(name+"-trace",trace)):
            raw = json.dumps(value, separators=(",",":"), ensure_ascii=False).encode("utf8")
            (out/(label+".json.gz")).write_bytes(gzip.compress(raw, mtime=0))
    near = ledgers["near_attack"]
    expected = [[4,0,"start"],[47,40,"follow"]]
    assert near["commits"] == expected and near["hits"] == [[22,"rival","strike_a",8],[62,"rival","follow_cut",13]]
    assert ledgers["near_special"]["commits"] == [[4,0,"start"],[47,40,"finisher"]]
    assert cases["near_special"][-1]["state"]["player"]["stamina"] == 96
    assert ledgers["far_special"]["commits"] == [[4,0,"start"]] and not ledgers["far_special"]["hits"]
    assert "required_hit" in {r["reason"] for r in ledgers["far_special"]["decision_at_47"]}
    far = ledgers["far_attack"]
    assert len(far["commits"]) == (1 if group == "edited" else 2)
    assert ("required_hit" if group == "edited" else "qualified") in {r["reason"] for r in far["decision_at_47"]}
    interrupt = ledgers["interrupt"]
    assert {"qualified","forced_hit"} <= {r["reason"] for r in interrupt["decision_at_47"] if r["rule"] == "dodge"}
    assert cases["interrupt"][46]["state"]["player"]["stamina"] == 100 and interrupt["hits"] == [[47,"player","strike_a",8]]
    for name in ("silent","paused","truncated"):
        maximum = 0.0
        for old,new in zip(cases["near_attack"],cases[name],strict=True):
            assert old["step"] == new["step"] and old["events"] == new["events"]
            for actor,before in old["state"].items():
                after = new["state"][actor]
                maximum = max(maximum,math.dist(before["position"],after["position"]))
                assert {**before,"position":after["position"]} == after, f"{name} changed {actor} at {old['step']}"
        ledgers[name]["maximum_position_difference_m"] = maximum
        assert maximum <= .001, (name, maximum)
    assert ledgers["silent"]["retained"] == 0 and ledgers["truncated"]["retained"] == 9 and ledgers["truncated"]["truncated"]
    write_json(out/"verification.json", {"passed":True, "archive_sha256":digest(package or archive(group)), "routes":ledgers})


def movie(exe, work, group):
    # The shipped phase-three checker runs four 165-tick routes before the distant target.
    # All four captures use that same checker, input schedule and movie-clock rate.
    source = work/"ground.avi"
    run_game(exe, work, "whiff_movie",
             ["--disable-vsync","--resolution","800x450","--quit-after","830","--write-movie",str(source)],
             ["--phase2-check=ground-chain","--evidence-dir="+work.as_posix()])
    target = E/group/"whiff.mp4"
    subprocess.run(["ffmpeg","-y","-v","error","-i",str(source),"-vf","trim=start_frame=660:end_frame=825,setpts=PTS-STARTPTS",
                    "-an","-c:v","libx264","-crf","21","-pix_fmt","yuv420p",str(target)],check=True)
    metadata = probe(target)
    assert int(metadata["nb_frames"]) == 165 and metadata["r_frame_rate"] == "60/1"
    write_json(E/group/"whiff-movie.json", {"archive_sha256":digest(archive(group)),"file_sha256":digest(target),
               "route":"whiff_can_chain", "click_steps":[4,46,84],"capture_frame_range":[660,825],"encoded":metadata})


def replay(group, only):
    package, out = archive(group), E/group
    if only in ("all","signed-suites"):
        suite("verify_phase2_windows.py", "--archive",package,"--evidence-dir",out,"--combat-redesign",expected=int(group=="edited"))
        suite("verify_phase2_presentation.py","--archive",package,"--evidence-dir",out)
        suite("verify_single_attack_motion.py","--candidate",package,"--evidence-dir",out/"motion","--combat-redesign")
        if group in ("candidate","baseline","restored"):
            suite("phase3/verify_plain_launch.py","--archive",package,"--output",out/"launch")
    if only == "signed-suites":
        return
    with tempfile.TemporaryDirectory(prefix="cd-four-release-") as name:
        work = Path(name).resolve()
        release = work/"release"
        release.mkdir()
        exe, _ = extract_release(package, release)
        if group != "baseline" and only in ("all","routes"):
            routes(exe,work,group)
        if only in ("all","movie"):
            movie(exe,work,group)


def compare_edited():
    before, after = E/"candidate", E/"edited"
    failures = load(after/"integration/package-check.json")["cases"]
    assert {k for k,v in failures.items() if not v["passed"]} == {"ground-chain"}
    assert failures["ground-chain"]["exit_code"] == 1 and not failures["ground-chain"]["godot_errors"]
    changed = load(after/"integration/failed-ground-chain/ground-chain.json")
    signed = load(before/"ground/ground-chain.json")
    assert {r["case"] for r in changed["checks"] if not r["passed"]} == {"whiff_can_chain"}
    for old,new in zip(signed["checks"],changed["checks"],strict=True):
        if old["case"] == "whiff_can_chain":
            assert old["presses"] == new["presses"] and not new["damage"]
            assert "light_follow" in old["behaviors_at_swing"] and "light_follow" not in new["behaviors_at_swing"]
        else:
            assert not first_diff(old,new,.001)
    reports = {}
    for path,tolerance in REPORTS.items():
        if path != "ground/ground-chain.json":
            reports[path] = first_diff(load(before/path),load(after/path),tolerance)
    assert not any(reports.values()), reports
    result = {}
    for file in sorted((before/"routes").glob("*.json.gz")):
        if file.name.endswith("-trace.json.gz"):
            continue
        def decode(src):
            return json.loads(gzip.decompress(src.read_bytes()))
        old,new = decode(file),decode(after/"routes"/file.name)
        first = next((a["step"] for a,b in zip(old,new,strict=True) if first_diff(a,b,.001)),None)
        assert first == (47 if file.name=="far_attack.json.gz" else None), (file.name,first)
        result[file.name] = first
    return {"passed":True, "unchanged_reports":reports,"ground_chain_expected_rejection":"whiff_can_chain",
            "first_difference_by_route":result,"single_edge":"light_attack/follow.required_hit: empty -> strike_a"}


def comparison_movie():
    from PIL import Image, ImageDraw, ImageFont
    dest = E/"comparison/whiff-four-builds.mp4"
    dest.parent.mkdir(parents=True,exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="cd-graph-captions-") as name:
        card = Path(name)/"labels.png"
        labels = Image.new("RGBA",(1280,792))
        draw = ImageDraw.Draw(labels)
        font = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc",20)
        for i,title in enumerate(("第三阶段签收包","第四阶段候选","横斩挥空时禁止接下劈","撤销改图并重新导出")):
            x,y = i%2*640,i//2*396
            draw.rectangle((x,y,x+639,y+35),fill="#13252b")
            draw.text((x+12,y+2),title,font=font,fill="#e1f3ed")
        labels.save(card)
        sources = []
        for group in GROUPS: sources += ["-i",str(E/group/"whiff.mp4")]
        graph = ";".join(f"[{i}:v]scale=640:360,pad=640:396:0:36[v{i}]" for i in range(4))
        graph += ";[v0][v1][v2][v3]xstack=inputs=4:layout=0_0|640_0|0_396|640_396[grid];[grid][4:v]overlay"
        subprocess.run(["ffmpeg","-v","error","-y",*sources,"-i",str(card),"-filter_complex",graph,"-an",
                        "-c:v","libx264","-crf","22","-pix_fmt","yuv420p","-movflags","+faststart",str(dest)],check=True)
    actual = probe(dest)
    assert int(actual["nb_frames"]) == 165
    return {"passed":True, "file":dest.name, "sha256":digest(dest), "encoded":actual, "source_order":list(GROUPS)}


def compare():
    groups = {g:E/g for g in GROUPS}
    pairs = {"archive_to_rerun":(P3,groups["baseline"]), "signed_to_candidate":(groups["baseline"],groups["candidate"]),
             "signed_to_restored":(groups["baseline"],groups["restored"]), "candidate_to_restored":(groups["candidate"],groups["restored"])}
    result = {k:comparison(a,b) for k,(a,b) in pairs.items()}
    result["edited"] = compare_edited()
    source = ROOT/"combat-designer"/GRAPH
    candidate_sources = {r["path"]:r["sha256"] for r in load(E/"candidate/windows/project-files.json")}
    for g in GROUPS:
        src = archive(g)
        hashes = [load(E/g/"integration/package-check.json")["archive_sha256"],load(E/g/"motion/motion-results.json")["candidate_sha256"],
                  load(E/g/"presentation/verification.json")["archive_sha256"],load(E/g/"whiff-movie.json")["archive_sha256"]]
        if g != "baseline":
            info = load(E/g/"windows/graph-input.json")
            assert digest(ROOT/info["resource"]) == info["sha256"]
            assert info["installed_as"] == GRAPH.as_posix()
            assert g != "candidate" or info["sha256"] == digest(source)
            hashes += [load(E/g/"routes/verification.json")["archive_sha256"],load(E/g/"windows/export-result.json")["archive_sha256"]]
            other = {r["path"]:r["sha256"] for r in load(E/g/"windows/project-files.json")}
            exclude = ("tests/phase4/","tests/phase3/","tests/phase1/","samples/phase3/","samples/phase4/charge/","addons/combat_designer/editor/")
            changed = sorted(k for k in candidate_sources.keys() | other.keys()
                             if not k.startswith(exclude) and candidate_sources.get(k)!=other.get(k))
            assert changed == ([GRAPH.as_posix()] if g=="edited" else []), changed
            result[g+"_source_difference"] = {"passed":True, "changed_inputs_outside_export_exclusions":changed}
        result[g+"_package"] = packed_files(src)
        result[g+"_package"]["passed"] &= all(h.lower()==digest(src) for h in hashes)
    rule_files = ["rules/results.json","rules/steps.jsonl"] + [f"render/trace-{fps}.json.gz" for fps in (30,60,120,144)]
    matches = {f:digest(E/"phase1"/f)==digest(P3.parent/"phase1"/f) for f in rule_files}
    result["phase1"] = {"passed":all(matches.values()) and load(E/"phase1/render/T10.json")["passed"],"signed_files":matches}
    result["movie"] = comparison_movie()
    result["passed"] = all(row["passed"] for row in result.values())
    write_json(E/"comparison/regression.json",result)
    if not result["passed"]:
        raise RuntimeError({k:v for k,v in result.items() if isinstance(v,dict) and not v["passed"]})
    print("Four-group regression passed")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode",choices=["export","replay","compare"])
    parser.add_argument("--groups",nargs="+",choices=GROUPS,default=list(GROUPS))
    parser.add_argument("--only",choices=["all","signed-suites","movie","routes"],default="all")
    parser.add_argument("--engine-bin",type=Path,default=ENGINE)
    parser.add_argument("--evidence",type=Path,default=E)
    args = parser.parse_args()
    E = args.evidence.resolve()
    if args.mode == "compare": compare()
    else:
        for group in args.groups:
            if args.mode == "export":
                if group != "baseline": export_group(group,args.engine_bin.resolve())
            else: replay(group,args.only)
