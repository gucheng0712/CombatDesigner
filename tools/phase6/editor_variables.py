"""Drive native controls in a disposable project, exercise the saved graph, reload it cold."""
import argparse
import gzip
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
ENGINE = Path("D:/GitRepo/ProjectSNG/GD-SNG/bin/godot.windows.editor.x86_64.console.exe")


def check(project, engine, output, screens):
    output.mkdir(parents=True, exist_ok=True)
    (output / "verification.json").unlink(missing_ok=True)
    with tempfile.TemporaryDirectory(prefix="cd-variable-editor-") as temp:
        copy = Path(temp) / "project"
        shutil.copytree(project, copy, ignore=shutil.ignore_patterns(".godot"))
        plugins = copy / "addons/variable_acceptance"
        plugins.mkdir()
        shutil.copyfile(HERE / "editor_variables.gd", plugins / "driver.gd")
        (plugins / "plugin.cfg").write_text(
            '[plugin]\nname="Variable test"\ndescription=""\nauthor=""\nversion="1"\nscript="driver.gd"\n',
            encoding="utf8",
        )
        cfg = copy / "project.godot"
        key = 'editor/plugin.cfg"'
        cfg.write_text(cfg.read_text(encoding="utf8").replace(key, key + ', "res://addons/variable_acceptance/plugin.cfg"'), encoding="utf8")
        profile = Path(temp) / "profile"
        env = dict(os.environ, APPDATA=str(profile), LOCALAPPDATA=str(profile))
        if screens:
            settings = profile / "Godot"
            settings.mkdir(parents=True)
            version = subprocess.check_output([str(engine), "--version"], text=True).strip().split(".")
            (settings / f"editor_settings-{version[0]}.{version[1]}.tres").write_text(
                '[gd_resource type="EditorSettings" format=3]\n\n[resource]\n'
                'interface/editor/localization/editor_language = "zh_Hans"\n'
                'interface/editor/appearance/display_scale = 2\n', encoding="utf8")
            for page in ("variables", "conditions"):
                (output / f"{page}.png").unlink(missing_ok=True)
        for name, args in [
            ("import", ["--import"]),
            ("edit", ["--editor", "--max-fps", "30", "--quit-after", "800"]),
            ("trace", ["--script", str(HERE / "editor_trace.gd"), "--", (output / "trace.json").as_posix()]),
            ("cold", ["--editor", "--max-fps", "30", "--quit-after", "800"]),
        ]:
            report = output / (name + ".json")
            report.unlink(missing_ok=True)
            if name in ("edit", "cold"):
                env.update(CD_VARIABLE_OUT=output.as_posix(), CD_VARIABLE_COLD=str(int(name == "cold")))
            log = output / (name + ".log")
            display = ["--single-window", "--resolution", "1480x900"] if screens and name == "edit" else ["--headless"]
            command = [str(engine), *display, "--path", str(copy), *args]
            with log.open("wb") as stream:
                proc = subprocess.run(command, stdout=stream, stderr=subprocess.STDOUT, timeout=120, env=env)
            if proc.returncode or b"ERROR:" in log.read_bytes() or (name != "import" and not report.exists()):
                raise RuntimeError(f"Editor check failed: {log}")
        shutil.copyfile(copy / "samples/phase5/free_air/free_graph.tres", output / "edited-graph.tres")
        results = [json.loads((output / (item + ".json")).read_bytes()) for item in ("edit", "cold", "trace")]
        if not all(r["passed"] and all(r["checks"].values()) for r in results[:2]) or len({r["revision"] for r in results}) != 1:
            raise RuntimeError("Cold-load mismatch")
        if screens and not all((output / f"{page}.png").is_file() for page in ("variables", "conditions")):
            raise RuntimeError("Private desktop frames missing")
        (output / "trace.json.gz").write_bytes(gzip.compress((output / "trace.json").read_bytes(), mtime=0))
        paths = ["edit.json", "cold.json", "edited-graph.tres"]
        if screens:
            paths.extend(["conditions.png", "variables.png"])
        paths.append("trace.json.gz")
        summary = {
            "passed": True,
            "method": ("Native GD-SNG editor widgets in a disposable project. "
                       + ("Private Windows desktop during initial edit, " if screens else "Headless initial edit, ")
                       + "headless combat replay, cold editor reload."),
            "replay": "python -B tools/phase6/editor_variables.py "
                      + ("--screens --output build/phase6/editor_screens" if screens else "--output build/phase6/editor"),
            "graph_revision": results[2]["revision"],
            "initial_checks": len(results[0]["checks"]),
            "cold_checks": len(results[1]["checks"]),
            "files": {name: hashlib.sha256((output / name).read_bytes()).hexdigest().upper() for name in paths},
        }
        (output / "verification.json").write_text(json.dumps(summary, indent=2) + "\n", encoding="utf8")
        print("Native editor: passed", [len(r["checks"]) for r in results[:2]])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--engine", type=Path, default=ENGINE)
    parser.add_argument("--project", type=Path, default=ROOT / "combat-designer")
    parser.add_argument("--output", type=Path, default=ROOT / "build/phase6/editor")
    parser.add_argument("--screens", action="store_true", help="Use a separate Windows desktop for editor screenshots")
    parser.add_argument("--worker", help=argparse.SUPPRESS)
    args = parser.parse_args()
    if args.screens:
        sys.path.insert(0, str(HERE.parent / "phase5"))
        from verify_isolated_window import require_private_desktop, run_isolated
        if not args.worker:
            raise SystemExit(run_isolated())
        require_private_desktop(args.worker)
    check(args.project.resolve(), args.engine.resolve(), args.output.resolve(), args.screens)

