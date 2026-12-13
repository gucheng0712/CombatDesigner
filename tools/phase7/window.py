"""Send ordered keyboard and mouse messages only to the exported game's private HWND."""
import json, os, sys, tempfile, time, traceback, subprocess, shutil, gzip
from pathlib import Path
from replay import sha,save
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"phase5"))
from verify_isolated_window import Isolated, SCAN, run_isolated,require_private_desktop
from verify_phase2_windows import extract_release
SCAN.update(f1=0x3b,g=0x22,f8=0x42,f6=0x40,f7=0x41,f2=0x3c,m=0x32,n=0x31,f3=0x3d,x=0x2d,t=0x14,c=0x2e)
def run(pack,dest):
    with tempfile.TemporaryDirectory(prefix="trio-") as tmp:
        root=Path(tmp)
        os.environ["APPDATA"]=str(root/"user")
        data=root/"play"
        data.mkdir()
        exe,_=extract_release(pack,root/"release")
        game=Isolated(exe,data,None)
        raw=data/"multi.jsonl"
        lines=[]
        def wait(test,limit=18):
            end=time.monotonic()+limit
            while time.monotonic()<end:
                if raw.exists():
                    if not hasattr(wait,"stream"): wait.stream=raw.open("rb")
                    pos=wait.stream.tell()
                    line=wait.stream.readline()
                    if line.endswith(b"\n"):
                        r=json.loads(line)
                        lines.append(r)
                        if test(r): return r
                        continue
                    wait.stream.seek(pos)
                time.sleep(.003)
            raise RuntimeError(("timeout",len(lines),lines[-1]["report"]["actors"]["player"] if lines else "no lab"))
        def later(n):
            for _ in range(n): wait(lambda _:True)
        def preset(i):
            game.tap("tab")
            wait(lambda r:r["preset"]==i)
            later(3)
        def aim(id="a"):
            game.pointer(*lines[-1]["pixels"][id])
        def click(target="a"):
            aim(target)
            game._post(0x201,1,game.xy)
            game._post(0x202,0,game.xy)
        def at(node,frame):
            return wait(lambda r:r["report"]["actors"]["player"]["behavior"]==node and r["report"]["actors"]["player"]["frame"]>=frame)
        def trace(key):
            game.tap("f8")
            wait(lambda r:r["saved"]>r["report"]["step"])
            p=next((root/"user").rglob("combat_designer_graph_trace.json"))
            shutil.copyfile(p,dest/(key+".json"))
        def shot(key):
            game.screenshot(dest/(key+".png"))
        def demo():
            game.tap("f1")
            wait(lambda r:r["fallback_demo"])
            later(4)
        def air_chain(name, target):
            click(target)
            at("launcher",20)
            game.tap("e")
            assert at("pursuit",9)["chosen"]==target
            click(target)
            at("air_first",15)
            click(target)
            at("air_second",15)
            click(target)
            at("air_third",11)
            game.tap("space")
            row=at("enemy_step",1)
            assert row["chosen"]==target and row["counts"][target]==4
            shot(name)
            trace(name)
        try:
            game.start()
            game.tap("g")
            wait(lambda r:r["preset"]==0)
            later(6)
            shot("intro")
            aim()
            game._post(0x201,1,game.xy)
            at("sweep",6)
            game._post(0x202,0,game.xy)
            at("sweep",14)
            shot("guard")
            at("sweep",18)
            game.tap("e")
            at("special",1)
            shot("sweep")
            trace("sweep")
            wait(lambda r:r["report"]["actors"]["a"]["behavior"]=="stagger")
            later(9)
            shot("stagger")
            later(12)
            trace("finisher")
            wait(lambda r:r["report"]["actors"]["a"]["behavior"]=="idle")
            later(7)
            shot("recovered")
            preset(1)
            air_chain("pursue_a","a")
            game.tap("r")
            wait(lambda r:r["report"]["step"]<10)
            later(4)
            air_chain("pursue_b","b")
            demo()
            for mode in ("soft","strict","cycle"):
                if mode!="soft":
                    prev=lines[-1]["report"]["step"]
                    game.tap("r")
                    wait(lambda r:r["report"]["step"]<prev)
                    later(4)
                    aim()
                    game.tap("q")
                    wait(lambda r:r["lock"]=="a")
                click()
                at("launcher",23)
                if mode=="cycle":
                    game._post(0x20a,120<<16,game.xy)
                    wait(lambda r:r["lock"]=="b")
                game.tap("e")
                if mode=="strict": wait(lambda r:r["reason"]=="target_grounded")
                else: at("pursuit",1)
                shot(mode)
                trace(mode)
            preset(2)
            air_chain("stay_a","a")
            demo()
            click()
            at("launcher",19)
            game.tap("e")
            at("pursuit",10)
            click()
            at("air_first",15)
            click()
            at("air_second",15)
            click()
            at("air_third",18)
            game.tap("space")
            at("enemy_step",1)
            game.tap("m")
            later(3)
            shot("step")
            trace("step")
            game.tap("n")
            game.tap("m")
            game.tap("f6")
            later_pause=len(lines)
            time.sleep(.23)
            shot("pause")
            game.tap("f2")
            game.tap("f7")
            time.sleep(.15)
            game.tap("f6")
            later(6)
            preset(3)
            air_chain("air_four","a")
            for i in range(4,10): preset(i)
            later(19)
            shot("interrupt")
            trace("interrupt")
            game.tap("g")
            time.sleep(.5)
            shot("return")
        finally:
            game.close()
            if hasattr(wait,"stream"): wait.stream.close()
            if raw.exists(): (dest/"multi.jsonl.gz").write_bytes(gzip.compress(raw.read_bytes(),mtime=0))
            for log in data.glob("*.log"): shutil.copyfile(log,dest/log.name)
        subprocess.run(["ffmpeg","-y","-loglevel","error","-framerate","60","-i",str(game.frames/"run%08d.png"),
                "-an","-c:v","libx264","-pix_fmt","yuv420p","-movflags","+faststart",str(dest/"trial.mp4")],check=True)
        records={k:json.loads((dest/(k+".json")).read_bytes()) for k in ("sweep","finisher","soft","strict","cycle","step","interrupt","pursue_a","pursue_b","stay_a","air_four")}
        checks={"sweep":records["sweep"]["states"]["actors"]["a"]["health"]==92 and records["sweep"]["states"]["actors"]["b"]["health"]==100,
                "sweep_pair":[e["action"] for e in records["sweep"]["commands"][:2]]==["sweep+","sweep-"],
                "stagger":records["finisher"]["states"]["actors"]["a"]["health"]==72 and records["finisher"]["states"]["actors"]["a"]["behavior"]=="stagger",
                "guard":records["sweep"]["states"]["actors"]["b"]["stamina"]==97 and records["finisher"]["states"]["actors"]["b"]["health"]==100,
                "chase":all(any(x["phase"]=="commit" and x["rule"]=="chase" and x["motion_target"]=="b" for x in records[k]["records"]) for k in ("soft","cycle")),
                "blocked":records["strict"]["states"]["actors"]["player"]["stamina"]==100,
                "step":records["step"]["states"]["actors"]["player"]["stamina"]==80,
                "forced":any(x["reason"]=="forced_hit" for x in records["interrupt"]["records"]),
                "practice":all(not records[k]["fallback_demo"] and records[k]["counts"][target]==4
                    and records[k]["states"]["actors"]["player"]["stamina"]==80
                    for k,target in [("pursue_a","a"),("pursue_b","b"),("stay_a","a"),("air_four","a")]),
                "demo":all(records[k]["fallback_demo"] for k in ("soft","strict","cycle","step")),
                "trace":not any(x["truncated"] for x in records.values()),"coverage":all(not x["faults"] for x in lines),
                "process":game.process.returncode==0 and b"ERROR:" not in (data/"godot.log").read_bytes()}
        save(dest/"verification.json",dict(archive=sha(pack),inputs=game.method,steps=len(lines),checks=checks,passed=all(checks.values())))
        assert all(checks.values()),checks

if __name__=="__main__":
    if "--worker" not in sys.argv: raise SystemExit(run_isolated())
    require_private_desktop(sys.argv[-1])
    output=Path(sys.argv[2]).resolve()
    output.mkdir(parents=True,exist_ok=True)
    try: run(Path(sys.argv[1]).resolve(),output)
    except BaseException:
        (output/"error.log").write_text(traceback.format_exc(),encoding="utf8")
        raise
