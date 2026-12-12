"""Check variable rules in host, plugin-only project and optionally an untouched Windows pack."""
from argparse import ArgumentParser
from hashlib import sha256
import json
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile


HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
HOST = ROOT / "combat-designer"
PLUGIN = Path("addons/combat_designer")
ENGINE = Path("D:/GitRepo/ProjectSNG/GD-SNG/bin/godot.windows.editor.x86_64.console.exe")
RULES = HERE / "rules.gd"


def digest(path):
    return sha256(path.read_bytes()).hexdigest().upper()


def read(path):
    return json.loads(path.read_bytes())


def write_project(project):
    shutil.copytree(HOST / PLUGIN, project / PLUGIN)
    shutil.copyfile(HERE / "reuse_consumer.gd", project / "visitor.gd")
    (project / "project.godot").write_text(
        'config_version=5\n[application]\nconfig/name="Variable workshop"\n'
        'run/main_scene="res://visitor.tscn"\n'
        '[editor_plugins]\nenabled=PackedStringArray("res://addons/combat_designer/editor/plugin.cfg")\n'
        '[combat_designer]\nauthoring/graph="res://practice.tres"\nauthoring/character="res://visitor.tres"\n',
        encoding="utf-8",
    )
    (project / "visitor.tscn").write_text(
        '[gd_scene format=3]\n[ext_resource type="Script" path="res://visitor.gd" id="app"]\n'
        '[node name="VariableWorkshop" type="Node"]\nscript = ExtResource("app")\n',
        encoding="utf-8",
    )


def check(engine, output, archive=None):
    output.mkdir(exist_ok=True, parents=True)
    verification = output / "verification.json"
    verification.unlink(missing_ok=True)
    result = {"engine_sha256": digest(engine), "rules_sha256": digest(RULES), "projects": {}}
    with TemporaryDirectory(prefix="phase6-rules-") as tmp:
        base = Path(tmp)
        author, clean = base / "blank", base / "extracted"

        def run(label, *args):
            log = output / (label + ".log")
            environment = dict(os.environ, APPDATA=str(base / "profile"))
            cmd = [engine, "--headless", *args]
            process = subprocess.run(cmd, cwd=base, timeout=120, env=environment,
                                     stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
            log.write_bytes(process.stdout)
            if process.returncode or b"ERROR:" in process.stdout:
                raise RuntimeError(f"{label} failed: {log}\n{process.stdout.decode('utf-8','replace')[-1400:]}")

        write_project(author)
        run("author-import", "--path", author, "--import")
        for name in ("created", "reopened"):
            path = output / (name + ".json")
            path.unlink(missing_ok=True)
            if name == "created":
                run("create", "--path", author, "--quit-after", "20", "--", "--create-fixture", "--report=" + path.as_posix())
                workshop = output / "CombatDesigner-variable-workshop.zip"
                with ZipFile(workshop, "w", compression=ZIP_DEFLATED) as z:
                    for item in sorted(author.rglob("*")):
                        relative = item.relative_to(author)
                        if item.is_file() and relative.parts[0] != ".godot":
                            z.write(item, relative.as_posix())
                with ZipFile(workshop) as z:
                    if any(n.startswith((".godot/", "samples/", "tests/")) for n in z.namelist()):
                        raise RuntimeError("Archive contains cached or host project content")
                    z.extractall(clean)
                result["workshop"] = workshop.name
                result["workshop_sha256"] = digest(workshop)
                result["plugin_files"] = {p.relative_to(HOST).as_posix():digest(p)
                                          for p in sorted((HOST / PLUGIN).rglob("*")) if p.is_file()}
                for local, expected in result["plugin_files"].items():
                    if digest(clean / local) != expected:
                        raise RuntimeError(f"Plugin file changed during verification: {local}")
            else:
                run("cold-import", "--path", clean, "--import")
                run("reopen", "--path", clean, "--quit-after", "20", "--", "--report=" + path.as_posix())
            if not read(path)["passed"]:
                raise RuntimeError(f"Independent project failed: {name}")
        if read(output / "created.json") != read(output / "reopened.json"):
            raise RuntimeError("Graph revision, trace or combat sequence changed after cold import")
        result["independent"] = read(output / "reopened.json")
        targets = [("host", "--path", HOST), ("workshop", "--path", clean)]
        if archive is not None:
            with ZipFile(archive) as z:
                pck = base / "CombatDesigner.pck"
                pck.write_bytes(z.read(pck.name))
            result.update(archive_sha256=digest(archive), pck_sha256=digest(pck))
            targets.append(("pack", "--main-pack", pck))
        for name, flag, project in targets:
            output_path = output / name
            report, trace = output_path / "results.json", output_path / "trace.json"
            for path in (report, trace):
                path.unlink(missing_ok=True)
            run(name, flag, project, "--fixed-fps", "60", "--quit-after", "20",
                "--script", RULES, "--", "--out=" + output_path.as_posix())
            data = read(report)
            if not data["passed"] or data["failures"] or not data["checks"] or not all(c["passed"] for c in data["checks"]):
                raise RuntimeError(f"Failed rules in {name}")
            summary = {"suites":data["suites"], "checks":len(data["checks"]),
                       "results_sha256":digest(report), "trace_sha256":digest(trace)}
            result["projects"][name] = summary
            if summary != result["projects"]["host"]:
                raise RuntimeError(f"Host difference: {name}")
            print(f"{name}: {summary['suites']} suites, {summary['checks']} checks passed")
    result["passed"] = True
    verification.write_text(json.dumps(result, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--engine", type=Path, default=ENGINE)
    parser.add_argument("--output", type=Path, default=ROOT / "build/phase6/rules")
    parser.add_argument("--archive", type=Path)
    args = parser.parse_args()
    check(args.engine.resolve(), args.output.resolve(), args.archive.resolve() if args.archive else None)
