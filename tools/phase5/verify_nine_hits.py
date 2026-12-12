"""Windows release input replay. Invoke via verify_isolated_window.py --chains."""

import json
import os
import subprocess
import tempfile
import time
import zipfile
from pathlib import Path

from verify_playable_window import SCAN, digest, extract_release, write_json


def replay(lab, case, data, soft=False):
    folder = lab.enter("f10")
    lab.steps(5)
    if not soft:
        lab.tap("q")
        lab.wait(lambda row: row["packet"]["locked"])
    # Use rendered frames as the clock. Wait only for the very first action,
    # then send each press without steering on successful combat transitions.
    first = len(list(lab.frames.glob("*.png"))) + 4
    requested = []
    for step, button in case["buttons"][1:]:
        target = first + step - 4
        deadline = time.monotonic() + 5
        while len(list(lab.frames.glob("*.png"))) < target:
            if time.monotonic() >= deadline:
                raise TimeoutError("Release stopped rendering")
            time.sleep(0.002)
        lab.tap({"LMB": "left", "Space": "space", "E": "e"}[button])
        requested.append([target, button])
    lab.steps(72)
    return folder.relative_to(data).as_posix(), requested


def inspect(data, session, case, requested, soft=False):
    rows = list(map(json.loads, (data / session / "steps.jsonl").read_bytes().splitlines()))
    events = [(r["report"]["step"], e) for r in rows for e in r["report"]["events"]]
    hits = [[n, e["id"]] for n, e in events if e["kind"] == "hit" and e["actor"] == "rival"]
    inputs = [[n, e["rule"]] for n, e in events if e["kind"] == "input_consume" and e["actor"] == "player"]
    states = [r["report"] for r in rows]
    flying = [
        s
        for s in states
        if inputs and len(inputs) > 1 and s["step"] > inputs[1][0] and hits and s["step"] <= hits[-1][0]
    ]
    end = states[-1]["actors"]
    checks = {
        "nine_hits": len(hits) == 9 and [h[1] for h in hits] == [h[1] for h in case["hits"]],
        "manual_inputs": [x[1] for x in inputs] == [x[1] for x in case["commits"]],
        "two_steps": sum(x[1] == "step" for x in inputs) == 2,
        "airborne": bool(flying)
        and all(not s["spatial"]["movement"][a]["grounded"] for s in flying for a in ("player", "rival")),
        "health_and_stamina": end["rival"]["health"] == case["health_left"]
        and end["player"]["stamina"] == 64,
        "recovered": end["player"]["behavior"] == "idle"
        and states[-1]["spatial"]["movement"]["player"]["grounded"],
        "clean": all(not s["diagnostics"]["faults"] for s in states),
    }
    if soft:
        checks["no_manual_lock"] = all(not r["packet"]["locked"] for r in rows)
    return {
        "session": session,
        "hits": hits,
        "inputs": inputs,
        "requested_render_frames": requested,
        "checks": checks,
        "passed": all(checks.values()),
    }


def run(trial, archive, output, *, assist=False):
    SCAN["f10"] = 0x44
    movie = Path(__file__).resolve().parents[2] / "docs/godot/evidence/phase5/free-air/movie.json"
    expected = json.loads(movie.read_bytes())
    signature = digest(archive).upper()
    # Keep the previous build's input sequences, hit order and final health as
    # an independent expectation. Cross-build comparison requires --assist.
    if assist:
        assert expected["archive_sha256"] == "943011446F87677530EF5F10AC9D060AB715718A1E95CBCA4805ACAF5423EA6F"
        expected["cases"]["soft_chain"] = expected["cases"]["deep_chain"]
    else:
        assert expected["archive_sha256"] == signature
    report = {"archive_sha256": signature, "source": trial.method, "cases": {},
              "reference_archive_sha256": expected["archive_sha256"]}
    with tempfile.TemporaryDirectory(prefix="cd-nine-") as tmp:
        temp = Path(tmp)
        os.environ["APPDATA"] = str(temp / "profile")
        release, data = temp / "release", temp / "recording"
        release.mkdir()
        data.mkdir()
        exe, _ = extract_release(archive, release)
        lab = trial(exe, data, None)
        sessions = {}
        try:
            lab.start()
            for name, case in expected["cases"].items():
                sessions[name] = replay(lab, case, data, name == "soft_chain")
        finally:
            lab.close()
            with zipfile.ZipFile(output / "window-recordings.zip", "w", zipfile.ZIP_DEFLATED) as z:
                for path in data.rglob("*"):
                    if path.is_file():
                        z.write(path, path.relative_to(data))
        for name, (session, buttons) in sessions.items():
            report["cases"][name] = inspect(data, session, expected["cases"][name], buttons, name == "soft_chain")
        if assist:
            frames = sorted(lab.frames.glob("*.png"))
            first = sessions["soft_chain"][1][0][0] - 8
            clip = temp / "clip"
            clip.mkdir()
            for i, path in enumerate(frames[first:]):
                os.link(path, clip / f"{i:04}.png")
            video = output / "soft-chain.mp4"
            subprocess.run(["ffmpeg", "-v", "error", "-y", "-framerate", "60", "-i", str(clip / "%04d.png"),
                            "-an", "-c:v", "libx264", "-crf", "17", "-pix_fmt", "yuv420p", "-movflags", "+faststart",
                            str(video)], check=True)
            report["soft_chain_video"] = {"file": video.name, "fps": 60, "sha256": digest(video)}
        report["passed"] = (
            len(sessions) == (3 if assist else 2)
            and lab.process.returncode == 0
            and all(case["passed"] for case in report["cases"].values())
        )
        report["recording_sha256"] = digest(output / "window-recordings.zip").upper()
        write_json(output / "verification.json", report)
        assert report["passed"]
