"""Exercise the published arena, air labs and motion comparison via Windows SendInput."""
import argparse
import ctypes
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
import zipfile

TOOLS = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(TOOLS), str(TOOLS / "phase3")]
from phase2_device_windows import INPUT, MOUSE, PAYLOAD, SCAN, Trial, actor, digest, find_window, user, wt
from verify_phase2_windows import extract_release, write_json
from verify_plain_launch import capture


class Playable(Trial):
    method = "Windows SendInput to the foreground release HWND, software-generated keyboard and mouse events"
    single_step_input = "Windows SendInput Q and left mouse. WM_KEYDOWN/UP for F3, F6, F2 and F7 addressed to the foreground game HWND."

    def screenshot(self, dest):
        entry = capture(self.hw, dest)
        return entry if entry is not None and entry["foreground_at_capture"] else None

    def tap(self, button):
        if button != "left":
            return super().tap(button)
        self.pointer(.5,.55)
        pt = wt.POINT()
        user.GetCursorPos(ctypes.byref(pt))
        if user.WindowFromPoint(pt) != self.hw:
            raise RuntimeError("A different window covers the target click position")
        self._focus()
        pair = (INPUT * 2)(INPUT(0,PAYLOAD(mouse=MOUSE(0,0,0,2,0,0))),
                           INPUT(0,PAYLOAD(mouse=MOUSE(0,0,0,4,0,0))))
        if user.SendInput(2, pair, ctypes.sizeof(INPUT)) != 2:
            raise ctypes.WinError(ctypes.get_last_error())

    def start(self):
        deadline = time.monotonic() + 35
        while time.monotonic() < deadline:
            hwnd = find_window(self.process.pid)
            if hwnd and (self.output/"steps.jsonl").is_file():
                break
            time.sleep(.05)
        else:
            raise RuntimeError("No playable window and input capture")
        current = ctypes.windll.kernel32.GetCurrentThreadId()
        launch_thread = user.GetWindowThreadProcessId(hwnd, None)
        deadline = time.monotonic()+8
        while user.GetForegroundWindow() != hwnd and time.monotonic() < deadline:
            foreground = user.GetForegroundWindow()
            previous = user.GetWindowThreadProcessId(foreground, None)
            attached = [tid for tid in {previous, launch_thread} if tid and tid != current and user.AttachThreadInput(current, tid, True)]
            try:
                user.ShowWindow(hwnd, 5)
                user.BringWindowToTop(hwnd)
                user.SetForegroundWindow(hwnd)
                user.SetActiveWindow(hwnd)
                user.SetFocus(hwnd)
            finally:
                for tid in reversed(attached):
                    user.AttachThreadInput(current,tid,False)
            time.sleep(.05)
        super().start()

    def enter(self, key):
        known = set(self.output.rglob("steps.jsonl"))
        self.tap(key)
        deadline = time.monotonic() + 15
        while time.monotonic() < deadline:
            opened = set(self.output.rglob("steps.jsonl")) - known
            if opened:
                assert len(opened) == 1, opened
                path = opened.pop()
                self.file.close()
                self.file = path.open("rb")
                self.line_buffer = b""
                self.rows.clear()
                self.wait(lambda _: True)
                return path.parent
            time.sleep(.02)
        raise TimeoutError(f"No new capture session after {key}")

    def combat(self):
        user.SetWindowPos(self.hw, -1, 0, 0, 0, 0, 0x0001 | 0x0002)
        self.pointer(.5, .55)
        before = self.reset()
        self.tap("q")
        self.wait(lambda r: r["packet"]["locked"], before)
        self.tap("left")
        self.wait(lambda r: actor(r)["behavior"] == "launcher" and actor(r)["frame"] >= 19
                  and actor(r, "rival")["position"][1] > .1, before)
        self.tap("e")
        self.wait(lambda r: actor(r)["behavior"] == "pursuit" and actor(r)["frame"] >= 11, before)
        self.tap("left")
        self.wait(lambda r: actor(r)["behavior"] == "air_first" and actor(r)["frame"] >= 22, before)
        self.tap("left")
        landed = self.wait(lambda r: actor(r)["behavior"] == "air_land", before)
        self.wait(lambda r: actor(r)["behavior"] == "idle", landed["sample"])
        rows = [r for r in self.rows if r["sample"] > before]
        transitions = [[r["report"]["step"], e["target"]] for r in rows for e in r["report"]["events"]
                       if e["actor"] == "player" and e["kind"] == "transition"]
        hits = [[r["report"]["step"], e["id"]] for r in rows for e in r["report"]["events"] if e["actor"] == "rival" and e["kind"] == "hit"]
        assert [key for _, key in transitions] == ["launcher", "pursuit", "air_first", "air_second", "air_land", "idle"], transitions
        assert [key for _, key in hits] == ["lift", "first_cut", "second_cut"], hits
        return {"player_transitions": transitions, "hits": hits, "last_health":actor(rows[-1], "rival")["health"]}

    def blocked_chase(self, folder, output, shot):
        self.reset()
        before = self.now()
        self.tap("tab")
        ready = self.wait(lambda r: r["report"]["preset"] == "举盾" and actor(r, "rival")["behavior"] == "guard", before)
        self.tap("q")
        self.wait(lambda r: r["packet"]["locked"], ready["sample"])
        self.steps(20)
        self.tap("left")
        block = self.event("block", ready["sample"], "rival", "lift")
        self.wait(lambda r: actor(r)["behavior"] == "launcher" and actor(r)["frame"] >= 18, block["sample"])
        self.tap("e")
        rejected = self.event("request_rejected", block["sample"], "player", "chase")
        rejection = next(e for e in rejected["report"]["events"] if e["kind"] == "request_rejected" and e["id"] == "chase")
        assert rejection["reason"] == "required_hit", rejection
        shot("06-blocked")
        self.wait(lambda r: actor(r)["behavior"] == "idle", rejected["sample"])
        self.steps(45)
        rows = [r for r in self.rows if r["sample"] > ready["sample"]]
        spent = [e["rule"] for r in rows for e in r["report"]["events"] if e["actor"]=="player" and e["kind"]=="input_consume"]
        assert spent == ["launch"] and actor(rows[-1])["stamina"] == 100 and actor(rows[-1],"rival")["health"] == 100
        self.tap("f8")
        trace_file = folder/"graph-trace.json"
        deadline = time.monotonic()+5
        while True:
            try:
                trace = json.loads(trace_file.read_bytes())
                break
            except (FileNotFoundError, PermissionError, UnicodeDecodeError, json.JSONDecodeError):
                if time.monotonic() >= deadline:
                    raise
                time.sleep(.02)
        match = next(r for r in trace["records"] if r["world_step"] == rejected["report"]["step"] and r.get("actor") == "player"
                     and r.get("rule") == "chase" and r["reason"] == "required_hit")
        assert match["outcome"]["outcome"] == "block", match
        # The game's recorder captures the viewport every 20 fixed steps (3 Hz).
        frames = [json.loads(line) for line in (folder/"images.jsonl").read_text().splitlines()]
        frames = [f for f in frames if ready["sample"] <= f["sample"] <= rows[-1]["sample"]]
        assert len(frames) >= 4
        with tempfile.TemporaryDirectory(prefix="cd-guard-frames-") as temp:
            for i, frame in enumerate(frames):
                shutil.copyfile(folder/frame["file"],Path(temp)/f"{i:04d}.jpg")
            movie = output/"blocked-chase.mp4"
            subprocess.run(["ffmpeg","-v","error","-y","-framerate","3","-i",str(Path(temp)/"%04d.jpg"),
                            "-c:v","libx264","-crf","18","-pix_fmt","yuv420p","-movflags","+faststart",str(movie)], check=True)
        return {"source":self.method + ", R then Tab, Q, left mouse, E and F8 to save trace", "block_world_step":block["report"]["step"],
                "rejected_record":match,"consumed_rules":spent,"final_player_stamina":actor(rows[-1])["stamina"],
                "final_rival_health":actor(rows[-1],"rival")["health"], "final_player_behavior":actor(rows[-1])["behavior"],
                "video":movie.name,"video_sample_rate_hz":3,"video_samples":[f["sample"] for f in frames]}

    def inspect_launcher(self, shot):
        def debug_key(number):
            self._focus()
            vk = 0x70 + number - 1
            scan = user.MapVirtualKeyW(vk, 0)
            keydown = 1 | (scan << 16)
            if not user.PostMessageW(self.hw, 0x100, vk, keydown) or not user.PostMessageW(self.hw, 0x101, vk, keydown | 0xc0000000):
                raise ctypes.WinError(ctypes.get_last_error())

        before = self.reset()
        self.tap("q")
        self.wait(lambda r: r["packet"]["locked"], before)
        debug_key(3)
        self.wait(lambda r: "debug" in r["packet"]["commands"], before)
        debug_key(6)
        time.sleep(.1)
        debug_key(2)
        # F2 is posted asynchronously. Give the paused game time to process it
        # before injecting a mouse event through the separate input queue.
        time.sleep(.1)
        self.tap("left")
        time.sleep(.05)
        for _ in range(18):
            position = self.now()
            debug_key(7)
            row = self.wait(lambda _:True, position)
            played = [e for e in row["report"]["events"] if e["kind"]=="frame" and e["actor"]=="player" and e["id"]=="launcher"]
            if played and played[0]["frame"] == 13:
                contacts = row["report"]["diagnostics"]["contacts"]
                assert any(c.get("source") == "player" and c.get("region")=="lift_edge" for c in contacts), contacts
                shot("07-mixed-lift-frame13")
                debug_key(6)
                return {"world_step":row["report"]["step"], "event":played[0], "contacts":contacts,
                        "input":self.single_step_input}
        raise AssertionError("Frame 13 was never executed")


