"""Replay one source tree and its explicitly paired Windows archive. No system input."""
import argparse, hashlib, json, os, platform, subprocess, sys, traceback, zipfile
from pathlib import Path

def sha(data):
    return hashlib.sha256(data if isinstance(data, bytes) else data.read_bytes()).hexdigest().upper()

def save(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2)+"\n",encoding="utf8")

def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("group", choices=["windows","rules","ground","compare","rhythm","editor","legacy"])
    for name in ("source", "archive", "output"):
        parser.add_argument("--"+name,type=Path,required=True)
    parser.add_argument("--reference",type=Path)
    parser.add_argument("--worker")
    a=parser.parse_args()
    src,pack,out = (x.resolve() for x in (a.source,a.archive,a.output))
    out.mkdir(parents=True,exist_ok=True)
    tools = src / "tools"
    sys.path[:0]=[str(tools / "phase6"),str(tools / "phase5"),str(tools)]
    import release as r
    engine = r.rhythm.ENGINE
    if a.group in ("ground","windows","legacy"):
        if not a.worker:
            raise SystemExit(r.run_isolated())
        r.require_private_desktop(a.worker)
    user = out.parent / ("profile-"+out.name+"-"+a.group)
    for name in ("APPDATA","LOCALAPPDATA"):
        p=user/name
        p.mkdir(exist_ok=True,parents=True)
        os.environ[name]=str(p)
    info=dict(archive_sha256=sha(pack),pck=sha(zipfile.ZipFile(pack).read("CombatDesigner.pck")),
              source=str(src),engine=sha(engine),platform=platform.platform(),commands=[sys.argv],
              drivers={str(x.relative_to(src)):sha(x) for x in tools.rglob("*") if x.suffix in (".gd",".py")},
              passed=False)
    log=out/(a.group+".log")
    failures=[]
    def run(*args):
        cmd=list(map(str,args))
        info["commands"].append(cmd)
        with log.open("ab") as stream:
            stream.write((subprocess.list2cmdline(cmd)+"\n").encode())
            stream.flush()
            ret = subprocess.run(cmd,cwd=src,stdout=stream,stderr=subprocess.STDOUT)
        if ret.returncode:
            failures.append(cmd)
    def py(driver,*opts):
        run(sys.executable,"-B",tools/driver,*opts)
    def test(path,name,prefix="--evidence-dir="):
        dest=out/"rules"/name
        dest.mkdir(parents=True,exist_ok=True)
        run(engine,"--headless","--path",src/"combat-designer","--script",path,"--",prefix+dest.as_posix())
    try:
        if a.group=="ground":
            r.replay(out/"ground",pack)
        if a.group=="windows":
            for folder,extra in [("playable",[]),("chains",["--chains","--assist"]),("monitor",[]),("scenes",["--new-scenes"])]:
                py("phase6/monitor.py" if folder=="monitor" else "phase5/verify_isolated_window.py","--archive",pack,"--output",out/folder,*extra)
        if a.group=="rules":
            test("res://tests/phase1/run_rules.gd","phase1")
            test("res://tests/phase4/run_graph_rules.gd","phase4")
            test("res://tests/phase5/motion/run.gd","motion","--out=")
            test(tools/"phase5/verify_pose_bindings.gd","poses","")
            for module,folder in [("phase6/reuse","reuse"),("phase6/air_delivery","air"),("phase5/verify_free_air_pack","free-air")]:
                py(module+".py","--archive",pack,"--output",out/folder)
        if a.group=="legacy":
            for n,opts in [("forms",["--forms"]),("timeline",[]),("navigation",["--navigation"]),("charge",["--author"]),("graph",[])]:
                module="phase3/verify_editor.py" if n in ("forms","timeline") else "phase4/verify_graph_editor.py"
                py(module,"--output",out/n,*opts)
        if a.group=="editor":
            py("phase6/editor_variables.py","--screens","--output",out/"editor")
        if a.group=="rhythm":
            rows,metadata=r.rhythm.run(engine,pack,out/"rhythm",[])
            info.update(metadata=metadata,wins=sum(map(r.rhythm.matches,rows)))
            assert len(rows)==116 and info["wins"]==114 and not any(x["faults"] or x.get("trace_truncated") for x in rows)
        if a.group=="compare":
            r.windows.compare(a.reference.resolve(),out/"ground",pack,out/"comparison.json")
        if failures:
            raise RuntimeError(failures)
        (out/(a.group+"-error.log")).unlink(missing_ok=True)
        info["passed"]=True
    except BaseException:
        (out/(a.group+"-error.log")).write_text(traceback.format_exc(),encoding="utf8")
        raise
    finally:
        save(out/(a.group+"-run.json"),info)

if __name__=="__main__":
    main()

