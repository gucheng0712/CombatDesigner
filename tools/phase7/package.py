"""Stage a clean copy and export one playable build."""
from pathlib import Path
import sys
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from export_phase3_variants import export, SOURCE
from verify_phase3_regression import packed_files
from replay import save
engine = Path("D:/GitRepo/ProjectSNG/GD-SNG/bin")
dest = Path(sys.argv[1]).resolve()
graph = Path("samples/phase7/multi_graph.tres")
export("candidate",engine,dest,phase=7,action=graph,resource=SOURCE/graph)
folder=dest/"candidate/windows"
report=packed_files(folder/"CombatDesigner-phase7-win64.zip",
        required=("samples/phase7/multi_lab.tscn","samples/phase7/multi_graph.tres","samples/phase7/launcher.tres",
                  "samples/phase7/sweep.tres","samples/phase5/free_air/free_air.tscn","samples/phase2/arena.tscn"),
        exclude=("tests/phase1/","tests/phase4/","tests/phase5/motion/","addons/combat_designer/editor/","tools/phase7/"))
save(folder/"packed.json",report)
assert report["passed"]
