"""Rebuild the charge timeline and independent host graph from blank in a graphical GD-SNG editor."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
from verify_authoring_samples import ADDON, ENGINE, EXAMPLE, HOST, ROOT, launch

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--engine", type=Path, default=ENGINE)
parser.add_argument("--evidence-dir", type=Path, default=ROOT / "docs/godot/evidence/phase4")
parser.add_argument("--section", choices=("charge","relay","all"), default="all")
args = parser.parse_args()
engine = args.engine.resolve()
for label in ("charge","relay") if args.section == "all" else (args.section,):
    output = args.evidence_dir.resolve() / ("charge" if label == "charge" else "reuse") / "construction"
    output.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory(prefix="cd-editor-author-") as temp:
        project = Path(temp) / "project"
        appdata = Path(temp) / "appdata"
        appdata.mkdir()
        env = dict(os.environ, APPDATA=str(appdata))
        if label == "relay":
            shutil.copytree(EXAMPLE,project)
        else:
            project.mkdir()
            for src in ("samples/phase4/charge","tests/phase4"):
                (project/src).mkdir(parents=True)
            shutil.copytree(HOST/"samples/phase4/charge",project/"samples/phase4/charge",dirs_exist_ok=True)
            shutil.copyfile(HOST/"tests/phase4/charge_check.gd", project/"tests/phase4/charge_check.gd")
            (project/"project.godot").write_text(
                'config_version=5\n[application]\nconfig/name="Charge authoring"\n'
                'run/main_scene="res://samples/phase4/charge/charge_lab.tscn"\n'
                '[editor_plugins]\nenabled=PackedStringArray("res://addons/combat_designer/editor/plugin.cfg")\n'
                '[rendering]\nrenderer/rendering_method="gl_compatibility"\n',encoding="utf-8")
        shutil.copytree(HOST/ADDON,project/ADDON)
        driver = project/"addons/construction"
        driver.mkdir()
        shutil.copyfile(Path(__file__).with_name("sample_construction_driver.gd"),driver/"driver.gd")
        (driver/"plugin.cfg").write_text('[plugin]\nname="Construction acceptance"\ndescription="Verification"\nauthor="CombatDesigner"\nversion="1"\nscript="driver.gd"\n',encoding="utf-8")
        config = project/"project.godot"
        config.write_text(config.read_text(encoding="utf-8").replace('editor/plugin.cfg"', 'editor/plugin.cfg", "res://addons/construction/plugin.cfg"'),encoding="utf-8")
        launch(engine,project,["--import"],output/"import.log",env)
        def open_editor(stage, name):
            stage.mkdir(exist_ok=True)
            env.update(CD_SAMPLE_NAME=name, CD_SAMPLE_OUTPUT=stage.as_posix())
            with (stage/"editor.log").open("wb") as log:
                result = subprocess.run([str(engine),"--editor","--path",str(project),"--single-window","--resolution","1320x820","--max-fps","24","--rendering-method","gl_compatibility"],
                                        stdout=log,stderr=subprocess.STDOUT,env=env,timeout=45)
            logtext = (stage/"editor.log").read_text(encoding="utf-8",errors="replace")
            if result.returncode or "SCRIPT ERROR:" in logtext or "ERROR:" in logtext:
                raise RuntimeError(logtext[-3000:])
            assert not json.loads((stage/"construction.json").read_text(encoding="utf-8"))["errors"]
        open_editor(output,label)
        if label == "relay":
            src = project/"actions/constructed.tres"
            dest = project/"actions/relay_graph.tres"
            script = "res://verify/relay_check.gd"
            mode = "baseline"
        else:
            src = project/"constructed.tres"
            dest = project/"samples/phase4/charge/charging.tres"
            script = "res://tests/phase4/charge_check.gd"
            mode = "base"
        shutil.copyfile(src, output/"constructed.tres")
        src.replace(dest)
        launch(engine,project,["--script",script,"--",output/"cold-replay.json", mode],output/"cold-replay.log",env)

        stage = output/"edited"
        open_editor(stage, label+"_edit")
        launch(engine,project,["--script",script,"--",stage/"cold-replay.json","edited"],stage/"cold-replay.log",env)
