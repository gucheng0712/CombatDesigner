"""Exercise a real graphical GD-SNG editor in an isolated copy, using its native controls."""
import argparse
import json
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
TARGET = Path("samples/phase2/actions/playable/light_attack.tres")
ENGINE = Path("D:/GitRepo/ProjectSNG/GD-SNG/bin/godot.windows.editor.x86_64.console.exe")


def run():
    parser = argparse.ArgumentParser(__doc__)
    parser.add_argument("--engine", type=Path, default=ENGINE)
    parser.add_argument("--output", type=Path, required=True)
    suite = parser.add_mutually_exclusive_group()
    suite.add_argument("--forms", action="store_true", help="Exercise numeric fields, regions and curves in the headless editor")
    suite.add_argument("--cancel", action="store_true", help="Verify drag cancellation, focus loss, and switching documents")
    args = parser.parse_args()
    out = args.output.resolve()
    out.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory(prefix="cd-authoring-") as temp:
        base = Path(temp)
        project = base / "project"
        shutil.copytree(ROOT / "combat-designer", project, ignore=shutil.ignore_patterns(".godot"))
        driver = project / "addons" / "gui_acceptance"
        driver.mkdir()
        shutil.copy(Path(__file__).with_name("editor_driver.gd"), driver / "driver.gd")
        (driver / "plugin.cfg").write_text('[plugin]\nname="GUI acceptance"\ndescription="Isolated editor verification"\nauthor="CombatDesigner"\nversion="1.0"\nscript="driver.gd"\n', encoding="utf8")
        config = project / "project.godot"
        config.write_text(config.read_text(encoding="utf8").replace('editor/plugin.cfg")','editor/plugin.cfg", "res://addons/gui_acceptance/plugin.cfg")'), encoding="utf8")
        # Preserve the host project's original imported animations, including generated UID mappings.
        old_cache = ROOT / "combat-designer" / ".godot"
        if old_cache.is_dir():
            shutil.copytree(old_cache, project / ".godot", ignore=shutil.ignore_patterns("editor", "shader_cache", "mono"))
        cmd = [str(args.engine.resolve()), "--path", str(project)]
        with (out / "import.log").open("wb") as log:
            subprocess.run(cmd + ["--headless", "--import"], stdout=log, stderr=subprocess.STDOUT, check=True, timeout=160)
        clips = []
        modes = ["forms","files"] if args.forms else ["edit", "reopen", "restore", "cold"]
        if args.cancel:
            modes = ["cancel"]
        for mode in modes:
            if mode == "restore":
                shutil.copyfile(out / "edit" / "before.tres", project / TARGET)
            phase = out if args.cancel else out / mode
            phase.mkdir(exist_ok=True)
            footage = base / mode
            footage.mkdir()
            (footage / "frames").mkdir()
            env = dict(os.environ, CD_TIMELINE_OUT=footage.as_posix(), CD_TIMELINE_MODE=mode)
            with (phase / "process.log").open("wb") as log:
                try:
                    display = ["--headless"] if args.forms or args.cancel else ["--position", "20,35"]
                    result = subprocess.run(cmd + display + ["--editor", "--single-window", "--resolution", "1360x800", "--max-fps", "30"], env=env, stdout=log, stderr=subprocess.STDOUT, timeout=120)
                finally:
                    for item in footage.iterdir():
                        if item.is_file():
                            shutil.copy2(item, phase)
            report = json.loads((phase / "observations.json").read_text(encoding="utf8"))
            if result.returncode or not report["checks"] or not all(c["pass"] for c in report["checks"]):
                raise RuntimeError(f"Editor {mode} failed, see {phase}")
            if args.forms or args.cancel:
                print(f"PASS editor {mode}, {len(report['checks'])} checks",flush=True)
                continue
            if mode in ("edit","restore"):
                subprocess.run(cmd + ["--headless","--script",str(Path(__file__).with_name("compare_editor_resources.gd")), "--", phase.as_posix()],check=True)
            clip = base / (mode + ".mp4")
            subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-framerate", "5", "-i", str(footage / "frames" / "%05d.jpg"), "-vf", "scale=1360:800:force_original_aspect_ratio=decrease,pad=1360:800:(ow-iw)/2:(oh-ih)/2", "-c:v", "libx264", "-crf", "22", "-pix_fmt", "yuv420p", str(clip)],check=True)
            clips.append(clip)
            print(f"PASS editor {mode}, {len(report['checks'])} checks",flush=True)
        if args.forms or args.cancel:
            return
        manifest = base / "segments.txt"
        manifest.write_text("".join("file '"+p.as_posix()+"'\n" for p in clips),encoding="utf8")
        subprocess.run(["ffmpeg","-loglevel","error","-y","-f","concat","-safe","0","-i",str(manifest),"-c","copy","-movflags","+faststart",str(out/"timeline-session.mp4")],check=True)


if __name__ == "__main__":
    run()
