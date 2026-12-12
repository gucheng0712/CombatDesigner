"""Drive the released free-air chain with foreground Windows keyboard and mouse events."""
import argparse
import ctypes
import json
import os
from pathlib import Path
import tempfile
import time
import zipfile

from PIL import ImageGrab
from verify_playable_window import Playable, SCAN, TOOLS, actor, capture, digest, extract_release, user, wt, write_json


class FreeAir(Playable):
    def action_shot(self, path):
        # The normal launch screenshot waits 150 ms for the window to settle.
        # In a short cancel window, capture the already active client immediately.
        self._focus()
        rect, origin = wt.RECT(), wt.POINT()
        user.GetClientRect(self.hw, ctypes.byref(rect))
        user.ClientToScreen(self.hw, ctypes.byref(origin))
        center = wt.POINT(origin.x + rect.right // 2, origin.y + rect.bottom // 2)
        if user.WindowFromPoint(center) != self.hw:
            raise RuntimeError("The game is obscured")
        first = self.now()
        image = ImageGrab.grab(bbox=(origin.x, origin.y, origin.x + rect.right, origin.y + rect.bottom),
                               all_screens=True)
        self._focus()
        if user.WindowFromPoint(center) != self.hw:
            raise RuntimeError("The game was obscured during capture")
        return image, {"method":"Foreground client capture during play", "foreground_at_capture":True,
                       "file":path.name, "sample_interval":[first, self.now()]}

    def chain(self, output, screens):
        self._focus()
        user.SetWindowPos(self.hw, -1, 0, 0, 0, 0, 0x0001 | 0x0002)
        self.pointer(.5, .55)
        before = self.reset()
        self.tap("q")
        self.wait(lambda r: r["packet"]["locked"], before)

        def frame(name, minimum, after):
            return self.wait(lambda r: actor(r)["behavior"] == name and actor(r)["frame"] >= minimum,
                             after)["sample"]

        self.tap("left")
        lift = self.event("hit", before, "rival", "lift")
        frame("launcher", 19, lift["sample"])
        self.tap("e")
        frame("pursuit", 11, before)
        self.tap("left")
        frame("air_first", 16, before)
        self.tap("left")
        second = self.event("hit", before, "rival", "second_cut")
        frame("air_second", 11, second["sample"])
        self.tap("space")
        step = frame("enemy_step", 2, second["sample"])
        jump_shot = self.action_shot(output/"03-step.png")
        frame("enemy_step", 6, step)
        self.tap("left")
        frame("air_first", 12, step)
        self.tap("e")
        slam = self.event("hit", step, "rival", "slam_cut")
        self.steps(2)
        slam_shot = self.action_shot(output/"04-slam.png")
        landed = self.state("air_land", slam["sample"])
        recovered = self.state("idle", landed["sample"])
        for image, entry in (jump_shot, slam_shot):
            path = output/entry["file"]
            image.save(path)
            entry["sha256"] = digest(path).upper()
            screens[path.stem] = entry

        rows = [r for r in self.rows if before < r["sample"] <= recovered["sample"]]
        events = [(r["report"]["step"], e) for r in rows for e in r["report"]["events"]]
        hits = [[n, e["id"]] for n, e in events if e["kind"] == "hit" and e["actor"] == "rival"]
        route = [[n, e["target"]] for n, e in events if e["kind"] == "transition" and e["actor"] == "player"]
        inputs = [[n, e["rule"]] for n, e in events if e["kind"] == "input_consume" and e["actor"] == "player"]
        checks = {
            "sequence": [x for _, x in route] == ["launcher", "pursuit", "air_first", "air_second",
                                                    "enemy_step", "air_first", "dive_start", "air_slam",
                                                    "air_land", "idle"],
            "five_hits": [x for _, x in hits] == ["lift", "first_cut", "second_cut", "first_cut", "slam_cut"],
            "intent_commits": [x for _, x in inputs] == ["launch", "chase", "first", "second", "step", "reprise", "plunge"],
            "stamina": actor(recovered)["stamina"] == 80,
            "landed": abs(actor(landed)["position"][1]) < .03 and abs(actor(recovered)["position"][1]) < .03,
            "no_spatial_faults": all(not r["report"]["diagnostics"]["faults"] for r in rows),
        }
        return {"passed":all(checks.values()), "checks":checks, "hits":hits, "player_transitions":route,
                "consumed_inputs":inputs, "end_stamina":actor(recovered)["stamina"],
                "end_rival_health":actor(recovered,"rival")["health"], "landing_step":landed["report"]["step"],
                "idle_step":recovered["report"]["step"], "samples":[before+1, recovered["sample"]]}


def verify(archive, output):
    output.mkdir(parents=True, exist_ok=True)
    SCAN.update(f10=0x44, f8=0x42)
    report = {"source":"Windows SendInput to the foreground x64 release, software-generated keyboard and mouse",
              "archive":archive.name, "archive_sha256":digest(archive).upper(), "passed":False, "screens":{},
              "input":["F10", "R", "Q", "LMB", "E", "LMB", "LMB", "Space", "LMB", "E", "F8"]}
    with tempfile.TemporaryDirectory(prefix="cd-free-air-") as tmp:
        root = Path(tmp)
        data, release = root/"recording", root/"release"
        data.mkdir()
        release.mkdir()
        os.environ["APPDATA"] = str(root/"profile")
        exe, _ = extract_release(archive, release)
        lab = FreeAir(exe, data, None)

        def shot(name):
            entry = capture(lab.hw, output/(name+".png"))
            if not entry or not entry["foreground_at_capture"]:
                raise RuntimeError(f"Invalid foreground capture: {name}")
            report["screens"][name] = entry

        try:
            lab.start()
            report["pid"] = lab.process.pid
            shot("01-courtyard")
            session = lab.enter("f10")
            report["session"] = session.relative_to(data).as_posix()
            lab.steps(5)
            shot("02-free-air")
            report["chain"] = lab.chain(output, report["screens"])
            shot("05-recovered")
            lab.tap("f8")
            trace = session/"graph-trace.json"
            deadline = time.monotonic() + 5
            while time.monotonic() < deadline:
                try:
                    report["graph_path"] = json.loads(trace.read_text(encoding="utf8"))["graph_path"]
                    break
                except (OSError, json.JSONDecodeError):
                    time.sleep(.025)
            else:
                raise TimeoutError("F8 did not produce a complete graph trace")
            report["graph_sha256"] = digest(trace).upper()
        finally:
            lab.close()
            with zipfile.ZipFile(output/"window-recordings.zip", "w", zipfile.ZIP_DEFLATED) as z:
                for file in sorted(data.rglob("*")):
                    if file.is_file():
                        z.write(file, file.relative_to(data))
            report["exit_code"] = lab.process.returncode
            report["passed"] = (report["exit_code"] == 0 and report.get("chain",{}).get("passed",False)
                                and len(report["screens"]) == 5
                                and report.get("graph_path") == "res://samples/phase5/free_air/free_graph.tres")
            write_json(output/"verification.json", report)
    print(json.dumps(report["chain"]))
    return report["passed"]


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=Path, required=True)
    parser.add_argument("--output", type=Path, default=TOOLS.parent/"docs/godot/evidence/phase5/free-air/playable")
    args = parser.parse_args()
    raise SystemExit(0 if verify(args.archive.resolve(), args.output.resolve()) else 1)
