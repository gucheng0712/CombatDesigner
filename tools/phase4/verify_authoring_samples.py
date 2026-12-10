"""Check the charge boundaries and one independent plugin consumer using clean Godot projects."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[2]
HOST = ROOT / "combat-designer"
ADDON = Path("addons/combat_designer")
EXAMPLE = ROOT / "examples/relay-yard"
ENGINE = Path("D:/GitRepo/ProjectSNG/GD-SNG/bin/godot.windows.editor.x86_64.console.exe")


def sha(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def members(source: Path):
    for item in sorted(source.rglob("*")):
        relative = item.relative_to(source)
        if item.is_file() and not any(part.startswith(".") for part in relative.parts):
            yield relative, item


def launch(engine, project, args, log, env):
    command = [str(engine), "--headless", "--path", str(project), *map(str, args)]
    result = subprocess.run(command, cwd=project, env=env, text=True, errors="replace",
                            encoding="utf-8", stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=120)
    log.write_text(result.stdout, encoding="utf-8")
    if result.returncode or "SCRIPT ERROR:" in result.stdout or "ERROR:" in result.stdout:
        raise RuntimeError(f"{log}: {result.stdout[-5200:]}")
    return {"args": command[1:], "exit_code": result.returncode, "log": log.name}


def run(engine, evidence, work, section, record):
    env = os.environ.copy()
    env["APPDATA"] = str(work / "appdata")
    (work / "appdata").mkdir(exist_ok=True)
    if section in ("all", "charge"):
        project = work / "charge"
        project.mkdir()
        output = evidence / "charge"
        output.mkdir(exist_ok=True, parents=True)
        shutil.copytree(HOST / ADDON, project / ADDON)
        for rel in ("samples/phase4/charge", "tests/phase4"):
            (project / rel).mkdir(parents=True)
        shutil.copytree(HOST / "samples/phase4/charge", project / "samples/phase4/charge", dirs_exist_ok=True)
        shutil.copy2(HOST / "tests/phase4/charge_check.gd", project / "tests/phase4")
        (project / "project.godot").write_text(
            'config_version=5\n[application]\nconfig/name="Charge acceptance"\n'
            'run/main_scene="res://samples/phase4/charge/charge_lab.tscn"\n', encoding="utf-8")
        cmds = [launch(engine, project, ["--import"], output / "cold-import.log", env)]
        for mode, name in [("base", "boundaries"), ("edit", "timeline-edit"), ("edited", "edited-boundaries")]:
            cmds.append(launch(engine, project, ["--script", "res://tests/phase4/charge_check.gd",
                        "--", output / f"{name}.json", mode], output / f"{name}.log", env))
        cmds.append(launch(engine, project, ["--quit-after", "4"], output / "sample-startup.log", env))
        (output / "verification.json").write_text(json.dumps({"engine_sha256":sha(engine),
            "fixture_revision":sha(HOST / "samples/phase4/charge/charge_graph.tres"),
            "input_source":"fixed-step synthetic keyboard intents; clean processes for edit and reload",
            "commands":cmds},ensure_ascii=False,indent=2), encoding="utf-8")
    if section in ("all", "relay"):
        output = evidence / "reuse"
        output.mkdir(exist_ok=True, parents=True)
        archive = output / "CombatDesigner-relay-project.zip"
        hashes = {}
        with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as z:
            for rel, item in members(EXAMPLE):
                z.write(item, rel.as_posix())
            for rel, item in members(HOST / ADDON):
                name = (ADDON / rel).as_posix()
                hashes[name] = sha(item)
                z.write(item, name)
        project = work / "relay-inspect"
        with zipfile.ZipFile(archive) as z:
            z.extractall(project)
            names = sorted(z.namelist())
        assert all(not p.startswith(("samples/", ".godot/", "tests/phase2", "assets/")) for p in names)
        assert all(sha(project / name) == h for name,h in hashes.items())
        dependencies = set()
        import re
        for rel in names:
            if Path(rel).suffix not in {".gd",".tres",".tscn",".godot",".cfg"}:
                continue
            for dep in re.findall(r'res://[^"\s)]+', (project / rel).read_text(encoding="utf-8-sig")):
                if dep.endswith((".gd",".tres",".tscn",".cfg")):
                    dependencies.add(dep)
        missing = sorted(dep for dep in dependencies if not (project / dep[6:]).exists())
        if missing:
            raise ValueError(f"Unresolved static paths: {missing}")
        cmds = [launch(engine, project, ["--import"], output/"cold-import.log", env),
                launch(engine, project, ["--editor","--quit-after","10"], output/"cold-editor.log", env),
                launch(engine, project, ["--quit-after","4"], output/"play.log", env)]
        def probe(path, mode):
            cmds.append(launch(engine, path, ["--script", "res://verify/relay_check.gd", "--",
                output/f"{mode}.json",mode], output/f"{mode}.log", env))
        probe(project,"baseline")
        if record:
            # Keep the delivery untouched. The input driver is installed only after extracting the ZIP.
            shutil.copyfile(Path(__file__).with_name("relay_play_capture.gd"), project/"relay_play_capture.gd")
            movie = work/"relay-play.avi"
            with (output/"recording.log").open("wb") as log:
                subprocess.run([str(engine),"--path",str(project),"--rendering-method","gl_compatibility",
                    "--position","30,40","--resolution","820x460","--write-movie",str(movie),
                    "--fixed-fps","15","--script","res://relay_play_capture.gd"],stdout=log,
                    stderr=subprocess.STDOUT,check=True,timeout=45,env=env)
            subprocess.run(["ffmpeg","-v","error","-y","-i",str(movie),"-an","-c:v","libx264",
                "-pix_fmt","yuv420p","-crf","22","-movflags","+faststart",str(output/"relay-play.mp4")],check=True)
            subprocess.run(["ffmpeg","-v","error","-y","-ss","3","-i",str(output/"relay-play.mp4"),
                "-frames:v","1",str(output/"relay-play.png")],check=True)
            (project/"relay_play_capture.gd").unlink()
            uid = project/"relay_play_capture.gd.uid"
            if uid.exists():
                uid.unlink()
        temp_project = work / "relay-mutation"
        with zipfile.ZipFile(archive) as z:
            z.extractall(temp_project)
        cmds.append(launch(engine, temp_project, ["--import"], output / "mutation-import.log", env))
        condition = temp_project / "extensions/target_distance.gd"
        original = condition.read_bytes()
        condition.unlink()
        probe(temp_project, "missing")
        condition.write_bytes(original)
        probe(temp_project, "restored")
        probe(temp_project, "edit")
        probe(temp_project, "edited")
        report = {"engine":str(engine),"engine_sha256":sha(engine),"archive":archive.name,
                  "zip_sha256":sha(archive),"plugin_files_sha256":hashes,
                  "static_res_paths":sorted(dependencies),"unresolved_paths":missing,
                  "members":names,"cold_start_included_cache":False,"dependency":"GD-SNG and the packaged addon",
                  "commands":cmds}
        (output/"dependency-manifest.json").write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding="utf-8")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--engine", type=Path, default=ENGINE)
    p.add_argument("--evidence-dir", type=Path, default=ROOT/"docs/godot/evidence/phase4")
    p.add_argument("--work-dir",type=Path,help="New or empty directory in which to keep the extracted project")
    p.add_argument("--section",choices=("charge","relay","all"),default="all")
    p.add_argument("--record", action="store_true", help="Also capture the real relay scene using GD-SNG and FFmpeg")
    args = p.parse_args()
    if args.work_dir:
        work = args.work_dir.resolve()
        work.mkdir(exist_ok=True, parents=True)
        if any(work.iterdir()):
            p.error("--work-dir must be empty")
        run(args.engine.resolve(),args.evidence_dir.resolve(),work,args.section,args.record)
    else:
        with tempfile.TemporaryDirectory(prefix="combatdesigner-authoring-") as temp:
            run(args.engine.resolve(),args.evidence_dir.resolve(),Path(temp),args.section,args.record)
