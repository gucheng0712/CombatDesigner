"""Edit a B2 window through a live editor session and replay three independent project loads."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
ENGINE = Path("D:/GitRepo/ProjectSNG/GD-SNG/bin/godot.windows.editor.x86_64.console.exe")


def run(cmd, log, env=None):
    with log.open("wb") as stream:
        subprocess.run(cmd, env=env, stdout=stream, stderr=subprocess.STDOUT, check=True, timeout=150)
    if "SCRIPT ERROR:" in log.read_text(encoding="utf8", errors="replace"):
        raise RuntimeError(f"Godot script error in {log}")


def main():
    parser = argparse.ArgumentParser(__doc__)
    parser.add_argument("--engine", type=Path, default=ENGINE)
    parser.add_argument("--project", type=Path, default=ROOT / "combat-designer")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--headless-editors", action="store_true")
    args = parser.parse_args()
    output = args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="cd-air-author-") as temp:
        project = Path(temp) / "project"
        shutil.copytree(args.project, project, ignore=shutil.ignore_patterns(".godot"))
        driver = project / "addons" / "air_acceptance"
        driver.mkdir()
        shutil.copyfile(Path(__file__).with_name("air_editor_driver.gd"), driver / "driver.gd")
        (driver / "plugin.cfg").write_text('[plugin]\nname="Air acceptance"\ndescription=""\nauthor=""\nversion="1"\nscript="driver.gd"\n')
        cfg = project / "project.godot"
        key = 'editor/plugin.cfg"'
        cfg.write_text(cfg.read_text(encoding="utf8").replace(key, key + ', "res://addons/air_acceptance/plugin.cfg"'), encoding="utf8")
        cmd = [str(args.engine), "--path", str(project)]
        run(cmd + ["--headless", "--import"], output / "import.log")
        action = project / "samples/phase5/air/air_first.tres"
        original = action.read_bytes()
        for variant in ("original", "edited", "restored"):
            if variant in ("edited", "restored"):
                shutil.copyfile(output / (variant+".tres"), action)
            else:
                action.write_bytes(original)
            folder = output / variant
            args_game = ["--headless", "--fixed-fps", "60", "--quit-after", "500", "--", "--phase2-check=air-combo",
                         "--air-case=normal", "--air-case=guard", "--evidence-dir=" + folder.as_posix()]
            if variant == "edited":
                args_game.append("--air-window-edited")
            run(cmd + args_game, output / (variant+"-game.log"))
            assert json.loads((folder/"air-results.json").read_text(encoding="utf8"))["passed"]
            if variant != "restored":
                env = dict(os.environ, CD_AIR_EDITOR_OUT=output.as_posix(), CD_AIR_COLD=str(int(variant == "edited")))
                editor_args = ["--headless"] if args.headless_editors else ["--single-window", "--resolution", "1320x800"]
                run(cmd + ["--editor", "--max-fps", "30", *editor_args], output / (variant+"-editor.log"), env)
        report = {}
        for case in ("normal", "guard"):
            old, edited, restored = (json.loads((output/group/(case+".json")).read_text(encoding="utf8"))
                                     for group in ("original", "edited", "restored"))
            differences = [a["step"] for a,b in zip(old, edited, strict=True) if a != b]
            assert old == restored
            assert (differences[0] if differences else None) == (64 if case == "normal" else None)
            report[case] = {"first_difference": differences[0] if differences else None, "restored": True}
        (output/"verification.json").write_text(json.dumps({"passed": True, "routes": report}, indent=2))


if __name__ == "__main__":
    main()
