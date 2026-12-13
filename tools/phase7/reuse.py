"""Save, package and re-open a clean host without any samples or project tests."""
from pathlib import Path
import os, shutil, subprocess, sys, tempfile, json, zipfile
from replay import sha, save
here=Path(__file__).resolve().parent
engine=Path("D:/GitRepo/ProjectSNG/GD-SNG/bin/godot.windows.editor.x86_64.console.exe")
def verify(out):
    out.mkdir(exist_ok=True,parents=True)
    with tempfile.TemporaryDirectory(prefix="independent-host-") as folder:
        base=Path(folder)
        src=base/"author"
        plugin=Path("addons/combat_designer")
        shutil.copytree(here.parents[1]/"combat-designer"/plugin,src/plugin)
        shutil.copyfile(here/"workshop.gd",src/"demo.gd")
        (src/"project.godot").write_text('config_version=5\n[application]\nconfig/name="Multi target workshop"\nrun/main_scene="res://demo.tscn"\n[editor_plugins]\nenabled=PackedStringArray("res://addons/combat_designer/editor/plugin.cfg")\n',encoding="utf8")
        (src/"demo.tscn").write_text('[gd_scene format=3]\n[ext_resource type="Script" path="res://demo.gd" id="demo"]\n[node name="Test" type="Node3D"]\nscript = ExtResource("demo")\n',encoding="utf8")
        (src/"README.md").write_text("使用 GD-SNG 导入 project.godot 并运行，查看两人受击和向西跟随的结果。打开 demonstration.tres，进入连招图的实战记录页，载入最近战报，筛选 seek 和 pulse。\n",encoding="utf8")
        package=out/"CombatDesigner-multi-workshop.zip"
        for label in ("first","cold"):
            if label=="cold":
                src=base/"imported"
                with zipfile.ZipFile(package) as z: z.extractall(src)
            for step,args in [("import",["--import"]),("run",["--quit-after","60","--",(out/(label+".json")).as_posix()])]:
                name=out/(label+"-"+step+".log")
                env=dict(os.environ,APPDATA=str(base/(label+"-user")))
                with name.open("wb") as stream:
                    proc=subprocess.run([str(engine),"--headless","--path",str(src),*args],stdout=stream,stderr=subprocess.STDOUT,env=env,timeout=90)
                if proc.returncode or b"ERROR:" in name.read_bytes(): raise RuntimeError(name)
            if label=="first":
                with zipfile.ZipFile(package,"w",zipfile.ZIP_DEFLATED) as z:
                    for f in src.rglob("*"):
                        if f.is_file() and ".godot" not in f.parts: z.write(f,f.relative_to(src))
        x,y=[json.loads((out/(key+".json")).read_bytes()) for key in ["first","cold"]]
        assert x["passed"] and x["created"] and not y["created"] and y["passed"] and x["trace"]==y["trace"]
        save(out/"verification.json",dict(passed=True,trace_equal=True,archive=sha(package)))
if __name__=="__main__": verify(Path(sys.argv[1]).resolve())
