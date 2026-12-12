"""Capture the actual packaged F10 monitor without foreground input."""
import argparse
import json
import os
from pathlib import Path
import shutil
import sys
import tempfile
import time
import traceback
from zipfile import ZIP_DEFLATED, ZipFile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "phase5"))
from verify_isolated_window import Isolated, SCAN, require_private_desktop, run_isolated
from verify_playable_window import digest, extract_release, write_json


def reach(lab, number):
    limit = time.monotonic() + 10
    while len(list(lab.frames.glob("*.png"))) < number:
        if time.monotonic() > limit:
            raise TimeoutError(f"Rendering stalled before {number}")
        time.sleep(.002)


def capture(archive, out):
    SCAN.update(f6=0x40, f7=0x41, f10=0x44, m=0x32, n=0x31, h=0x23)
    with tempfile.TemporaryDirectory(prefix="cd-variable-hud-") as temp:
        tmp = Path(temp)
        os.environ["APPDATA"] = str(tmp/"profile")
        release = tmp/"release"
        release.mkdir()
        data = tmp/"record"
        data.mkdir()
        exe, _ = extract_release(archive, release)
        lab = Isolated(exe, data, None)
        try:
            lab.start()
            path = lab.enter("f10")
            lab.tap("m")
            lab.rendered_frame()
            start = len(list(lab.frames.glob("*.png"))) + 5
            # Non-steering replay. Check the restriction before and after
            # using the extra jump, with attacks buffered in both states.
            for step, key in [(4,"left"),(26,"e"),(38,"left"),(58,"left"),(78,"left"),
                              (119,"left"), (127,"space"), (133,"left"), (149,"left")]:
                reach(lab, start+step-4)
                lab.tap(key)
            reach(lab, start+204)
            lab.tap("f6")
            lab.rendered_frame()
            lab.screenshot(out/"landed.png")
            for key, name in [("n","rival"),("n","player"),("h","changes"),("f7","single-step")]:
                lab.tap(key)
                lab.rendered_frame()
                lab.screenshot(out/(name+".png"))
            lab.tap("f6")
            lab.steps(30)
        finally:
            lab.close()
        frames = sorted(lab.frames.glob("*.png"))
        for i, name in [(87,"third"), (120,"locked"), (134,"jump")]:
            shutil.copyfile(frames[start+i-4], out/(name+".png"))
        with ZipFile(out/"session.zip", "w", ZIP_DEFLATED) as z:
            z.write(path/"steps.jsonl", "steps.jsonl")
        states = [json.loads(line)["report"] for line in (path/"steps.jsonl").read_bytes().splitlines()]
        players = [row["actors"]["player"] for row in states]
        closed = [i for i, actor in enumerate(players) if not actor["variables"]["can_air_attack"]]
        jumps = [i for i, actor in enumerate(players) if actor["behavior"] == "double_jump"]
        checks = {
            "process": lab.process.returncode == 0,
            "closed_on_entry": bool(closed) and players[closed[0]]["behavior"] == "air_third",
            "continuous_until_ground": bool(closed) and closed == list(range(closed[0], closed[-1]+1))
                and states[closed[-1]+1]["spatial"]["movement"]["player"]["grounded"],
            "no_more_attacks": bool(closed) and not any(a["behavior"] == "air_first" for a in players[closed[0]:]),
            "extra_jump_does_not_unlock": bool(jumps) and all(i in closed and
                players[i]["variables"]["air_jumps_left"] == 0 for i in jumps),
            "restored": players[-1]["variables"] == {"air_steps_left":2, "air_jumps_left":1, "can_air_attack":True},
            "clean": not any(row["diagnostics"]["faults"] for row in states),
        }
        write_json(out/"verification.json", {"passed":all(checks.values()),"checks":checks, "method":lab.method,
                   "archive_sha256":digest(archive), "session_sha256":digest(out/"session.zip"),
                   "locked_steps":[states[i]["step"] for i in closed], "samples":len(states)})
        if not all(checks.values()):
            raise ValueError(checks)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--worker", help=argparse.SUPPRESS)
    args = parser.parse_args()
    if not args.worker:
        raise SystemExit(run_isolated())
    require_private_desktop(args.worker)
    args.output.mkdir(parents=True, exist_ok=True)
    (args.output/'error.log').unlink(missing_ok=True)
    try:
        capture(args.archive.resolve(), args.output.resolve())
    except BaseException:
        (args.output/"error.log").write_text(traceback.format_exc(), encoding="utf8")
        raise
