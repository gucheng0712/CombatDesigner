"""Alternate release packs. Same VM, driver and actor placements; one sample per step."""
from pathlib import Path
import json,sys,subprocess,gzip,tempfile,zipfile,math,statistics
from replay import sha,save
engine=Path("D:/GitRepo/ProjectSNG/GD-SNG/bin/godot.windows.editor.x86_64.console.exe")
driver=Path(__file__).with_name("profile.gd").resolve()
def dist(values):
    values.sort()
    return dict(median=statistics.median(values),p95=values[math.ceil(.95*len(values))-1],max=values[-1])

def measure(old,new,out):
    out.mkdir(parents=True,exist_ok=True)
    results=dict(baseline=sha(old),candidate=sha(new),driver=sha(driver),engine=sha(engine),groups={},calls=[],warmup=60)
    with tempfile.TemporaryDirectory(prefix="cd-timing-") as tmp:
        folder=Path(tmp)
        packs=[zipfile.ZipFile(z).extract("CombatDesigner.pck",folder/name) for z,name in [(old,"old"),(new,"new")]]
        def run(n,kind,i):
            tag=kind+str(i)
            path=folder/(tag+".jsonl")
            cmd=[str(engine),"--headless","--main-pack",packs[int(kind!="old")],"--script",str(driver),"--quit-after","80","--",path.as_posix(),str(n),str(i)]
            results["calls"].append(cmd)
            proc=subprocess.run(cmd,cwd=tmp,capture_output=True,timeout=50)
            if proc.returncode or b"ERROR:" in proc.stdout+proc.stderr: raise RuntimeError((proc.stdout+proc.stderr)[:1600])
            raw=path.read_bytes()
            (out/(tag+".jsonl.gz")).write_bytes(gzip.compress(raw,mtime=0))
            rows=[json.loads(row) for row in raw.splitlines()]
            extra=json.loads(Path(str(path)+".json").read_bytes())
            assert len(rows)==4800
            if n==4:
                assert extra["warnings"] and all(w["step"]==1261 and w["region"] and w["to"]==1 for w in extra["warnings"])
                assert any(w["from"]==0 for w in extra["warnings"])
            samples=[]
            for mode in range(4):
                group=[r for r in rows if r["mode"]==mode]
                assert len(group)==1200
                for j,r in enumerate(group):
                    assert r["hp"]==[10000-(61+j+3)//4]*(min(n,3)-1) and r["faults"]==0, r
                    assert r["areas"]==(2 if n==4 else 1) and r["contacts"]==(8 if n==4 else n-1),r
                samples.append({k:dist([r[k] for r in group]) for k in group[0] if k.endswith("_us") or k in ("candidates","queries","contacts","actors","areas")})
            results["groups"][tag]=dict(samples=samples,**extra)
        def pair(first):
            for i in range(first,first+3):
                for side in (["old","new"] if i%2==0 else ["new","old"]): run(2,side,i)
        def slower(first):
            def values(key,m):
                return [results["groups"][key+str(i)]["samples"][m]["step_us"]["p95"] for i in range(first,first+3)]
            return [m for m in range(4) if min(values("new",m))>max(values("old",m))]
        pair(0)
        results["slower"]=slower(0)
        if results["slower"]:
            pair(3)
            results["repeat_slower"]=slower(3)
        for i in range(3):
            run(3,"trio",i)
            run(4,"stress",i)
    results.update(passed=True,samples=len(results["groups"])*4800)
    save(out/"summary.json",results)
    print(results["samples"],results["slower"],results.get("repeat_slower"))

if __name__=="__main__": measure(*(Path(x).resolve() for x in sys.argv[1:]))
