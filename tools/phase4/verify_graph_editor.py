"""Exercise native graph controls inside isolated graphical GD-SNG editor processes."""
import argparse
import hashlib
import json
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ENGINE = Path("D:/GitRepo/ProjectSNG/GD-SNG/bin/godot.windows.editor.x86_64.console.exe")
GRAPH = Path("samples/phase4/playable_graph.tres")


def main():
    parser = argparse.ArgumentParser(__doc__)
    parser.add_argument("--engine", type=Path, default=ENGINE)
    parser.add_argument("--project", type=Path, default=ROOT / "combat-designer")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--trace", type=Path)
    parser.add_argument("--rule", default="finisher")
    parser.add_argument("--reason", default="required_hit")
    parser.add_argument("--source", default="")
    parser.add_argument("--actor", default="")
    parser.add_argument("--author", action="store_true", help="Author a charge graph through native editor controls")
    parser.add_argument("--navigation", action="store_true", help="Exercise task groups and node relations in a graphical editor")
    args = parser.parse_args()
    output = args.output.resolve()
    output.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory(prefix="cd-graph-ui-") as temp:
        base = Path(temp)
        project = base / "project"
        shutil.copytree(args.project, project, ignore=shutil.ignore_patterns(".godot"))
        cache = args.project / ".godot"
        if cache.exists():
            shutil.copytree(cache, project / ".godot", ignore=shutil.ignore_patterns("editor", "shader_cache"))
        driver = project / "addons" / "graph_acceptance"
        driver.mkdir()
        if args.navigation:
            shutil.copyfile(Path(__file__).with_name("graph_editor_driver.gd"), driver / "base.gd")
            shutil.copyfile(Path(__file__).with_name("graph_navigation_driver.gd"), driver / "driver.gd")
        else:
            shutil.copyfile(Path(__file__).with_name("graph_editor_driver.gd"), driver / "driver.gd")
        (driver / "plugin.cfg").write_text('[plugin]\nname="Graph acceptance"\ndescription="Verification"\nauthor="CombatDesigner"\nversion="1"\nscript="driver.gd"\n', encoding="utf8")
        config = project / "project.godot"
        old = config.read_text(encoding="utf8")
        needle = 'editor/plugin.cfg"'
        if needle not in old:
            raise ValueError("CombatDesigner editor plugin must be enabled")
        config.write_text(old.replace(needle, needle + ', "res://addons/graph_acceptance/plugin.cfg"'), encoding="utf8")
        cmd = [str(args.engine.resolve()), "--path", str(project)]
        environment = dict(os.environ)
        if args.navigation:
            profile = base / "profile"
            settings = profile / "Godot"
            settings.mkdir(parents=True)
            version = subprocess.check_output([str(args.engine.resolve()), "--version"], text=True).strip().split(".")
            (settings / f"editor_settings-{version[0]}.{version[1]}.tres").write_text(
                '[gd_resource type="EditorSettings" format=3]\n\n[resource]\n'
                'interface/editor/localization/editor_language = "zh_Hans"\n'
                'interface/editor/appearance/display_scale = 2\n', encoding="utf8")
            environment.update(APPDATA=str(profile), LOCALAPPDATA=str(profile))
        with (output / "import.log").open("wb") as log:
            subprocess.run(cmd + ["--headless", "--import"], env=environment, stdout=log, stderr=subprocess.STDOUT, timeout=150, check=True)
        clips = []
        modes = ["trace"] if args.trace else (["author","author_cold"] if args.author else ["edit", "reopen", "restored", "linked"])
        if args.navigation:
            modes = ["navigation"]
        for mode in modes:
            phase = output / mode
            phase.mkdir(exist_ok=True)
            if mode in ["reopen","restored"]:
                artifact = "edited.tres" if mode == "reopen" else "restored.tres"
                shutil.copyfile(output / "edit" / artifact, project / GRAPH)
            footage = base / mode
            footage.mkdir()
            (footage / "frames").mkdir()
            env = dict(environment, CD_GRAPH_EDITOR_MODE=mode, CD_GRAPH_EDITOR_OUTPUT=footage.as_posix(),
                       CD_GRAPH_TRACE=args.trace.resolve().as_posix() if args.trace else "", CD_GRAPH_RULES=args.rule,
                       CD_GRAPH_REASON=args.reason, CD_GRAPH_SOURCE=args.source, CD_GRAPH_ACTOR=args.actor)
            with (phase / "process.log").open("wb") as log:
                try:
                    result = subprocess.run(cmd + ["--editor","--single-window","--position","20,35","--resolution","1480x900","--max-fps","30"],
                                      env=env, stdout=log, stderr=subprocess.STDOUT, timeout=100)
                finally:
                    for item in footage.iterdir():
                        if item.is_file():
                            shutil.copyfile(item, phase / item.name)
            report = json.loads((footage / "observations.json").read_text(encoding="utf8"))
            if result.returncode or not all(c["pass"] for c in report["checks"]):
                raise RuntimeError(f"Failed {mode}: {phase}")
            if args.navigation:
                for log_path in (output / "import.log", phase / "process.log"):
                    logtext = log_path.read_text(encoding="utf8", errors="replace")
                    if any(marker in logtext for marker in ("SCRIPT ERROR:", "Parse Error:", "ERROR:")):
                        raise RuntimeError(f"Editor logged errors: {log_path}")
                for name in ("jump.png", "ground-chain.png"):
                    if not (footage / name).is_file():
                        raise RuntimeError(f"Missing screenshot: {name}")
                (phase / "failure.png").unlink(missing_ok=True)
                print(f"PASS {mode} ({len(report['checks'])} checks)", flush=True)
                return
            if mode == "edit":
                subprocess.run(cmd + ["--headless", "--script", str(Path(__file__).with_name("compare_graph_editor.gd")),
                                      "--", phase.as_posix()], check=True)
                for name in ("edited","restored"):
                    folder = output / name
                    folder.mkdir(exist_ok=True)
                    shutil.copyfile(phase / (name+".tres"),folder / "playable_graph.tres")
                if (phase / "before.tres").read_bytes() != (phase / "restored.tres").read_bytes():
                    raise ValueError("Restored graph differs from the signed source bytes")
            clip = base / (mode+".mp4")
            subprocess.run(["ffmpeg","-loglevel","error","-y","-framerate","5","-i",str(footage/"frames"/"%05d.jpg"),
                            "-vf","scale=1480:900:force_original_aspect_ratio=decrease,pad=1480:900:(ow-iw)/2:(oh-ih)/2",
                            "-c:v","libx264","-crf","23","-pix_fmt","yuv420p",str(clip)],check=True)
            clips.append(clip)
            print(f"PASS {mode} ({len(report['checks'])} checks)", flush=True)
        manifest = base / "segments.txt"
        manifest.write_text("".join("file '"+p.as_posix()+"'\n" for p in clips),encoding="utf8")
        subprocess.run(["ffmpeg","-loglevel","error","-y","-f","concat","-safe","0","-i",str(manifest),"-c","copy","-movflags","+faststart",str(output/"session.mp4")],check=True)
        if args.trace:
            (output/"trace-source.json").write_text(json.dumps({"source":str(args.trace),"sha256":hashlib.sha256(args.trace.read_bytes()).hexdigest()},indent=2),encoding="utf8")
            shutil.copyfile(args.trace, output / "report.json")


if __name__ == "__main__":
    main()
