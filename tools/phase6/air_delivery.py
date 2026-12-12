"""Replay phase-six air controls from source and the original Windows PCK."""

import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile
from zipfile import ZipFile


ROOT = Path(__file__).resolve().parents[2]
JUMP = ROOT / "tools/phase5/verify_double_jump.gd"
AIR = Path(__file__).with_name("air_variables.gd").resolve()


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest().upper()


def read(path):
    return json.loads(path.read_bytes())


def run(engine, folder, game, work, source):
    folder.mkdir(parents=True, exist_ok=True)
    for driver, limit, result in ((JUMP, 5400, "double-jump.json"), (AIR, 3900, "air-variables.json")):
        cmd = [str(engine), "--headless", "--fixed-fps", "60", *game, "--script", str(driver),
               "--quit-after", str(limit), "--", "--out=" + folder.as_posix()]
        if source and driver == JUMP:
            cmd.append("--review-graph=res://samples/phase4/playable_graph.tres")
        path = folder / result
        path.unlink(missing_ok=True)
        proc = subprocess.run(cmd, cwd=work, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=240,
                              env={**os.environ, "APPDATA": str(work / "profile")})
        if (proc.returncode or b"ERROR:" in proc.stdout or not path.exists() or not read(path)["passed"]):
            (folder / "failure.log").write_bytes(proc.stdout)
            raise RuntimeError(f"Check {folder} / {driver.name}")
        print(folder.name, result, "passed", flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--engine", type=Path,
                        default=Path("D:/GitRepo/ProjectSNG/GD-SNG/bin/godot.windows.editor.x86_64.console.exe"))
    parser.add_argument("--archive", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    out = args.output.resolve()
    src, pack = out / "source", out / "pack"
    archive = digest(args.archive)
    drivers = {f.name: digest(f) for f in (JUMP, AIR)}
    (out / "comparison.json").unlink(missing_ok=True)
    with tempfile.TemporaryDirectory(prefix="cd-air-variables-") as tmp:
        work = Path(tmp)
        with ZipFile(args.archive) as z:
            pck = Path(z.extract("CombatDesigner.pck", tmp))
        run(args.engine, src, ["--path", str(ROOT / "combat-designer")], work, True)
        run(args.engine, pack, ["--main-pack", str(pck)], work, False)
        resource_signature = digest(pck)

    editor_jumps = read(src / "double-jump.json")["checks"]
    win_jumps = read(pack / "double-jump.json")["checks"]
    direct = read(src / "air-variables.json")
    published = read(pack / "air-variables.json")
    report = {
        "archive_sha256": archive, "pck_sha256": resource_signature,
        "engine_sha256": digest(args.engine), "drivers": drivers,
        "air_cases": len(direct["cases"]), "air_checks": direct["checks"],
        "source_jump_checks": len(editor_jumps), "pack_jump_checks": len(win_jumps),
        "air_identical": direct == published,
        "jump_differences": [k for k, v in win_jumps.items() if editor_jumps.get(k) != v],
        "source_only": sorted(editor_jumps.keys() - win_jumps.keys()),
    }
    report["passed"] = (
        archive == digest(args.archive) and drivers == {f.name: digest(f) for f in (JUMP, AIR)}
        and report["air_identical"] and report["air_cases"] == 13 and report["air_checks"] >= 68
        and len(win_jumps) == 36 and not report["jump_differences"] and report["source_only"] == ["record_and_replay"]
    )
    (out / "comparison.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf8")
    print(report)
    if not report["passed"]:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
