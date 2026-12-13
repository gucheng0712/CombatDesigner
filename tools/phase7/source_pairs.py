"""Compare source executions with their matching archive, retaining full field differences."""
import os, sys, tempfile, subprocess, gzip, json, traceback
from pathlib import Path
from replay import save, sha
sys.path[:0]=[str(Path(__file__).resolve().parents[1]/"phase5"),str(Path(__file__).resolve().parents[1])]
from verify_isolated_window import require_private_desktop,run_isolated
from verify_phase2_windows import SUITES
from verify_phase3_regression import REPORTS,load,first_diff
engine=Path("D:/GitRepo/ProjectSNG/GD-SNG/bin/godot.windows.editor.x86_64.console.exe")

def run(src,packed,out):
    out.mkdir(exist_ok=True,parents=True)
    commands=[]
    with tempfile.TemporaryDirectory(prefix="paired-source-") as tmp:
        profile=Path(tmp)/"profile"
        env=dict(os.environ,APPDATA=str(profile),LOCALAPPDATA=str(profile))
        def execute(key,opts,*user):
            log=out/(key+".log")
            cmd=[str(engine),"--path",str(src/"combat-designer"),"--fixed-fps","60",*opts,"--",*user]
            commands.append(cmd)
            with log.open("wb") as f:
                result=subprocess.run(cmd,cwd=tmp,env=env,timeout=120,stdout=f,stderr=subprocess.STDOUT)
            if result.returncode or b"ERROR:" in log.read_bytes(): raise RuntimeError(key)
        for scene,flag,folder,report in SUITES.values():
            dest=out/folder
            dest.mkdir(parents=True,exist_ok=True)
            execute(scene,["--headless"],"--phase2-check="+scene,flag+dest.as_posix())
        art=out/"presentation"
        art.mkdir(exist_ok=True)
        for scene,flag in [("camera","--arena-capture="+art.as_posix()),("profile","--arena-profile="+(art/"profile.json").as_posix())]:
            execute(scene,["--resolution","1152x648"],flag)
        motion=out/"motion"
        motion.mkdir(exist_ok=True)
        execute("motion",["--resolution","1152x648","--write-movie",str(Path(tmp)/"motion.avi")],"--phase2-check=motion","--motion-out="+motion.as_posix())
        steps=motion/"pose-steps.jsonl"
        (motion/"pose-steps.jsonl.gz").write_bytes(gzip.compress(steps.read_bytes(),mtime=0))
        execute("routes",["--headless","--quit-after","900"],"--phase2-check=graph-routes","--evidence-dir="+(out/"routes").as_posix())
        for key in ("air","mixed","poses","motion"):
            folder=out/"anim"/key
            folder.mkdir(exist_ok=True,parents=True)
            options=["--phase2-check=air-combo","--evidence-dir="+folder.as_posix()]
            if key=="mixed": options.append("--air-mixed")
            if key=="poses": options=["--phase2-check=pose-regions","--pose-output="+folder.as_posix()]
            if key=="motion": options=["--phase2-check=motion-lab","--motion-report="+(folder/"steps.json").as_posix()]
            execute("anim_"+key,["--headless","--quit-after","100" if key=="motion" else "6000"],*options)
    compare(src,packed,out,commands)


def compare(src,packed,out,commands):
    raw={}
    diffs={}
    for name,tol in REPORTS.items():
        source=load(out/name)
        release=load(packed/"ground"/name)
        raw[name]=first_diff(source,release,tol)
        a,b=source,release
        if name=="collision/collision.json":
            a,b=a["configuration"],b["configuration"]
        if "editor_build" in a:
            assert a["editor_build"] is True and b["editor_build"] is False
            a["editor_build"]=False
        diffs[name]=first_diff(source,release,tol)

    def pair(folder,base):
        for path in base.glob("*.json.gz"):
            release=json.loads(gzip.decompress(path.read_bytes()))
            source=load(folder/path.stem)
            name=folder.name+"/"+path.name
            tol=0 if "-trace." in name else .001
            raw[name]=first_diff(release,source,tol)
            if name.startswith("routes/") and "-trace." in name:
                assert Path(source["project_path"])==src/"combat-designer" and release["project_path"]==""
                source["project_path"]=""
            diffs[name]=first_diff(release,source,tol)

    pair(out/"routes",packed/"ground/routes")
    for key in ("air","mixed","poses","motion"):
        folder=out/"anim"/key
        base=packed/"scenes"/key
        pair(folder,base)
        result={"poses":"results.json","motion":"steps.json"}.get(key,"air-results.json")
        diffs[key+"/"+result]=first_diff(load(base/result),load(folder/result),0)
        raw[key+"/"+result]=diffs[key+"/"+result]
    verified=not any(diffs.values()) and len(diffs)==99
    save(out/"verification.json",dict(passed=verified,diffs=diffs,raw_differences={k:v for k,v in raw.items() if v},
            commands=commands,archive=load(packed/"ground-run.json")["archive_sha256"],
            runtime=sha(src/"combat-designer/addons/combat_designer/world.gd")))
    if not verified:
        raise RuntimeError(str(out))


if __name__=="__main__":
    if "--worker" not in sys.argv: raise SystemExit(run_isolated())
    require_private_desktop(sys.argv[-1])
    root=Path(sys.argv[3]).resolve()
    for name,path in zip(("base","final"),sys.argv[1:3]):
        dest=root/"pairs"/name
        try: run(Path(path).resolve(),root/name,dest)
        except Exception:
            (dest/"error.log").write_text(traceback.format_exc(),encoding="utf8")
            raise
