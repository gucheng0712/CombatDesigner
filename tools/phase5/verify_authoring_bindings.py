"""Exercise graph, timeline, and trial-host binding in an isolated editor project."""
import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
ENGINE = Path("D:/GitRepo/ProjectSNG/GD-SNG/bin/godot.windows.editor.x86_64.console.exe")


def verify(engine: Path, output: Path) -> None:
    output.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="cd-authoring-") as tmp:
        project = Path(tmp) / "game"
        shutil.copytree(ROOT / "combat-designer", project, ignore=shutil.ignore_patterns(".godot"))
        shutil.copyfile(project / "samples/phase2/actions/rival_torso.tres", project / "test_hurt.tres")
        addon = project / "addons/authoring_checks"
        addon.mkdir()
        driver = Path(__file__).with_name("authoring_bindings_driver.gd")
        shutil.copyfile(driver, addon / "driver.gd")
        (addon / "plugin.cfg").write_text(
            '[plugin]\nname="Authoring checks"\nauthor="CombatDesigner"\nversion="1"\ndescription=""\nscript="driver.gd"\n',
            encoding="utf8")
        cfg = project / "project.godot"
        cfg.write_text(cfg.read_text(encoding="utf8").replace(
            'editor/plugin.cfg"', 'editor/plugin.cfg", "res://addons/authoring_checks/plugin.cfg"'), encoding="utf8")
        shutil.copyfile(driver.with_name("verify_authoring_host.gd"), project / "verify_authoring_host.gd")
        results = {}
        impact_report = output / "impact-menu.json"
        impact_report.unlink(missing_ok=True)
        for mode, flags in (("import", ["--import"]), ("edit", ["--editor"]), ("cold", ["--editor"]),
                            ("trial", ["--script", "res://verify_authoring_host.gd"])):
            env = dict(os.environ, APPDATA=tmp, LOCALAPPDATA=tmp, CD_BINDING_DIR=output.as_posix(),
                       CD_BINDING_MODE=mode)
            report = output / (mode + ".json")
            report.unlink(missing_ok=True)
            log = output / (mode + ".log")
            with log.open("wb") as stream:
                subprocess.run([str(engine), "--path", str(project), "--headless", *flags, "--quit-after", "2400"],
                               stdout=stream, stderr=subprocess.STDOUT, env=env, timeout=90, check=True)
            if "ERROR:" in log.read_text(encoding="utf8", errors="replace"):
                raise RuntimeError(log)
            if mode != "import":
                data = json.loads(report.read_text(encoding="utf8"))
                results[mode] = data["passed"]
        impact = json.loads(impact_report.read_text(encoding="utf8"))
        passed = all(results.values()) and impact["passed"]
        (output / "verification.json").write_text(json.dumps(
            {"passed": passed, "checks": results}, indent=2) + "\n", encoding="utf8")
        if not passed:
            raise RuntimeError({"bindings": results, "impact": impact["checks"]})


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--engine", type=Path, default=ENGINE)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    verify(args.engine.resolve(), args.output.resolve())
