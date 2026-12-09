"""Exercise a real exported Godot window with Windows SendInput. This is OS synthesis.

Only sends input while the exact launched process owns the foreground window.
The verdict reads back the game's packets, actual combat events and fixed-step
reports. Human physical keyboard or controller signoff must be collected separately.
"""
import argparse
import ctypes as ct
import hashlib
import json
import math
import os
import subprocess
import sys
import time
from ctypes import wintypes as wt
from pathlib import Path

user = ct.WinDLL("user32", use_last_error=True)
user.SetProcessDPIAware()
PTR = wt.WPARAM
class KEY(ct.Structure):
    _fields_ = [("vk", wt.WORD), ("scan", wt.WORD), ("flags", wt.DWORD),
                ("time", wt.DWORD), ("extra", PTR)]
class MOUSE(ct.Structure):
    _fields_ = [("dx", wt.LONG), ("dy", wt.LONG), ("data", wt.DWORD),
                ("flags", wt.DWORD), ("time", wt.DWORD), ("extra", PTR)]
class PAYLOAD(ct.Union):
    _fields_ = [("key", KEY), ("mouse", MOUSE)]
class INPUT(ct.Structure):
    _fields_ = [("kind", wt.DWORD), ("payload", PAYLOAD)]
enum_callback = ct.WINFUNCTYPE(wt.BOOL, wt.HWND, wt.LPARAM)
user.GetForegroundWindow.restype = wt.HWND
user.SendInput.argtypes = (wt.UINT, ct.POINTER(INPUT), ct.c_int)
user.GetWindowThreadProcessId.argtypes = (wt.HWND, ct.POINTER(wt.DWORD))
user.PostMessageW.argtypes = (wt.HWND, wt.UINT, wt.WPARAM, wt.LPARAM)
SCAN = {"w":0x11, "d":0x20, "a":0x1e, "s":0x1f, "e":0x12, "q":0x10,
        "r":0x13, "tab":0x0f, "space":0x39, "shift":0x2a, "v":0x2f}
MOUSE_FLAGS = {"left":(2,4),"right":(8,16)}

def write(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2)+"\n", encoding="utf-8")

def digest(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source,"sha256").hexdigest()

def find_window(pid):
    found = []
    @enum_callback
    def visit(hwnd, _):
        current = wt.DWORD()
        user.GetWindowThreadProcessId(hwnd, ct.byref(current))
        if current.value == pid and user.IsWindowVisible(hwnd):
            rect = wt.RECT()
            user.GetClientRect(hwnd, ct.byref(rect))
            if rect.right > 300 and rect.bottom > 200:
                found.append(hwnd)
        return True
    user.EnumWindows(visit, 0)
    return found[0] if found else None

