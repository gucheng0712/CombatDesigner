"""Archive an independent consumer, import a fresh extraction and replay its own arena."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[2]
HOST = ROOT / "combat-designer"
PLUGIN = Path("addons/combat_designer")
ENGINE = Path("D:/GitRepo/ProjectSNG/GD-SNG/bin/godot.windows.editor.x86_64.console.exe")
SAMPLE_REF = re.compile(r'res://(samples/[^"]+\.tres)')


def copy_graph(project):
    actions = project / "actions"
    actions.mkdir()
    todo = [HOST / "samples/phase5/air/fighter.tres"]
    written = {}
    while todo:
        source = todo.pop()
        if source.name in written:
            if source != written[source.name]:
                raise ValueError(f"Ambiguous destination for {source}")
            continue
        written[source.name] = source
        original = source.read_text(encoding="utf-8-sig")
        todo.extend(HOST / relative for relative in SAMPLE_REF.findall(original))
        text = SAMPLE_REF.sub(lambda m: "res://actions/" + Path(m[1]).name, original)
        if source.name == "fighter.tres":
            text = text.replace("[resource]", '[ext_resource type="Resource" path="res://rig/training_pose.tres" id="rig"]\n\n[resource]')
            text += '\npose_rig = ExtResource("rig")\n'
        if source.name == "launcher.tres":
            text = re.sub(r'animation_clip = &"[^"]+"', 'animation_clip = &"Swing"', text)
            text = text.replace('region_id = &"lift_edge"', 'region_id = &"lift_edge"\nreference_mode = 1\nsocket_id = &"weapon_hand"')
            text = text.replace("offset = Vector3(0, 1.1, -1.05)", "offset = Vector3(0, 0.1, -1.05)")
        (actions / source.name).write_text(text, encoding="utf-8")
    return {name: path.relative_to(HOST).as_posix() for name, path in written.items()}


def run(engine, evidence, record):
    evidence.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory(prefix="cd5-consumer-") as temp:
        project = Path(temp) / "sources"
        shutil.copytree(ROOT / "examples/air-workshop", project, ignore=shutil.ignore_patterns(".godot"))
        shutil.copytree(HOST / PLUGIN, project / PLUGIN)
        graph_sources = copy_graph(project)
        (project / "rig").mkdir()
        for name in ("training_pose.tres", "training_rig.tscn"):
            text = (HOST / "samples/phase5/poses" / name).read_text(encoding="utf-8")
            (project / "rig" / name).write_text(text.replace("res://samples/phase5/poses/", "res://rig/"), encoding="utf-8")
        (project / "extensions").mkdir()
        shutil.copyfile(HOST / "samples/phase5/air/air_chase_target.gd", project / "extensions/air_chase_target.gd")
        archive = evidence / "CombatDesigner-air-workshop.zip"
        with zipfile.ZipFile(archive, "w", zipfile.ZIP_DEFLATED) as writer:
            for item in sorted(project.rglob("*")):
                if item.is_file():
                    writer.write(item, item.relative_to(project))
        clean = Path(temp) / "extracted"
        with zipfile.ZipFile(archive) as reader:
            reader.extractall(clean)
            members = reader.namelist()
        assert not any(name.startswith((".godot/", "samples/", "tests/")) for name in members)
        commands = []
        result_path = evidence / "air-chain.json"
        for label, arguments in (("cold-import", ["--import"]), ("boot", ["--quit-after", "5"]),
                                 ("air-chain", ["--fixed-fps", "60", "--quit-after", "240", "--", "--report=" + result_path.as_posix()])):
            command = [str(engine), "--headless", "--path", str(clean), *arguments]
            result = subprocess.run(command, text=True, capture_output=True, encoding="utf-8",
                                    errors="replace", cwd=clean, env=os.environ.copy(), timeout=90)
            log = result.stdout + result.stderr
            (evidence / (label + ".log")).write_text(log, encoding="utf-8")
            if result.returncode or "ERROR:" in log:
                raise RuntimeError(f"{label}: code {result.returncode}\n{log[-3000:]}")
            commands.append({"entry":label, "args":arguments, "exit_code":result.returncode})
        data = json.loads(result_path.read_text(encoding="utf-8"))
        assert data["passed"] and data["socket"] == "Wrist" and len(data["steps"]) == 165
        if record:
            movie = Path(temp)/"air-workshop.avi"
            render_result = Path(temp)/"air-workshop.json"
            capture = [str(engine), "--path", str(clean), "--rendering-method", "gl_compatibility", "--disable-vsync",
                       "--resolution","800x450","--write-movie",str(movie),"--fixed-fps","60","--quit-after","240",
                       "--", "--report="+render_result.as_posix()]
            with (evidence/"recording.log").open("wb") as log:
                subprocess.run(capture,cwd=clean,stdout=log,stderr=subprocess.STDOUT,check=True,timeout=90)
            visual = json.loads(render_result.read_text(encoding="utf-8"))
            assert visual["passed"] and visual["events"] == data["events"]
            subprocess.run(["ffmpeg","-loglevel","error","-y","-i",str(movie),"-an","-c:v","libx264",
                            "-pix_fmt","yuv420p","-crf","21",str(evidence/"air-workshop.mp4")], check=True)
            commands.append({"entry":"graphical replay","events_match_headless":True,"video":"air-workshop.mp4"})
        manifest = {"passed":True, "engine":str(engine), "archive":archive.name,
                    "sha256":hashlib.sha256(archive.read_bytes()).hexdigest(),"members":members,
                    "graph_sources":graph_sources,"commands":commands, "socket":"weapon_hand -> Wrist"}
        (evidence/"manifest.json").write_text(json.dumps(manifest,indent=2,ensure_ascii=False),encoding="utf-8")
        print(f"Independent consumer passed, {len(members)} files, {len(data['steps'])} fixed steps")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--engine",type=Path,default=ENGINE)
    parser.add_argument("--evidence-dir",type=Path,default=ROOT/"docs/godot/evidence/phase5/reuse")
    parser.add_argument("--record", action="store_true",help="Capture the independent game's actual window in an MP4 replay")
    options = parser.parse_args()
    run(options.engine.resolve(),options.evidence_dir.resolve(),options.record)
