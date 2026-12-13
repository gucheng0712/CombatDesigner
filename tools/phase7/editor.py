"""Isolated editor and real 3D trials before, after and after restoring one checkbox."""
import sys, subprocess, gzip, json, os, tempfile, traceback, shutil
from pathlib import Path
from replay import save
here=Path(__file__).resolve().parent
sys.path.insert(0,str(here.parent/"phase5"))
from verify_isolated_window import require_private_desktop,run_isolated
engine=Path("D:/GitRepo/ProjectSNG/GD-SNG/bin/godot.windows.editor.x86_64.console.exe")
def main(live,out):
    for key in ["soft","strict","sweep","interrupt"]:
        shutil.copyfile(live/(key+".json"),out/(key+".json"))
    (out/"legacy.json").write_bytes(gzip.decompress((live.parent/"base/ground/routes/far_special-trace.json.gz").read_bytes()))
    with tempfile.TemporaryDirectory(prefix="multi-editor-") as tmp:
        root=Path(tmp)
        src=root/"project"
        shutil.copytree(here.parents[1]/"combat-designer",src,ignore=shutil.ignore_patterns(".godot"))
        driver=src/"addons/acceptance"
        driver.mkdir()
        shutil.copyfile(here/"editor.gd",driver/"driver.gd")
        (driver/"plugin.cfg").write_text('[plugin]\nname="Acceptance"\ndescription=""\nauthor=""\nversion="1"\nscript="driver.gd"\n',encoding="utf8")
        cfg=src/"project.godot"
        cfg.write_text(cfg.read_text(encoding="utf8").replace('editor/plugin.cfg"','editor/plugin.cfg", "res://addons/acceptance/plugin.cfg"'),encoding="utf8")
        env=dict(os.environ,APPDATA=str(root/"user"),LOCALAPPDATA=str(root/"user"),P7_OUT=out.as_posix())
        def run(name,*args):
            cmd=[str(engine),"--path",str(src),*map(str,args)]
            with (out/(name+".log")).open("wb") as f:
                result=subprocess.run(cmd,env=env,stdout=f,stderr=subprocess.STDOUT,timeout=100)
            if result.returncode or b"ERROR:" in (out/(name+".log")).read_bytes(): raise RuntimeError((name,result.returncode))
        run("import","--headless","--import")
        def edit(mode):
            env["P7_MODE"]=mode
            run(mode,"--single-window","--resolution","1480x900","--editor","--max-fps","30","--quit-after","5000")
            env.pop("P7_MODE")
            assert json.loads((out/(mode+".json")).read_bytes())["passed"]
        def trial(name,expected):
            movie=root/"run.avi"
            run(name,"--resolution","1152x648","--fixed-fps","60","--write-movie",movie,"--quit-after","250","--script",here/"change.gd","--",(out/(name+".json")).as_posix())
            subprocess.run(["ffmpeg","-loglevel","error","-y","-i",str(movie),"-an","-pix_fmt","yuv420p","-c:v","libx264",str(out/(name+".mp4"))],check=True)
            data=json.loads((out/(name+".json")).read_bytes())
            assert [data["cases"][key]["selected"] for key in ("","a","b")]==[expected,"","b"]
            return data["revision"]
        edit("locate")
        rev=trial("before","b")
        edit("edit")
        shutil.copyfile(src/"samples/phase7/multi_graph.tres",out/"disabled.tres")
        assert trial("after","")!=rev
        edit("restore")
        assert trial("restored","b")==rev
        save(out/"verification.json",dict(passed=True,initial_revision=rev))
if __name__=="__main__":
    if "--worker" not in sys.argv: raise SystemExit(run_isolated())
    require_private_desktop(sys.argv[-1])
    target=Path(sys.argv[2]).resolve()
    target.mkdir(parents=True,exist_ok=True)
    try: main(Path(sys.argv[1]).resolve(),target)
    except BaseException:
        (target/"error.log").write_text(traceback.format_exc(),encoding="utf8")
        raise
