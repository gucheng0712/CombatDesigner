"""Capture a real no-argument Windows launch of a released PCK game, then close the same HWND."""
import argparse
import ctypes
from ctypes import wintypes
from datetime import datetime
import json
from pathlib import Path
import platform
import subprocess
import sys
import tempfile
import time

from PIL import ImageGrab

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from phase2_device_windows import find_window, user
from verify_phase2_windows import digest, extract_release, write_json


def timestamp():
    return datetime.now().astimezone().isoformat(timespec="milliseconds")


def title(hwnd):
    size = user.GetWindowTextLengthW(hwnd)
    value = ctypes.create_unicode_buffer(size + 1)
    user.GetWindowTextW(hwnd, value, len(value))
    return value.value


def capture(hwnd, dest):
    # Read the composed client while this exact window is topmost. Windows may deny
    # foreground activation, and PrintWindow can return black for a D3D12 swapchain.
    rect = wintypes.RECT()
    user.GetClientRect(hwnd,ctypes.byref(rect))
    origin = wintypes.POINT(0,0)
    user.ClientToScreen(hwnd,ctypes.byref(origin))
    bbox = (origin.x,origin.y,origin.x+rect.right,origin.y+rect.bottom)
    user.SetWindowPos.argtypes = (wintypes.HWND,wintypes.HWND,ctypes.c_int,ctypes.c_int,ctypes.c_int,ctypes.c_int,wintypes.UINT)
    user.WindowFromPoint.argtypes = (wintypes.POINT,)
    user.WindowFromPoint.restype = wintypes.HWND
    preserve_rect = 0x0001 | 0x0002 | 0x0010
    if not user.SetWindowPos(hwnd,-1,0,0,0,0,preserve_rect):
        return None
    try:
        time.sleep(.15)
        center = wintypes.POINT(origin.x+rect.right//2, origin.y+rect.bottom//2)
        if user.WindowFromPoint(center) != hwnd: return None
        frame = ImageGrab.grab(bbox=bbox,all_screens=True)
        if user.WindowFromPoint(center) != hwnd: return None
        foreground = user.GetForegroundWindow() == hwnd
    finally:
        user.SetWindowPos(hwnd,-2,0,0,0,0,preserve_rect)
    method = "Windows composed desktop, launched topmost HWND client rectangle"
    colors = frame.resize((128,72)).convert("RGB").getcolors(128*72)
    if len(colors) < 320 or sum(n for n,c in colors if max(c)-min(c)>25) < 128*72*0.04:
        return None
    frame.save(dest)
    return {"method":method,"foreground_at_capture":foreground,"screen_client_origin":[origin.x,origin.y],
            "client_size_px":[rect.right,rect.bottom],"capture_size_px":list(frame.size),
            "file":dest.name,"sha256":digest(dest).upper(),"captured_at":timestamp()}


def run(archive,output):
    output.mkdir(parents=True,exist_ok=True)
    final = {"passed":False,"archive":archive.name,"archive_sha256":digest(archive).upper(),"os":platform.platform(),
             "method":"CreateProcess executable only, fresh extraction as working directory, no command-line arguments or input events","arguments":[]}
    try:
        with tempfile.TemporaryDirectory(prefix="CombatDesigner-no-arguments-") as tmp:
            root = Path(tmp).resolve()
            exe,files = extract_release(archive,root)
            final.update({"fresh_working_directory":str(exe.parent),"release_files":files,"executable":exe.name,"exe_sha256":digest(exe).upper(),"started_at":timestamp()})
            with (output/"process.log").open("wb") as stream:
                game = subprocess.Popen([str(exe)],cwd=exe.parent,stdin=subprocess.DEVNULL,stdout=stream,stderr=subprocess.STDOUT)
                hwnd = None
                try:
                    final["pid"] = game.pid
                    started = time.monotonic()
                    while time.monotonic()-started<45:
                        if game.poll() is not None:
                            raise RuntimeError(f"Exited before capture with code {game.returncode}")
                        hwnd = find_window(game.pid)
                        if hwnd and time.monotonic()-started>=4:
                            if user.GetForegroundWindow() != hwnd:
                                user.SetForegroundWindow(hwnd)
                            shot = capture(hwnd,output/"arena.png")
                            if shot is not None:
                                break
                        time.sleep(.25)
                    else:
                        raise RuntimeError("Timed out waiting for the launched process to display the playable scene")
                    final.update({"hwnd":hex(hwnd),"window_title":title(hwnd),"window_visible":bool(user.IsWindowVisible(hwnd)),"screenshot":shot})
                finally:
                    if game.poll() is None and hwnd:
                        final["close_requested_at"] = timestamp()
                        final["close_message"] = "WM_CLOSE"
                        final["close_message_sent"] = bool(user.PostMessageW(hwnd,0x0010,0,0))
                    try:
                        code = game.wait(timeout=15)
                    except subprocess.TimeoutExpired:
                        game.kill()
                        game.wait(timeout=5)
                        raise RuntimeError("Process required forced termination instead of a normal window close")
                    final["exit_code"] = code
                    final["exited_at"] = timestamp()
            final["passed"] = bool(final.get("close_message_sent") and final["window_visible"] and code == 0 and final.get("screenshot"))
    finally:
        write_json(output/"launch.json",final)
    if not final["passed"]: raise RuntimeError(final)
    print(json.dumps({key:final[key] for key in ("pid","archive_sha256","window_title","close_message","exit_code")},ensure_ascii=False))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive",type=Path,required=True)
    parser.add_argument("--output",type=Path,required=True)
    args = parser.parse_args()
    run(args.archive.resolve(),args.output.resolve())
