"""Repeat the Windows air scenarios without taking over the interactive desktop.

Requires pywin32. Only private HWND messages are posted to our child process.
The unmodified release writes its own frames. No desktop capture or SendInput.
"""

import ctypes
import shutil
import subprocess
import sys
import time
import traceback
import uuid
from pathlib import Path

import win32event
import win32process
import win32service

from verify_playable_window import Playable, SCAN, find_window, main, user, wt


def run_isolated():
    name = "CDTrial" + uuid.uuid4().hex
    desktop = win32service.CreateDesktop(name, 0, 0x01FF, None)
    startup = win32process.STARTUPINFO()
    startup.lpDesktop = name
    command = subprocess.list2cmdline([sys.executable, "-B", *sys.argv, "--worker", name])
    process, thread, pid, tid = win32process.CreateProcess(
        None, command, None, None, False, subprocess.CREATE_NO_WINDOW, None, None, startup
    )
    win32event.WaitForSingleObject(process, win32event.INFINITE)
    return win32process.GetExitCodeProcess(process)


class Isolated(Playable):
    method = "Windows release on a separate desktop. PostMessage keyboard and mouse to its own HWND, Movie Maker 60 Hz."
    single_step_input = method

    def inspect_launcher(self, shot):
        # This capture source flushes every 20 samples. Count rendered frames
        # while paused, then verify the actual rows after the next flush.
        start = self.reset()
        self.tap("q")
        self.wait(lambda r: r["packet"]["locked"], start)
        self.tap("f3")
        self.wait(lambda r: "debug" in r["packet"]["commands"], start)
        self.tap("f6")
        time.sleep(0.2)
        self.tap("f2")
        time.sleep(0.15)
        self.tap("left")
        time.sleep(0.15)
        for _ in range(14):
            self.tap("f7")
            self.rendered_frame()
        shot("07-mixed-lift-frame13")
        self.tap("f6")
        row = self.wait(
            lambda r: any(
                e["kind"] == "frame" and e["actor"] == "player" and e["id"] == "launcher" and e["frame"] == 13
                for e in r["report"]["events"]
            ),
            start,
        )
        event = next(e for e in row["report"]["events"] if e["kind"] == "frame" and e["actor"] == "player")
        contacts = row["report"]["diagnostics"]["contacts"]
        assert any(c.get("source") == "player" and c.get("region") == "lift_edge" for c in contacts)
        return {
            "world_step": row["report"]["step"],
            "event": event,
            "contacts": contacts,
            "input": self.method,
        }

    def screenshot(self, dest):
        frame = self.rendered_frame()
        shutil.copyfile(frame, dest)
        return {
            "method": self.method,
            "file": dest.name,
            "render_frame": frame.stem,
            "foreground_at_capture": False,
        }

    def rendered_frame(self):
        # Skip the frame currently being written. Wait for two fully rendered frames.
        initial = len(list(self.frames.glob("*.png")))
        deadline = time.monotonic() + 4
        while time.monotonic() < deadline:
            frames = sorted(self.frames.glob("*.png"))
            if len(frames) >= initial + 3:
                return frames[-2]
            time.sleep(0.01)
        raise TimeoutError("No complete release frame")

    def __init__(self, executable, output, project):
        self.output = output
        self.hw = self.file = None
        self.line_buffer = b""
        self.rows = []
        self.log = (output / "window.log").open("w", encoding="utf8")
        self.frames = output.parent / "frames"
        self.frames.mkdir()
        self.process = subprocess.Popen(
            [
                str(executable),
                "--log-file",
                str(output / "godot.log"),
                "--resolution",
                "960x540",
                "--max-fps",
                "60",
                "--fixed-fps",
                "60",
                "--write-movie",
                str(self.frames / "run.png"),
                "--",
                f"--device-capture={output.as_posix()}",
                "--device-source=windows_postmessage",
            ],
            cwd=output,
            stdout=self.log,
            stderr=self.log,
        )

    def start(self):
        deadline = time.monotonic() + 25
        while time.monotonic() < deadline:
            self.hw = find_window(self.process.pid)
            if self.hw and (self.output / "steps.jsonl").is_file():
                break
            time.sleep(0.05)
        assert self.hw
        self._focus()
        self.file = (self.output / "steps.jsonl").open("rb")
        self.wait(lambda _: True)

    def _focus(self):
        pid = wt.DWORD()
        user.GetWindowThreadProcessId(self.hw, ctypes.byref(pid))
        if self.process.pid != pid.value or self.process.poll() is not None:
            raise RuntimeError("The test release no longer owns its window")

    def _post(self, message, key, arg):
        self._focus()
        if not user.PostMessageW(self.hw, message, key, arg):
            raise ctypes.WinError(ctypes.get_last_error())

    def pointer(self, x, y):
        self._focus()
        rect = wt.RECT()
        user.GetClientRect(self.hw, ctypes.byref(rect))
        self.xy = round(rect.right * x) + (round(rect.bottom * y) << 16)
        self._post(0x200, 0, self.xy)

    def tap(self, button):
        self._focus()
        if button == "left":
            self.pointer(0.5, 0.55)
            self._post(0x201, 1, self.xy)
            self._post(0x202, 0, self.xy)
            return
        scan = SCAN[button]
        vk = user.MapVirtualKeyW(scan, 1)
        code = 1 | (scan << 16)
        self._post(0x100, vk, code)
        self._post(0x101, vk, code | 0xC0000000)


def require_private_desktop(expected):
    name = ctypes.create_unicode_buffer(128)
    desk = user.GetThreadDesktop(ctypes.windll.kernel32.GetCurrentThreadId())
    if (
        not user.GetUserObjectInformationW(desk, 2, name, 256, ctypes.byref(wt.DWORD()))
        or not expected.startswith("CDTrial")
        or name.value != expected
    ):
        raise RuntimeError("No private test desktop")


if __name__ == "__main__":
    if "--worker" not in sys.argv:
        raise SystemExit(run_isolated())
    expected = sys.argv.pop()
    sys.argv.pop()
    require_private_desktop(expected)
    output = Path(sys.argv[sys.argv.index("--output") + 1])
    output.mkdir(parents=True, exist_ok=True)
    (output / "isolated-error.log").unlink(missing_ok=True)
    try:
        if "--new-scenes" in sys.argv:
            from windows import record_new_scenes

            record_new_scenes(Path(sys.argv[sys.argv.index("--archive") + 1]).resolve(), output.resolve())
        elif "--chains" in sys.argv:
            from verify_nine_hits import run

            run(Isolated, Path(sys.argv[sys.argv.index("--archive") + 1]).resolve(), output.resolve(),
                assist="--assist" in sys.argv)
        else:
            main(Isolated)
    except Exception:
        (output / "isolated-error.log").write_text(traceback.format_exc(), encoding="utf8")
        raise
