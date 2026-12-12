"""Check extract/edit/decline/save in a real editor, then reopen the project in a second process."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

from verify_air_authoring import ENGINE, ROOT


def main(output, engine):
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="cd-animation-editor-") as tmp:
        project = Path(tmp) / "game"
        shutil.copytree(ROOT/"combat-designer", project, ignore=shutil.ignore_patterns(".godot"))
        addon = project/"addons/animation_acceptance"
        addon.mkdir()
        shutil.copyfile(Path(__file__).with_name("animation_editor_driver.gd"), addon/"driver.gd")
        (addon/"plugin.cfg").write_text('[plugin]\nname="Animation checks"\nauthor="CombatDesigner"\nversion="1"\ndescription=""\nscript="driver.gd"\n')
        cfg = project/"project.godot"
        cfg.write_text(cfg.read_text(encoding="utf8").replace('editor/plugin.cfg"', 'editor/plugin.cfg", "res://addons/animation_acceptance/plugin.cfg"'), encoding="utf8")
        for name in ("import", "edit", "cold"):
            flags = ["--headless", "--import"] if name == "import" else ["--editor", "--single-window", "--resolution", "1400x850"]
            env = dict(os.environ, APPDATA=tmp, LOCALAPPDATA=tmp)
            if name != "import":
                env.update(CD_ANIMATION_EVIDENCE=output.as_posix(), CD_ANIMATION_COLD=str(int(name == "cold")))
            log = output/f"{name}.log"
            with log.open("wb") as stream:
                subprocess.run([str(engine), "--path", str(project), *flags], stdout=stream, stderr=subprocess.STDOUT,
                               env=env, timeout=80, check=True)
            if "SCRIPT ERROR:" in log.read_text(encoding="utf8", errors="replace"):
                raise RuntimeError(log)
            if name != "import" and not json.loads((output/f"{name}.json").read_text(encoding="utf8"))["passed"]:
                raise ValueError(name)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--engine", type=Path, default=ENGINE)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    main(args.output.resolve(), args.engine.resolve())
