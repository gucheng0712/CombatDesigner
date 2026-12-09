"""Export three isolated play projects; the two edited resources are actual editor saves."""
import argparse
import concurrent.futures
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "combat-designer"
EVIDENCE = ROOT / "docs/godot/evidence/phase3"
ACTION = Path("samples/phase2/actions/playable/light_attack.tres")
GROUPS = {"candidate": None, "window": "variant.tres", "restored": "restored.tres"}


def export(group, engine, output, saves):
    stage_parent = ROOT / "build/phase3"
    stage_parent.mkdir(exist_ok=True, parents=True)
    destination = output / group / "windows"
    destination.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory(prefix=group+"-", dir=stage_parent) as temp:
        project = Path(temp) / "game"
        shutil.copytree(SOURCE, project, ignore=shutil.ignore_patterns(".godot",".git","__pycache__","revision-*"))
        resource = SOURCE / ACTION if GROUPS[group] is None else saves / GROUPS[group]
        shutil.copyfile(resource, project / ACTION)
        log = destination / "import.log"
        with log.open("w",encoding="utf-8") as stream:
            subprocess.run([str(engine/"godot.windows.editor.x86_64.console.exe"), "--headless", "--path", str(project),
                            "--import"], stdout=stream, stderr=subprocess.STDOUT, check=True, timeout=180)
        if "ERROR:" in log.read_text(encoding="utf-8"):
            raise ValueError(f"Import errors: {log}")
        name = "CombatDesigner-phase3" + ("" if group == "candidate" else "-"+group) + "-win64.zip"
        subprocess.run(["pwsh","-NoProfile","-File",str(ROOT/"tools/export_phase1_windows.ps1"),
                        "-Phase","3","-EngineBin",str(engine),"-OutputDirectory",str(destination),
                        "-ProjectDirectory",str(project),"-ArchiveName",name],check=True,timeout=240)
        source_name = resource.relative_to(ROOT).as_posix() if resource.is_relative_to(ROOT) else resource.as_posix()
        lineage = {"resource":source_name,"installed_as":ACTION.as_posix(),
                   "sha256":hashlib.sha256(resource.read_bytes()).hexdigest()}
        (destination/"action-input.json").write_text(json.dumps(lineage,indent=2)+"\n", encoding="utf-8")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--engine-bin",type=Path,required=True)
    parser.add_argument("--output",type=Path,default=EVIDENCE)
    parser.add_argument("--editor-saves",type=Path,default=EVIDENCE/"editor/edit")
    parser.add_argument("--groups",nargs="+",choices=list(GROUPS),default=list(GROUPS))
    args = parser.parse_args()
    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as pool:
        for future in [pool.submit(export,g,args.engine_bin.resolve(),args.output.resolve(),args.editor_saves.resolve()) for g in args.groups]:
            future.result()