class Trial:
    def __init__(self, executable, output, project, lock_relative=False, expected_dodge_distance=2.4, single_cut=False,
                 combat_redesign=False):
        self.output = output
        self.lock_relative = lock_relative
        self.expected_dodge_distance = expected_dodge_distance
        self.combat_redesign = combat_redesign
        self.single_cut = single_cut or combat_redesign
        self.first_active_frame = 18 if self.single_cut else 10
        self.follow_window_start = 37 if self.single_cut else 15
        self.process = None
        self.hw = None
        self.rows = []
        self.markers = []
        self.file = None
        self.line_buffer = b""
        self.source = "windows_sendinput"
        self.executable = executable.resolve()
        args = [str(self.executable)]
        if project:
            args += ["--path",str(project.resolve()),"res://samples/phase2/arena.tscn"]
        args += ["--log-file",str(output/"godot.log"),"--position","105,75","--resolution","960x540","--max-fps","120",
                 "--",f"--device-capture={output.as_posix()}","--device-source="+self.source]
        self.log = (output/"window.log").open("w",encoding="utf-8")
        self.process = subprocess.Popen(args, cwd=output, stdout=self.log, stderr=self.log)
        self.checks = {}

    def start(self):
        deadline = time.monotonic()+35
        while time.monotonic() < deadline:
            if self.process.poll() is not None:
                raise RuntimeError(f"Window exited at startup {self.process.returncode}")
            self.hw = find_window(self.process.pid)
            if self.hw and (self.output/"steps.jsonl").exists():
                break
            time.sleep(.05)
        if not self.hw or not (self.output/"steps.jsonl").exists():
            raise RuntimeError("No capture and game window within 35 s")
        user.ShowWindow(self.hw,5)
        user.SetForegroundWindow(self.hw)
        # A just-created window may receive activation after its first physics step.
        # No input is sent while waiting. Later focus loss still stops immediately.
        deadline = time.monotonic()+1.0
        while user.GetForegroundWindow() != self.hw and time.monotonic()<deadline:
            time.sleep(.05)
        self._focus()
        self.file = (self.output/"steps.jsonl").open("rb")
        self.wait(lambda _: True)
        self.pointer(.50,.55)

    def _focus(self):
        if user.GetForegroundWindow() != self.hw:
            raise RuntimeError("Game window lost foreground ownership. Stopped all injected input.")

    def pointer(self, x, y):
        self._focus()
        area = wt.RECT()
        user.GetClientRect(self.hw,ct.byref(area))
        point = wt.POINT(round(area.right*x),round(area.bottom*y))
        user.ClientToScreen(self.hw,ct.byref(point))
        user.SetCursorPos(point.x,point.y)

    def wait_pointer(self, x):
        for offset in (0.0, .04, -.04):
            start=self.now()
            self.pointer(x+offset,.48)
            self.steps(4)
            if any(e["type"]=="pointer" for row in self.rows if row["sample"]>start for e in row["packet"]["raw"]):
                return
        raise RuntimeError("No Windows pointer motion observed")
    def send(self, button, down):
        self._focus()
        if button in MOUSE_FLAGS:
            flags = MOUSE_FLAGS[button][0 if down else 1]
            event = INPUT(0,PAYLOAD(mouse=MOUSE(0,0,0,flags,0,0)))
        else:
            event = INPUT(1,PAYLOAD(key=KEY(0,SCAN[button],8 if down else 10,0,0)))
        if user.SendInput(1,ct.byref(event),ct.sizeof(INPUT)) != 1:
            raise ct.WinError(ct.get_last_error())

    def tap(self, button):
        self.send(button,True)
        self.send(button,False)

    def poll(self):
        chunk = self.file.read()
        if chunk:
            lines = (self.line_buffer+chunk).split(b"\n")
            self.line_buffer = lines.pop()
            for line in lines:
                if line.strip():
                    self.rows.append(json.loads(line))

    def wait(self,predicate,after=0,seconds=6):
        deadline = time.monotonic()+seconds
        index = len(self.rows)-1 if self.rows else 0
        while time.monotonic() < deadline:
            self.poll()
            for index in range(index,len(self.rows)):
                row=self.rows[index]
                if row["sample"]>after and predicate(row):
                    return row
            index=len(self.rows)
            if self.process.poll() is not None:
                raise RuntimeError("The game closed before completing the route")
            time.sleep(.0015)
        tail = self.rows[-1] if self.rows else {}
        raise RuntimeError(f"Timed out after sample {after}. Last sample {tail.get('sample')} player {actor(tail) if tail else None}")

    def now(self):
        self.poll()
        return self.rows[-1]["sample"]

    def steps(self, count):
        start=self.now()
        return self.wait(lambda r:r["sample"]>=start+count)

    def state(self, name, after):
        return self.wait(lambda r: actor(r)["behavior"]==name,after)

    def event(self, kind, after, actor_id="player", identifier=None):
        return self.wait(lambda row: any(e["kind"]==kind and e["actor"]==actor_id
                         and (identifier is None or e["id"]==identifier) for e in row["report"]["events"]),after)

    def mark(self, label, start):
        self.markers.append({"label":label,"first_sample":start+1,"last_sample":self.now()})

    def reset(self, button="r"):
        n=self.now()
        self.tap(button)
        self.wait(lambda r: r["report"]["step"]==1, n)
        self.steps(2)
        return self.now()

    def exercise(self):
        self.start()
        start = self.reset()
        self.wait_pointer(.17)
        self.wait_pointer(.85)
        self.send("w",True)
        self.steps(5)
        self.send("d",True)
        self.steps(5)
        self.send("w",False)
        self.send("d",False)
        self.steps(3)
        self.mark("K1_pointer_cardinal_diagonal",start)
        if self.combat_redesign and self.lock_relative:
            # The new release starts camera-relative. V selects the optional target axes.
            self.tap("v")
            self.steps(2)
        if self.single_cut:
            self.single_attack(hold=False)
            self.single_attack(hold=True)
        start=self.reset()
        self.tap("q")
        self.steps(2)
        self.tap("left")
        first=self.state("light_attack",start)
        self.wait(lambda r:actor(r)["behavior"]=="light_attack" and actor(r)["frame"]>=self.follow_window_start-1,first["sample"])
        self.tap("left")
        follow=self.state("light_follow",first["sample"])
        last_attack=follow
        if self.combat_redesign:
            self.wait(lambda r:actor(r)["behavior"]=="light_follow" and actor(r)["frame"]>=30,follow["sample"])
            self.tap("left")
            last_attack=self.state("light_third",follow["sample"])
        self.state("idle",last_attack["sample"])
        self.mark("K1_ground_combo",start)
        # Choose timed counter through the normal device menu (idle -> guard -> attack).
        self.reset("tab")
        start=self.reset("tab")
        self.tap("q")
        self.send("right",True)
        self.event("block",start)
        self.steps(6)
        self.send("right",False)
        self.state("idle",start+18)
        self.mark("K1_guard_release",start)
        self.reset("tab")
        start=self.reset("tab")
        self.tap("q")
        side_key="d" if self.lock_relative else "w"
        self.send(side_key,True)
        self.steps(12)
        self.send(side_key,False)
        self.steps(2)
        self.mark("K1_lock_strafe",start)
        start=self.now()
        self.tap("space")
        jump=self.state("jump",start)
        self.steps(2)
        self.tap("left")
        air=self.state("air_attack",jump["sample"])
        landing=self.wait(lambda r:actor(r)["behavior"] in
                          (("air_land","land") if self.combat_redesign else ("land",)),air["sample"])
        self.state("idle",landing["sample"])
        self.mark("K1_air_and_landing",start)
        if self.lock_relative or self.combat_redesign:
            start=self.reset()
            self.tap("q")
            self.steps(1)
            self.send("s",True)
            self.steps(2)
            self.tap("shift")
            dodge=self.state("dodge",start)
            self.send("s",False)
            self.state("idle",dodge["sample"])
            self.mark("K1_lock_retreat_dodge",start)
        # One remaining TTL at the first real hit. Deliver attack pair during the freeze.
        # A repeated attempt handles Windows scheduler jitter; the recorded steps decide.
        self.buffered_freeze()
        if self.single_cut:
            self.late_recovery_batch()
        self.reset("tab")
        start=self.reset("tab")
        self.wait(lambda r:actor(r,"rival")["behavior"]=="light_attack" and actor(r,"rival")["frame"]>=self.first_active_frame-5,start)
        self.tap("e")
        self.event("input_invalid",start,identifier="special")
        self.tap("shift")
        self.steps(40)
        self.mark("K2_interrupted_then_new_input",start)

    def single_attack(self, hold):
        start=self.reset()
        self.tap("q")
        self.steps(1)
        self.send("left",True)
        if not hold:
            self.send("left",False)
        first=self.state("light_attack",start)
        self.state("idle",first["sample"])
        self.steps(12)
        if hold:
            self.send("left",False)
            self.wait(lambda r:any(edge["intent"]=="attack" and not edge["pressed"] for edge in r["packet"]["inputs"]),first["sample"])
        self.mark("K1_single_attack_hold" if hold else "K1_single_attack_tap",start)

    def buffered_freeze(self):
        for attempt in range(1,8):
            start=self.reset()
            self.tap("q")
            self.steps(1)
            self.tap("left")
            # The snapshot frame is the next frame to execute. An edge with a
            # nine-step lifetime must be sampled seven frames before contact
            # to have exactly one step remaining after the contact step ages it.
            self.wait(lambda r:actor(r)["behavior"]=="light_attack" and actor(r)["frame"]>=self.first_active_frame-7,start)
            self.tap("e")
            hit=self.event("hit",start,"rival")
            self.tap("left")
            self.tap("left")
            self.state("idle",hit["sample"]+10)
            self.mark(f"K2_freeze_attempt_{attempt}",start)
            selected=[r for r in self.rows if start<r["sample"]<=self.rows[-1]["sample"]]
            if all(self.freeze_checks(selected).values()):
                return

    def late_recovery_batch(self):
        start=self.reset()
        self.tap("q")
        self.steps(1)
        self.tap("left")
        self.wait(lambda r:actor(r)["behavior"]=="light_attack" and actor(r)["frame"]>=self.follow_window_start-4,start)
        self.tap("left")
        self.tap("left")
        follow=self.state("light_follow",start)
        self.state("idle",follow["sample"])
        self.steps(2)
        self.mark("K2_late_recovery_batch",start)

    def freeze_checks(self,rows):
        contacts = [i for i,r in enumerate(rows) if any(e["actor"]=="rival" and e["kind"]=="hit"
                    and e["id"]=="strike_a" for e in r["report"]["events"])]
        if not contacts:
            return {"one_remaining":False}
        i=contacts[0]
        ttl = lambda r:next((e["remaining"] for e in actor(r)["inputs"] if e["intent"]=="special" and e["pressed"]),0)
        held = [r for r in rows[i+1:] if r["report"]["step"]<=rows[i]["report"]["step"]+3]
        events=[e for r in rows for e in r["report"]["events"] if e["actor"]=="player"]
        edges=[e for r in held for e in r["packet"]["inputs"] if e["intent"]=="attack"]
        checks={"one_remaining":ttl(rows[i])==1 and len(held)==3 and all(ttl(r)==1 for r in held),
                "expired_not_used":any(e["kind"]=="input_expire" and e["id"]=="special" for e in events)
                    and not any(e["kind"]=="input_consume" and e["id"]=="special" for e in events),
                "freeze_press_release_pair": [e["pressed"] for e in edges]==[True,False,True,False]}
        if self.single_cut:
            presses={e["input_id"] for r in held for e in r["report"]["events"]
                     if e["actor"]=="player" and e["kind"]=="input" and e["id"]=="attack" and e["pressed"]}
            expired={e["input_id"] for r in rows[i+1:] if actor(r)["behavior"]=="light_attack" and actor(r)["frame"]<=self.follow_window_start
                     for e in r["report"]["events"] if e["actor"]=="player" and e["kind"]=="input_expire" and e["id"]=="attack"}
            checks["both_freeze_presses_expired_before_window"]=len(presses)==2 and presses.issubset(expired)
            checks["no_early_follow"]=not any(e["kind"]=="transition" and e.get("target")=="light_follow" for e in events)
        else:
            checks["batch_commits_once"]=sum(e["kind"]=="transition" and e["id"]=="follow" for e in events)==1 and any(
                e["kind"]=="input_invalid" and e.get("reason")=="same_batch" for e in events)
        return checks

    def verify(self):
        camera_forward=None
        for marker in self.markers:
            rows=[r for r in self.rows if marker["first_sample"]<=r["sample"]<=marker["last_sample"]]
            if not rows:
                continue
            events=[e for r in rows for e in r["report"]["events"] if e["actor"]=="player"]
            entered=lambda name:any(e["kind"]=="transition" and e.get("target")==name for e in events)
            label=marker["label"]
            if "pointer" in label:
                moves=[r["packet"]["move"] for r in rows]
                magnitudes=[math.hypot(v[0],v[2]) for v in moves]
                aims=[r["packet"]["aim"] for r in rows]
                dot=lambda a,b:a[0]*b[0]+a[2]*b[2]
                distinct=any(a[0]*b[0]+a[2]*b[2]<.85 for a in moves for b in moves if dot(a,a)>.95 and dot(b,b)>.95)
                self.checks[label]={"free_aim_changed":any(dot(a,b)<.4 for a in aims for b in aims),
                    "two_directions_equal_speed":distinct and any(v>.99 for v in magnitudes) and max(magnitudes)<1.001}
                # W is the first movement in this capture, with the same camera as the locked trial.
                camera_forward=next((v for v in moves if math.hypot(v[0],v[2])>.99),None)
            if "combo" in label:
                edges=[e["pressed"] for r in rows for e in r["packet"]["inputs"] if e["intent"]=="attack"]
                attack_count=3 if self.combat_redesign else 2
                self.checks[label]={"light_to_follow":entered("light_follow"), "edge_order":edges==[True,False]*attack_count}
                if self.combat_redesign:
                    targets=[e["target"] for e in events if e["kind"]=="transition"]
                    hits=[(e["id"],e["damage"]) for r in rows for e in r["report"]["events"]
                          if e["kind"]=="hit" and e["actor"]=="rival" and e.get("source")=="player"]
                    self.checks[label].update({"three_entries_then_idle":targets==["light_attack","light_follow","light_third","idle"],
                        "one_hit_per_cut":hits==[("strike_a",8),("follow_cut",13),("third_cut",18)]})
            if label.startswith("K1_single_attack_"):
                edges=[(r["sample"],e["pressed"]) for r in rows for e in r["packet"]["inputs"] if e["intent"]=="attack"]
                hits=[e for r in rows for e in r["report"]["events"]
                      if e["kind"]=="hit" and e["actor"]=="rival" and e.get("source")=="player"]
                entries=[e["target"] for e in events if e["kind"]=="transition" and e.get("target") in ("light_attack","light_follow","light_third")]
                frames=[e["frame"] for e in events if e["kind"]=="frame" and e["id"]=="light_attack"]
                self.checks[label]={"one_press_and_release":[pressed for _,pressed in edges]==[True,False],
                    "one_complete_light_attack":entries==["light_attack"] and frames==list(range(54)) and actor(rows[-1])["behavior"]=="idle",
                    "one_eight_damage_contact":[(e["id"],e["damage"]) for e in hits]==[("strike_a",8)]}
                if label.endswith("_hold"):
                    ended=[r["sample"] for r in rows if any(e["actor"]=="player" and e["kind"]=="transition"
                           and e.get("target")=="idle" for e in r["report"]["events"])]
                    self.checks[label]["release_after_recovery"]=bool(ended and edges and edges[-1][0]>ended[0]+9)
            if label=="K2_late_recovery_batch":
                presses=[e["input_id"] for e in events if e["kind"]=="input" and e["id"]=="attack" and e["pressed"]]
                consumed={e["input_id"] for e in events if e["kind"]=="input_consume" and e.get("rule")=="follow"}
                invalidated={e["input_id"] for e in events if e["kind"]=="input_invalid" and e.get("reason")=="same_batch"}
                light_entries=[e["target"] for e in events if e["kind"]=="transition" and e.get("target") in ("light_attack","light_follow","light_third")]
                self.checks[label]={"three_presses":len(presses)==3,
                    "two_late_presses_share_one_commit":len(consumed)==1 and len(invalidated)==1 and consumed.isdisjoint(invalidated)
                        and (consumed | invalidated)==set(presses[1:]),
                    "one_follow_then_idle":light_entries==["light_attack","light_follow"] and actor(rows[-1])["behavior"]=="idle"}
            if "guard" in label:
                shield=[r for r in rows if r["packet"]["guard"]]
                self.checks[label]={"held":len(shield)>8, "blocked":any(e["kind"]=="block" for e in events),
                    "released_to_idle":entered("idle") and not rows[-1]["packet"]["guard"]}
            if "strafe" in label:
                moved=[r for r in rows if math.hypot(*r["packet"]["move"][::2])>.98 and r["packet"]["locked"]]
                def strafe_sample(r):
                    aim=r["packet"]["aim"]
                    move=r["packet"]["move"]
                    p=actor(r)["position"]
                    q=actor(r,"rival")["position"]
                    dx,dz=q[0]-p[0],q[2]-p[2]
                    return (aim[0]*dx+aim[2]*dz)/max(.001,math.hypot(dx,dz))>.98 and abs(move[0]*aim[0]+move[2]*aim[2])<.85
                if self.combat_redesign and not self.lock_relative:
                    free_w=() if camera_forward is None else (camera_forward[0],camera_forward[2])
                    def unchanged_axis(r):
                        requested=r["packet"]["move"]
                        aim=r["packet"]["aim"]
                        p,q=actor(r)["position"],actor(r,"rival")["position"]
                        dx,dz=q[0]-p[0],q[2]-p[2]
                        return (free_w and requested[0]*free_w[0]+requested[2]*free_w[1]>.999
                                and (aim[0]*dx+aim[2]*dz)/max(.001,math.hypot(dx,dz))>.98)
                    matching=len(moved)>=4 and all(unchanged_axis(r) for r in moved)
                    if matching:
                        p=actor(moved[0])["position"]
                        q=actor(moved[-1])["position"]
                        matching=(q[0]-p[0])*free_w[0]+(q[2]-p[2])*free_w[1]>.2
                    self.checks[label]={"locked_w_moves_along_free_camera_w_while_aiming_at_rival":bool(matching)}
                else:
                    self.checks[label]={"locked_strafe":len(moved)>=4 and any(strafe_sample(r) for r in moved)
                        and math.dist(actor(moved[0])["position"],actor(moved[-1])["position"])>.2}
            if "air" in label:
                if self.combat_redesign:
                    attack_frames=[e["frame"] for e in events if e["kind"]=="attack" and e["id"]=="air_cut"]
                    destinations=[e["target"] for e in events if e["kind"]=="transition"]
                    air_landed=destinations==["jump","air_attack","air_land","idle"]
                    natural_fall=destinations==["jump","air_attack","fall","land","idle"]
                    recovery="air_land" if air_landed else "land"
                    recovery_frames=[e["frame"] for e in events if e["kind"]=="frame" and e["id"]==recovery]
                    self.checks[label]={"real_landing_path":air_landed or natural_fall,
                        "new_air_attack_window":attack_frames==list(range(16,23)),
                        "full_landing_recovery":recovery_frames==list(range(20 if air_landed else 7))}
                else:
                    self.checks[label]={key:entered(key) for key in ["jump","air_attack","fall","land","idle"]}
            if label=="K1_lock_retreat_dodge":
                advancing = [r for r in rows if any(e["actor"]=="player" and e["kind"]=="frame" and e["id"]=="dodge"
                             for e in r["report"]["events"])]
                self.checks[label] = {"sixteen_frames":len(advancing)==16}
                if advancing:
                    first, last = advancing[0], advancing[-1]
                    origin = first["report"]["diagnostics"]["paths"]["player"]["points"][0]
                    finish = actor(last)["position"]
                    rival = actor(first,"rival")["position"]
                    retreat = [origin[i]-rival[i] for i in (0,2)]
                    travel = [finish[i]-origin[i] for i in (0,2)]
                    distance = math.hypot(*travel)
                    away = sum(a*b for a,b in zip(retreat,travel))/max(.0001,math.hypot(*retreat)*distance)
                    self.checks[label]["full_curve"]=abs(distance-self.expected_dodge_distance)<.002
                    if self.combat_redesign and not self.lock_relative:
                        self.checks[label]["toward_camera_down"]=bool(camera_forward and
                            -(travel[0]*camera_forward[0]+travel[1]*camera_forward[2])/max(.0001,distance)>.999)
                    else:
                        self.checks[label]["away_from_locked_rival"]=away>.999
            if "freeze" in label:
                self.checks[label]=self.freeze_checks(rows)
            if "interrupted" in label:
                invalid=next((r["sample"] for r in rows for e in r["report"]["events"] if e["kind"]=="input_invalid" and e["id"]=="special" and e.get("reason")=="interrupted"),0)
                self.checks[label]={"old_invalid":bool(invalid),"new_press_cached":any(r["sample"]>invalid and any(e["intent"]=="dodge" and e["pressed"] for e in actor(r)["inputs"]) for r in rows)}
        required=["K1_pointer_cardinal_diagonal","K1_ground_combo","K1_guard_release","K1_lock_strafe","K1_air_and_landing","K2_interrupted_then_new_input"]
        if self.lock_relative or self.combat_redesign:
            required.append("K1_lock_retreat_dodge")
        if self.single_cut:
            required.extend(["K1_single_attack_tap", "K1_single_attack_hold", "K2_late_recovery_batch"])
        return all(k in self.checks and all(self.checks[k].values()) for k in required) and any(all(v.values()) for k,v in self.checks.items() if k.startswith("K2_freeze"))

    def close(self):
        if self.hw and self.process.poll() is None:
            user.PostMessageW(self.hw,0x10,0,0)
        if self.process.poll() is None:
            try:
                self.process.wait(6)
            except subprocess.TimeoutExpired:
                self.process.terminate()
                self.process.wait()
        if self.file is not None:
            self.poll()
            self.file.close()
        self.log.close()

