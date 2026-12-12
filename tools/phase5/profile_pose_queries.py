"""Profile the unmodified candidate PCK with its matching GD-SNG external-script host."""
import argparse
import gzip
import hashlib
import json
import math
from pathlib import Path
import statistics
import subprocess
import sys
import tempfile

TOOLS = Path(__file__).resolve().parents[1]
sys.path.insert(0,str(TOOLS))
from verify_phase2_windows import extract_release


def distribution(values):
    ordered = sorted(values)
    return {"min":ordered[0],"mean":round(statistics.mean(values),2),"median":statistics.median(values),
            "p95":ordered[math.ceil(len(ordered)*0.95)-1],"max":ordered[-1]}


def profile(archive, output, engine):
    output.mkdir(parents=True,exist_ok=True)
    driver = Path(__file__).with_suffix(".gd")
    with tempfile.TemporaryDirectory(prefix="phase5-pose-cost-") as staging:
        exe,_ = extract_release(archive,Path(staging)/"release")
        pck = exe.with_suffix(".pck")
        pck_sha = hashlib.sha256(pck.read_bytes()).hexdigest()
        raw_dir = Path(staging)/"measurements"
        raw_dir.mkdir()
        cmd = [str(engine),"--headless","--main-pack",str(pck),"--script",str(driver),"--quit-after","180",
               "--log-file",str(output/"pose-query-run.log"),"--",raw_dir.as_posix()]
        done = subprocess.run(cmd,cwd=exe.parent,timeout=45,capture_output=True)
        log = done.stdout+done.stderr+(output/"pose-query-run.log").read_bytes()
        if done.returncode or b"ERROR:" in log:
            raise RuntimeError(log.decode("utf-8",errors="replace")[-2400:])
        raw = (raw_dir/"pose-query-steps.jsonl").read_bytes()
        host = json.loads((raw_dir/"pose-query-host.json").read_text(encoding="utf8"))
    rows = [json.loads(line) for line in raw.splitlines()]
    expected = host["measured_per_run"]*host["rounds"]
    report = {"archive_sha256":hashlib.sha256(archive.read_bytes()).hexdigest(),"environment":host,
              "pck_sha256":pck_sha,"host_executable":str(engine),"host_sha256":hashlib.sha256(engine.read_bytes()).hexdigest(),
              "driver_sha256":hashlib.sha256(driver.read_bytes()).hexdigest(),"host_mode":"editor binary in runtime mode, headless, external script plus unmodified --main-pack; Windows release binary disables external scene overrides",
              "geometry":"2 actors, 1 mounted attack sphere and 2 hurt spheres, 0.08 m probe radii; weapon rotates from -70 to +70 degrees",
              "units":"microseconds; p95 nearest rank; includes engine work only, excludes harness serialization",
              "quantities":"queries counts endpoint and subdivided relative-motion tests; candidates counts broad-phase survivors",
              "groups":{}}
    for name,sweep,trace in (("endpoint",False,False),("sweep",True,False),("endpoint_trace",False,True),("sweep_trace",True,True)):
        selected = [r for r in rows if (r["sweep"],r["trace"]) == (sweep,trace)]
        assert len(selected) == expected and all(r["shapes"] == 3 and not r["faults"] for r in selected)
        assert sum(r["contacts"] for r in selected) == (expected//2 if sweep else 0)
        report["groups"][name] = {"samples":len(selected),"faults":0,"contacts":sum(r["contacts"] for r in selected),
                                   **{key:distribution([row[key] for row in selected])
                                      for key in ("shapes","queries","candidates","query_us","advance_us")}}
    report["passed"] = True
    (output/"pose-query-profile.json").write_text(json.dumps(report,indent=2,ensure_ascii=False),encoding="utf-8")
    (output/"pose-query-steps.jsonl.gz").write_bytes(gzip.compress(raw,mtime=0))
    for key,group in report["groups"].items():
        print(key,group["queries"]["mean"], group["query_us"]["median"],group["query_us"]["p95"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive",type=Path,required=True)
    parser.add_argument("--output",type=Path,required=True)
    parser.add_argument("--engine",type=Path,default=Path("D:/GitRepo/ProjectSNG/GD-SNG/bin/godot.windows.editor.x86_64.console.exe"))
    args = parser.parse_args()
    profile(args.archive.resolve(),args.output.resolve(),args.engine.resolve())
