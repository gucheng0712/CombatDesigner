"""Cold-import the saved project into an isolated directory and export the playable phase five build."""
import argparse
from pathlib import Path
import sys

TOOLS = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(TOOLS))
from export_phase3_variants import SOURCE, export

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--engine-bin", type=Path, default=Path("D:/GitRepo/ProjectSNG/GD-SNG/bin"))
    parser.add_argument("--output", type=Path, default=TOOLS.parent/"docs/godot/evidence/phase5")
    args = parser.parse_args()
    action = Path("samples/phase5/air/fighter.tres")
    export("candidate", args.engine_bin.resolve(), args.output.resolve(), phase=5, action=action, resource=SOURCE/action)
