"""Package the editable project, then check that its release inputs match the tested candidate."""
import argparse
import fnmatch
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

TOOLS = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(TOOLS))
from verify_phase2_windows import digest, write_json

ROOT = TOOLS.parent
GAME = ROOT/"combat-designer"
E = ROOT/"docs/godot/evidence/phase4"
GUIDES = ["时间轴操作.md","行为图操作.md"]


def package(engine, evidence):
    out = evidence/"project"
    out.mkdir(parents=True,exist_ok=True)
    archive = out/"CombatDesigner-phase4-project.zip"
    inputs = sorted(p for p in GAME.rglob("*") if p.is_file() and not any(
        d in (".godot","__pycache__") or d.startswith("revision-") for d in p.relative_to(GAME).parts))
    guides = [ROOT/"docs/godot"/g for g in GUIDES]
    inputs.extend(guides)
    linked = set()
    for guide in guides:
        for target in re.findall(r"\]\(([^)]+)\)",guide.read_text(encoding="utf8")):
            if "://" in target or target.startswith("#"): continue
            link = (guide.parent/target.split("#")[0]).resolve()
            if not link.is_relative_to(ROOT) or not link.is_file():
                raise ValueError(f"Invalid review guide link: {target}")
            linked.add(link)
    inputs = sorted(set(inputs)|linked)
    files = {}
    with ZipFile(archive,"w",compression=ZIP_DEFLATED) as zip:
        for path in inputs:
            key = path.relative_to(ROOT).as_posix()
            data = path.read_bytes()
            entry = ZipInfo(key)
            entry.compress_type = ZIP_DEFLATED
            zip.writestr(entry,data)
            files[key] = hashlib.sha256(data).hexdigest().upper()
    preset = (GAME/"export_presets.cfg").read_text(encoding="utf8").split("[preset.3]")[1].split("[preset.3.options]")[0]
    excluded = re.search(r'^exclude_filter="([^"]*)"',preset,re.M).group(1).split(",")
    manifest = json.loads((evidence/"candidate/windows/project-files.json").read_text(encoding="utf-8-sig"))
    actual = {k.removeprefix("combat-designer/"):v for k,v in files.items() if k.startswith("combat-designer/")}
    expected = {r["path"]:r["sha256"] for r in manifest}
    changes = []
    for path in sorted(actual.keys()|expected.keys()):
        if Path(path).name.startswith(".") or any(fnmatch.fnmatchcase(path,r) for r in excluded): continue
        if actual.get(path)!=expected.get(path): changes.append(path)
    if changes: raise ValueError(f"Candidate/source diverged outside export exclusions: {changes}")
    with tempfile.TemporaryDirectory(prefix="cd-graph-source-") as tmp:
        dest = Path(tmp)
        with ZipFile(archive) as zip:
            if zip.testzip(): raise ValueError("Archive CRC mismatch")
            zip.extractall(dest)
        assert all(digest(dest/k).upper()==v for k,v in files.items())
        assert not (dest/"combat-designer/.godot").exists()
        for name, opts in [("import",["--import"]),("editor",["--editor","--quit-after","30"]),
                           ("graph-play",["--quit-after","80","res://samples/phase3/authoring_lab.tscn","--",
                                          "--review-graph=res://samples/phase4/playable_graph.tres"]),
                           ("charge-play",["--quit-after","80","res://samples/phase3/authoring_lab.tscn","--",
                                           "--review-graph=res://samples/phase4/charge/charge_graph.tres"])]:
            process = subprocess.run([str(engine),"--headless","--path",str(dest/"combat-designer"),*opts],
                                     env=os.environ|{"APPDATA":str(dest/"profile"),"LOCALAPPDATA":str(dest/"profile")},
                                     capture_output=True,timeout=120)
            contents = (process.stdout+process.stderr).decode("utf8",errors="replace")
            (out/(name+".log")).write_text(contents,encoding="utf8")
            if process.returncode or "ERROR:" in contents or ("play" in name and "时间轴试招" not in contents):
                raise RuntimeError(f"{name} failed: {contents}")
    write_json(out/"verification.json",{"passed":True,"archive":archive.name,"sha256":digest(archive),
        "files":files,"source_files_checked":len(files),"outside_export_exclusions":changes,
        "guide_links":[p.relative_to(ROOT).as_posix() for p in sorted(linked)],
        "clean_engine_runs":["import","editor","graph-play","charge-play"],"editor_sha256":digest(engine),
        "project_entry":"combat-designer/project.godot","guides":GUIDES})
    print(archive,digest(archive))


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--engine",type=Path,default=Path("D:/GitRepo/ProjectSNG/GD-SNG/bin/godot.windows.editor.x86_64.console.exe"))
    parser.add_argument("--evidence",type=Path,default=E)
    args=parser.parse_args()
    package(args.engine.resolve(),args.evidence.resolve())