def actor(row, who="player"):
    return row["report"]["actors"][who]

def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("exe", type=Path)
    parser.add_argument("output",type=Path)
    parser.add_argument("--archive",type=Path,help="Original release ZIP to identify the run")
    parser.add_argument("--project",type=Path,help="Source-project dry run using the GUI editor executable")
    parser.add_argument("--lock-relative",action="store_true",
                        help="Verify target-relative lock movement and backward dodge in the controls build")
    parser.add_argument("--single-cut", action="store_true",
                        help="Use the 54-frame playable light attack and verify early expiry and late buffered presses")
    parser.add_argument("--combat-redesign", action="store_true",
                        help="Verify camera-relative movement, three individual cuts, and aerial recovery. "
                             "Add --lock-relative to select target-relative movement using V.")
    parser.add_argument("--expected-dodge-distance", type=float, default=2.4,
                        help="Unobstructed dodge length in metres; use 1.1 for the archived controls build")
    args=parser.parse_args()
    out=args.output.resolve()
    out.mkdir(parents=True,exist_ok=True)
    if (out/"steps.jsonl").exists():
        parser.error("Choose a new capture directory")
    trial=Trial(args.exe, out, args.project, args.lock_relative, args.expected_dodge_distance,
                args.single_cut, args.combat_redesign)
    error=None
    try:
        trial.exercise()
    except (RuntimeError, OSError, KeyError) as exc:
        error=str(exc)
    finally:
        trial.close()
    ok=trial.verify()
    recorded_log=out/"godot.log"
    engine_errors=[line for line in recorded_log.read_text(encoding="utf-8",errors="replace").splitlines()
                   if line.lstrip().startswith(("ERROR:","SCRIPT ERROR:","FATAL:"))] if recorded_log.is_file() else ["Missing Godot log"]
    if engine_errors and not error:
        error="; ".join(engine_errors[:4])
    write(out/"windows-input-results.json",{"source":"Windows SendInput, software-generated OS input",
          "physical_operation":"pending","target_relative_lock_test":trial.lock_relative,
          "single_cut":trial.single_cut,"combat_redesign":trial.combat_redesign,
          "expected_dodge_distance":trial.expected_dodge_distance,"executable":str(trial.executable),
          "sha256":digest(trial.executable),
          "pck_sha256":{p.name:digest(p) for p in [trial.executable.with_suffix(".pck")] if p.is_file()},
          "release_zip":args.archive.name if args.archive else None,
          "release_zip_sha256":digest(args.archive) if args.archive else None,
          "captured_samples":len(trial.rows),"images":len(list(out.glob("frame-*.jpg"))),
          "pass":bool(ok and not error),"error":error,"markers":trial.markers,"checks":trial.checks})
    print(f"Window input check: {ok and not error}; {error or ''} -> {out}")
    return 0 if ok and not error else 1

if __name__=="__main__":
    sys.exit(main())