def main(trial=Playable):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    archive, output = args.archive.resolve(), args.output.resolve()
    output.mkdir(parents=True, exist_ok=True)
    SCAN.update(f2=0x3c, f3=0x3d, f4=0x3e, f5=0x3f, f6=0x40, f7=0x41, f8=0x42, f9=0x43)
    report = {"source": trial.method,
              "archive":archive.name, "archive_sha256":digest(archive).upper(), "passed":False, "screens":{}}
    with tempfile.TemporaryDirectory(prefix="cd-air-window-") as tmp:
        temp = Path(tmp)
        release, data = temp/"release", temp/"recording"
        release.mkdir()
        data.mkdir()
        os.environ["APPDATA"] = str(temp/"profile")
        exe, _ = extract_release(archive, release)
        lab = trial(exe, data, None)
        try:
            lab.start()
            report["pid"] = lab.process.pid

            def shot(label):
                deadline = time.monotonic()+5
                while time.monotonic() < deadline:
                    entry = lab.screenshot(output/(label+".png"))
                    if entry is not None:
                        report["screens"][label] = entry
                        return
                raise RuntimeError(f"Game screenshot failed: {label}")

            shot("01-courtyard")
            for key, name in (("f4","standard"), ("f5","mixed")):
                folder = lab.enter(key)
                lab.steps(5)
                shot("02-air" if key == "f4" else "03-mixed")
                report[name] = lab.combat()
                report[name]["session"] = folder.relative_to(data).as_posix()
            folder = lab.enter("f5")
            report["guard"] = lab.blocked_chase(folder, output, shot)
            report["guard"]["session"] = folder.relative_to(data).as_posix()
            folder = lab.enter("f5")
            report["active_region"] = lab.inspect_launcher(shot)
            report["active_region"]["session"] = folder.relative_to(data).as_posix()
            lab.tap("f9")
            time.sleep(1.0)
            shot("04-motion")
            lab.enter("f4")
            lab.tap("left")
            lab.wait(lambda r: actor(r)["behavior"] == "light_attack")
            shot("05-return")
        finally:
            lab.close()
            with zipfile.ZipFile(output/"window-recordings.zip", "w",zipfile.ZIP_DEFLATED,compresslevel=6) as z:
                for path in sorted(data.rglob("*")):
                    if path.is_file(): z.write(path, path.relative_to(data))
            report["exit_code"] = lab.process.returncode
            report["passed"] = len(report["screens"]) == 7 and "guard" in report and "active_region" in report and lab.process.returncode == 0
            write_json(output/"verification.json",report)
        assert report["passed"], report


if __name__ == "__main__":
    main()
