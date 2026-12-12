"""Load the original phase-five sample resources with the current, isolated host."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[2]
ARCHIVE = ROOT / "docs/godot/evidence/phase5/air-assist"
TOOLS = ROOT / "tools/phase5"


def read(path):
    return json.loads(path.read_bytes())


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest().upper()


def unrelated_variable(path):
    """Change just one graph in the temporary project. Retain its old effects."""
    script = '[ext_resource type="Script" path="res://addons/combat_designer/variable_definition.gd" id="note"]\n'
    label = '''[sub_resource type="Resource" id="practice"]
script = ExtResource("note")
variable_id = &"practice"
kind = &"bool"
default_value = false

[resource]
'''
    data = path.read_text(encoding="utf8")
    data = data.replace("[ext_resource", script + "[ext_resource", 1)
    data = data.replace("[resource]\n", label, 1)
    data = data.replace("\nnodes = ", '\nvariables = Array[Resource]([SubResource("practice")])\nnodes = ', 1)
    if "variables = Array" not in data:
        raise RuntimeError("Failed to add the incremental migration fixture")
    path.write_text(data, encoding="utf8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--engine", type=Path,
                        default=Path("D:/GitRepo/ProjectSNG/GD-SNG/bin/godot.windows.editor.x86_64.console.exe"))
    parser.add_argument("--saved-project", type=Path, default=ROOT / "build/phase5/assist/combat-designer")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    out = args.output.resolve()
    out.mkdir(parents=True, exist_ok=True)
    manifest = ARCHIVE / "candidate/windows/project-files.json"
    build = read(manifest.with_name("export-result.json"))
    if digest(manifest) != build["project_files_sha256"]:
        raise ValueError("The archived source manifest has changed")
    resources = [item for item in read(manifest) if item["path"].endswith(".tres")]
    with tempfile.TemporaryDirectory(prefix="cd-old-air-") as tmp:
        project = Path(tmp) / "combat-designer"
        shutil.copytree(ROOT / "combat-designer", project, ignore=shutil.ignore_patterns(".godot"))
        for item in resources:
            old = args.saved_project / item["path"]
            if digest(old) != item["sha256"]:
                raise ValueError(f"Previous resource does not match its export manifest: {old}")
            shutil.copyfile(old, project / item["path"])

        def run(name, *options):
            cmd = [str(args.engine), "--headless", "--path", str(project), *options]
            proc = subprocess.run(cmd, cwd=project, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=240,
                                  env={**os.environ, "APPDATA": str(Path(tmp) / "profile")})
            if proc.returncode or b"ERROR:" in proc.stdout:
                (out / f"{name}.log").write_bytes(proc.stdout)
                raise RuntimeError(f"See {out / (name + '.log')}")

        run("import", "--import")
        base = ["--fixed-fps", "60", "--quit-after", "5400", "--script"]
        run("jump", *base, str(TOOLS / "verify_double_jump.gd"), "--", "--out=" + Path(tmp).as_posix())
        run("free", *base, str(TOOLS / "free_air_trial.gd"), "--", "--out=" + Path(tmp).as_posix())
        for name in ["verification.json", "double-jump.json"]:
            shutil.copyfile(Path(tmp) / name, out / name)
        unrelated_variable(project / "samples/phase5/free_air/free_graph.tres")
        trial = Path(tmp) / "incremental"
        run("incremental-skip", *base, str(TOOLS / "verify_double_jump.gd"), "--", "--out=" + trial.as_posix())
        run("incremental-step", *base, str(TOOLS / "free_air_trial.gd"),
            "--", "--out=" + trial.as_posix(), "--case=limit")
        for name in ["verification.json", "double-jump.json"]:
            shutil.copyfile(trial / name, out / ("incremental-" + name))

    jumps = read(out / "double-jump.json")
    chains = read(out / "verification.json")
    archive_jumps = read(ARCHIVE / "jump/pck/double-jump.json")
    archive_chains = read(ARCHIVE / "free-air/pack/verification.json")
    single = read(out / "incremental-verification.json")
    jumps_added = read(out / "incremental-double-jump.json")
    report = {
        "sample_zip_sha256": build["archive_sha256"],
        "old_resource_count": len(resources),
        "manifest_sha256": digest(manifest),
        "engine_sha256": digest(args.engine),
        "jump_checks": len(jumps["checks"]),
        "jump_identical": jumps["checks"] == archive_jumps["checks"],
        "free_cases": len(chains["cases"]),
        "free_differences": [key for key, case in archive_chains["cases"].items()
                             if chains["cases"].get(key) != case],
        "incremental_jump_identical": jumps_added["passed"] and jumps_added["checks"] == archive_jumps["checks"],
        "incremental_step_identical": single["passed"] and single["cases"]["limit"] == archive_chains["cases"]["limit"],
    }
    report["passed"] = (jumps["passed"] and chains["passed"] and report["jump_identical"]
                        and report["free_cases"] == 20 and not report["free_differences"]
                        and report["incremental_jump_identical"] and report["incremental_step_identical"])
    (out / "comparison.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf8")
    print(report)
    if not report["passed"]:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
