"""Re-run the F, C and I suites from an exported Windows release archive (Python 3.11+)."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shutil
import struct
import subprocess
import sys
import tempfile
from zipfile import ZipFile


SUITES = {
    "F": ("fight", "--evidence-dir=", "fight", "fight.json"),
    "C": ("collision", "--evidence-dir=", "collision", "collision.json"),
    "I": ("devices", "--device-test-out=", "devices/equivalence", "results.json"),
    "controls": ("controls", "--evidence-dir=", "gameplay", "controls.json"),
    "pointer": ("pointer", "--evidence-dir=", "pointer", "pointer.json"),
    "input-motion": ("input-motion", "--evidence-dir=", "spatial", "directional-motion.json"),
    "ground-chain": ("ground-chain", "--evidence-dir=", "ground", "ground-chain.json"),
    "air-rhythm": ("air-rhythm", "--evidence-dir=", "air", "air-rhythm.json"),
}
GODOT_ERROR = re.compile(r"(?im)^\s*(?:SCRIPT ERROR|ERROR|FATAL ERROR|FATAL|CrashHandlerException):.*$")


def digest(path):
    with path.open("rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest()


def write_json(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix(".tmp")
    temporary.write_text(json.dumps(data, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    temporary.replace(path)


def pe_machine(path):
    with path.open("rb") as file:
        if file.read(2) != b"MZ":
            raise ValueError(f"Missing Windows executable header: {path.name}")
        file.seek(0x3C)
        offset = struct.unpack("<I", file.read(4))[0]
        file.seek(offset)
        if file.read(4) != b"PE\0\0":
            raise ValueError(f"Missing PE header: {path.name}")
        return struct.unpack("<H", file.read(2))[0]


def extract_release(archive, destination):
    destination = destination.resolve()
    with ZipFile(archive) as bundle:
        names = set()
        for member in bundle.infolist():
            path = (destination / member.filename).resolve()
            if not path.is_relative_to(destination) or path == destination:
                raise ValueError(f"Unexpected archive path: {member.filename}")
            name = path.relative_to(destination).as_posix().casefold()
            if name in names:
                raise ValueError(f"Duplicate archive name: {member.filename}")
            names.add(name)
        bundle.extractall(destination)
    files = sorted(path for path in destination.rglob("*") if path.is_file())
    executables = [path for path in files if path.suffix.casefold() == ".exe"
                   and path.with_suffix(".pck").is_file()]
    if len(executables) != 1 or not any(path.name.casefold() == "d3d12core.dll" for path in files):
        raise ValueError("Expected one game executable with its matching PCK and D3D12Core.dll")
    executable = executables[0]
    if pe_machine(executable) != 0x8664:
        raise ValueError("Windows release executable is not AMD64")
    manifest = [{"path":path.relative_to(destination).as_posix(), "bytes":path.stat().st_size,
                 "sha256":digest(path)} for path in files]
    return executable, manifest


def validate(key, data, output, executable):
    if key in ("controls", "pointer", "input-motion", "ground-chain", "air-rhythm"):
        checks = data["checks"]
        if key == "pointer":
            passed = list(checks.values())
        else:
            passed = [item["passed"] for item in checks]
            if Path(data["executable"]).resolve() != executable:
                return False, {"error":"Unexpected game executable"}
        required = {"controls":18, "pointer":14, "input-motion":10, "ground-chain":11, "air-rhythm":8}[key]
        valid = (data["editor_build"] is False and data["passed"] is True and len(passed) >= required
                 and all(item is True for item in passed))
        return valid, {"checks":len(passed), "passed":sum(value is True for value in passed)}
    if key == "F":
        groups = data["cases"]
        scenarios = data["scenarios"]
        expected = {f"F{n}" for n in range(1, 7)}
        valid = (data["passed"] is True and data["editor_build"] is False
                 and Path(data["executable"]).resolve() == executable and set(groups) == expected
                 and {s["category"] for s in scenarios} == expected
                 and all(g["passed"] is True and not g["failures"] for g in groups.values())
                 and all(s["steps"] and s["checks"] and all(c["passed"] is True for c in s["checks"])
                         for s in scenarios))
        return valid, {"groups":groups, "scenarios":len(scenarios),
                       "world_steps":sum(len(s["steps"]) for s in scenarios)}
    if key == "C":
        checks = data["checks"]
        groups = sorted({check["case"] for check in checks})
        valid = (data["failed"] == 0 and data["configuration"]["editor_build"] is False
                 and {f"C{n}" for n in range(1, 6)} <= set(groups)
                 and all(c["passed"] is True for c in checks))
        return valid, {"groups":groups, "checks":len(checks), "failures":data["failed"]}
    checks = data["checks"]
    pairs = data["pairs_compared"]
    with (output / "intent-pairs.jsonl").open(encoding="utf-8") as stream:
        trace = [json.loads(line) for line in stream if line.strip()]
    valid = (data["pass"] is True and not data["errors"] and checks and all(v is True for v in checks.values())
             and Path(data["executable"]).resolve() == executable
             and pairs == sum(data["cases"].values()) == len(trace) and pairs > 0
             and all(row["equal"] is True for row in trace))
    return bool(valid), {"checks":len(checks), "equal_step_pairs":pairs, "cases":data["cases"],
                         "type":"Device adapter equivalence using constructed events"}


def run_suite(key, executable, scratch, evidence, timeout):
    scene, argument, relative, filename = SUITES[key]
    output = scratch / key
    output.mkdir()
    engine_log = output / "runtime.log"
    args = [str(executable), "--headless", "--fixed-fps", "60",
            "--log-file", str(engine_log), "--", "--phase2-check=" + scene,
            argument + output.as_posix()]
    profile = scratch / ("profile-" + key)
    profile.mkdir()
    environment = os.environ | {"APPDATA":str(profile), "LOCALAPPDATA":str(profile)}
    record = {"passed":False, "arguments":args, "working_directory":str(executable.parent),
              "report":str(Path(relative, filename).as_posix()), "errors":[]}
    console = b""
    try:
        completed = subprocess.run(args, cwd=executable.parent, env=environment, stdout=subprocess.PIPE,
                                   stderr=subprocess.STDOUT, timeout=timeout, check=False)
        record["exit_code"] = completed.returncode
        console = completed.stdout
    except subprocess.TimeoutExpired as error:
        record["errors"].append(f"Runtime timed out after {timeout} seconds")
        console = error.stdout or b""
    (output / "process.log").write_bytes(console)
    log_text = console.decode("utf-8", errors="replace")
    if engine_log.is_file():
        log_text += "\n" + engine_log.read_text(encoding="utf-8", errors="replace")
    else:
        record["errors"].append("Missing Godot runtime log")
    record["godot_errors"] = list(dict.fromkeys(GODOT_ERROR.findall(log_text)))
    if record["godot_errors"]:
        record["errors"].append("Godot emitted errors")
    if record.get("exit_code") != 0:
        record["errors"].append("Release process did not exit normally")
    try:
        data = json.loads((output / filename).read_text(encoding="utf-8"))
        valid, record["checks"] = validate(key, data, output, executable)
        if not valid:
            record["errors"].append("Suite result or release provenance check failed")
    except (OSError, KeyError, ValueError, TypeError) as error:
        record["errors"].append(str(error))
    record["passed"] = not record["errors"]
    published = evidence / relative if record["passed"] else evidence / "integration" / ("failed-" + key)
    published.mkdir(parents=True, exist_ok=True)
    record["output_files"] = []
    for file in sorted(output.iterdir()):
        target = published / file.name
        shutil.copy2(file, target)
        record["output_files"].append({"path":target.relative_to(evidence).as_posix(),
                                       "bytes":target.stat().st_size, "sha256":digest(target)})
    return record


def verify(archive, evidence, timeout, playtest_controls=False, combat_redesign=False):
    integration = evidence / "integration" / "package-check.json"
    result = {"passed":False, "started_at_utc":datetime.now(timezone.utc).isoformat(),
              "windows":platform.platform(), "archive":str(archive), "cases":{},
              "reproduce":["python", "tools/verify_phase2_windows.py", "--archive", str(archive),
                           "--evidence-dir", str(evidence), "--timeout", str(timeout)]}
    suites = ["F", "C", "I"]
    if playtest_controls or combat_redesign:
        suites.extend(("controls", "pointer", "input-motion"))
    if combat_redesign:
        suites.extend(("ground-chain", "air-rhythm"))
        result["reproduce"].append("--combat-redesign")
    elif playtest_controls:
        result["reproduce"].append("--playtest-controls")
    try:
        if os.name != "nt":
            raise ValueError("Run this Windows release directly on Windows")
        result["archive_sha256"] = digest(archive)
        result["archive_bytes"] = archive.stat().st_size
        with tempfile.TemporaryDirectory(prefix="CombatDesigner-P2-") as directory:
            scratch = Path(directory).resolve()
            source = (Path(__file__).resolve().parents[1] / "combat-designer").resolve()
            if scratch.is_relative_to(source):
                raise ValueError("Set TEMP outside the Godot source project")
            release = scratch / "release"
            release.mkdir()
            executable, result["files"] = extract_release(archive, release)
            result["architecture"] = "PE AMD64"
            result["extracted_to"] = str(release)
            result["game_executable"] = str(executable)
            result["main_pack"] = str(executable.with_suffix(".pck"))
            for key in suites:
                record = run_suite(key, executable, scratch, evidence, timeout)
                result["cases"][key] = record
                write_json(integration, result)
                print(f"{key}: {'PASS' if record['passed'] else 'FAIL'} {record['errors']}", flush=True)
        result["passed"] = all(done["passed"] for done in result["cases"].values())
    except (OSError, ValueError, struct.error) as error:
        result["error"] = str(error)
    finally:
        result["finished_at_utc"] = datetime.now(timezone.utc).isoformat()
        write_json(integration, result)
    print(f"Release verification {'PASS' if result['passed'] else 'FAIL'}: {integration}")
    return 0 if result["passed"] else 1


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=Path, required=True)
    parser.add_argument("--evidence-dir", type=Path, required=True)
    parser.add_argument("--timeout", type=int, default=60, help="Timeout in seconds for each release process")
    parser.add_argument("--playtest-controls", action="store_true", help="Also verify directional dodge and pointer picking")
    parser.add_argument("--combat-redesign", action="store_true", help="Include playable controls, three-cut chain, and aerial recovery")
    options = parser.parse_args()
    sys.exit(verify(options.archive.resolve(), options.evidence_dir.resolve(), options.timeout,
                    options.playtest_controls, options.combat_redesign))
