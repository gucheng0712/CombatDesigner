"""Build the reviewable GD-SNG source project and validate an independent, clean extraction."""
import argparse
import fnmatch
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[2]
PROJECT = ROOT / "combat-designer"
GUIDE = ROOT / "docs/godot/时间轴操作.md"
EVIDENCE = ROOT / "docs/godot/evidence/phase3"
EXTENSIONS = {".gd",".tscn",".tres",".uid",".svg",".import",".cfg",".godot",".py",".glb",".png",".txt",".md"}
ANSI = re.compile(r"\x1b\[[0-9;]*[mK]")


def sha(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest().upper()


def add_project(archive):
    names = {}
    source_paths = [p for p in PROJECT.iterdir() if p.is_file()]
    for root in ("addons", "samples", "tests"):
        for p in (PROJECT / root).rglob("*"):
            if p.is_file() and not any(part == "__pycache__" or part.startswith("revision-") for part in p.parts):
                source_paths.append(p)
    for src in [*source_paths, GUIDE]:
        rel = src.relative_to(ROOT).as_posix()
        data = src.read_bytes()
        names[rel] = hashlib.sha256(data).hexdigest().upper()
        entry = ZipInfo(rel)
        entry.compress_type = ZIP_DEFLATED
        archive.writestr(entry, data)
    intro = ("# CombatDesigner 战斗时间轴\n\n"
             "用 GD-SNG 4.8.rc.custom_build.a98fd89c1 导入 [编辑工程](./combat-designer/project.godot)。"
             "进入编辑器顶部的「战斗时间轴」，从试玩横斩开始改招。\n\n"
             "[阅读时间轴操作手册](./docs/godot/时间轴操作.md)\n").encode("utf-8")
    entry = ZipInfo("开始使用.md")
    entry.compress_type = ZIP_DEFLATED
    archive.writestr(entry, intro)
    names[entry.filename] = hashlib.sha256(intro).hexdigest().upper()
    return names


def compare_candidate(names):
    path = EVIDENCE / "candidate/windows/project-files.json"
    expected = {r["path"]:r["sha256"].upper() for r in json.loads(path.read_text(encoding="utf-8-sig"))}
    observed = {k.removeprefix("combat-designer/"):v for k,v in names.items()
                if k.startswith("combat-designer/") and Path(k).suffix.lower() in EXTENSIONS}
    preset = (PROJECT / "export_presets.cfg").read_text(encoding="utf8").split("[preset.2]")[1].split("[preset.2.options]")[0]
    excluded = re.search(r'^exclude_filter="([^"]*)"', preset, re.M).group(1).split(",")
    absent_from_package = lambda key: any(fnmatch.fnmatchcase(key,rule) for rule in excluded)
    diffs = [{"path":k, "candidate":expected.get(k), "project":observed.get(k), "excluded_by_export_preset":absent_from_package(k)}
             for k in sorted(expected.keys() | observed.keys()) if expected.get(k) != observed.get(k)]
    return {"candidate_manifest":path.relative_to(ROOT).as_posix(),"candidate_manifest_sha256":sha(path),
            "candidate_source_file_count":len(expected),"project_source_file_count_with_manifest_extensions":len(observed),
            "compared_including_added_and_removed":len(expected.keys() | observed.keys()),
            "preset_excludes":excluded,"matching_outside_export_exclusions":sum(not absent_from_package(k) and v==observed.get(k) for k,v in expected.items()),
            "differences_outside_export_exclusions":sum(not d["excluded_by_export_preset"] for d in diffs),"differences":diffs}


def engine_step(engine, project, options, output, env=None):
    cmd = [str(engine),"--headless","--path",str(project),*options]
    result = subprocess.run(cmd,stdin=subprocess.DEVNULL,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,env=env,timeout=120)
    content = ANSI.sub("",result.stdout.decode("utf-8",errors="replace"))
    output.write_text(content,encoding="utf-8")
    if result.returncode or re.search(r"^(?:SCRIPT )?ERROR:",content,re.M):
        raise RuntimeError(f"{output}: GD-SNG exit {result.returncode}; inspect the saved engine log")
    return {"arguments":["--headless","--path","<fresh extraction>/combat-designer",*options],
            "exit_code":result.returncode,"log":output.name,"sha256":sha(output)}


def verify(engine, out, archive_path, names):
    with tempfile.TemporaryDirectory(prefix="CombatDesigner-project-review-") as temp:
        unpack = Path(temp).resolve()
        with ZipFile(archive_path) as arc:
            if arc.testzip() is not None:
                raise ValueError("CRC failure in source archive")
            arc.extractall(unpack)
        if any(sha(unpack/n) != h for n,h in names.items()):
            raise ValueError("Extracted bytes differ from source")
        guide_path = unpack / GUIDE.relative_to(ROOT)
        targets = []
        for link in re.findall(r"\]\(([^)]+)\)",guide_path.read_text(encoding="utf8")):
            if "://" not in link and not link.startswith("#"):
                p = (guide_path.parent / link.split("#")[0]).resolve()
                if not p.exists() or not p.is_relative_to(unpack):
                    raise ValueError(f"Unresolved guide link {link}")
                targets.append(p.relative_to(unpack).as_posix())
        project = unpack / "combat-designer"
        assert not (project/".godot").exists()
        imported = engine_step(engine,project,["--import"],out/"project-package-import.log")
        # First start of the unmodified extraction, with no helper add-on.
        opened = engine_step(engine,project,["--editor","--quit-after","45"],out/"project-package-open.log")
        # A passive observer records the actual plugin instance and loaded model on a second editor start.
        observer = project / "addons/pack_review_probe"
        observer.mkdir()
        shutil.copyfile(Path(__file__).with_name("project_probe.gd"),observer/"probe.gd")
        (observer/"plugin.cfg").write_text('[plugin]\nname="Package review"\ndescription=""\nauthor="CombatDesigner"\nversion="1"\nscript="probe.gd"\n',encoding="utf-8")
        cfg = project/"project.godot"
        text = cfg.read_text(encoding="utf8")
        old = '"res://addons/combat_designer/editor/plugin.cfg")'
        if old not in text:
            raise ValueError("Source project does not enable the product plugin")
        cfg.write_text(text.replace(old,old[:-1]+', "res://addons/pack_review_probe/plugin.cfg")'),encoding="utf-8")
        observer_report = unpack/"observer.json"
        live = engine_step(engine,project,["--editor"],out/"project-package-probe.log",
                           dict(os.environ,CD_EDITOR_PACKAGE_REPORT=str(observer_report)))
        observed = json.loads(observer_report.read_text(encoding="utf8"))
        if not observed["passed"]:
            raise ValueError(observed)
    return {"cache_absent_before_import":True,"crc_and_all_source_hashes_verified_after_extraction":True,
            "guide_links_verified":targets,"independent_import":imported,"unmodified_editor_start":opened,
            "observer_note":"A temporary read-only observer add-on was added only to the extracted verification directory after the unmodified start. The archive does not contain this helper.",
            "live_plugin_probe":live,"live_observations":observed}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--engine",type=Path,default=Path("D:/GitRepo/ProjectSNG/GD-SNG/bin/godot.windows.editor.x86_64.console.exe"))
    parser.add_argument("--output",type=Path, default=EVIDENCE/"editor")
    args = parser.parse_args()
    engine,out = args.engine.resolve(),args.output.resolve()
    out.mkdir(parents=True,exist_ok=True)
    final = out/"CombatDesigner-timeline-project.zip"
    stage = final.with_suffix(".tmp.zip")
    with ZipFile(stage,"w",compression=ZIP_DEFLATED) as archive:
        names = add_project(archive)
    report = verify(engine,out,stage,names)
    report.update({"archive":final.name, "archive_sha256":sha(stage),"archive_size_bytes":stage.stat().st_size,
                   "archive_file_count":len(names),"source_project_files":sum(k.startswith("combat-designer/") for k in names),
                   "project_entry":"combat-designer/project.godot","guide":"docs/godot/时间轴操作.md",
                   "engine_version":subprocess.check_output([str(engine),"--version"],text=True).strip(),
                   "engine_console_sha256":sha(engine),"candidate_source_comparison":compare_candidate(names),
                   "files":dict(sorted(names.items()))})
    stage.replace(final)
    (out/"project-package.json").write_text(json.dumps(report,ensure_ascii=False,indent=2)+"\n",encoding="utf8")
    print(f"{final.name}: {len(names)} files, SHA-256 {report['archive_sha256']}")
    print("Outside preset exclusions:",report["candidate_source_comparison"]["differences_outside_export_exclusions"])


if __name__ == "__main__":
    main()
