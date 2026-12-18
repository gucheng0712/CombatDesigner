"""Compare live trial events to MovieWriter evidence, step by step."""
import argparse
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
EVIDENCE = ROOT / "docs/godot/evidence/phase12"
ROLES = ("iris", "assassin", "mage")


def compare(reference, candidate):
    original = json.loads(reference.read_text())
    replay = json.loads(candidate.read_text())
    # Axis rows are change events. Different rendering backends may produce
    # an extra subpixel change even while the same direction is held.
    def steps(data):
        rows = data.pop("inputs")
        samples = {r[0]: r[1:] for r in rows}
        if len(samples) != len(rows) or not all(1 <= i <= data["steps"] for i in samples):
            raise ValueError(f"{reference.name}: invalid input timestamps")
        x, z, held = 0., 0., False
        for step in range(1, data["steps"] + 1):
            tap, x, z, held, cycle = samples.get(step, ("", x, z, held, 0))
            yield (tap, held, cycle), (x, z)

    if original["steps"] != replay["steps"]:
        raise ValueError(f"{reference.name}: settlement changed")
    maximum = 0.
    for i, (a, b) in enumerate(zip(steps(original), steps(replay)), 1):
        error = max(abs(x - y) for x, y in zip(a[1], b[1]))
        if a[0] != b[0] or error > 1e-6:
            raise ValueError(f"{reference.name}: input mismatch at W{i}: {a} / {b}")
        maximum = max(error, maximum)
    if original != replay:
        keys = [k for k in set(original) | set(replay) if original.get(k) != replay.get(k)]
        raise ValueError(f"{reference.name}: changed fields {keys}")
    return maximum


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="--evidence-dir from bell_play and final_play")
    parser.add_argument("--squad-only", action="store_true", help="Compare just the three 1v3 runs")
    parser.add_argument("--squad-baseline", choices=("08abc", "08de", "08f"), default="08f",
                        help="Select the 1v3 reference recording (default: 08f)")
    args = parser.parse_args()
    for role in ROLES:
        first = role + ".json"
        if not args.squad_only and (EVIDENCE / first).read_bytes() != (args.directory / first).read_bytes():
            raise ValueError(f"1v2 replay diverged for {role}")
        for chapter in (("squad",) if args.squad_only else ("squad", "boss")):
            name = f"{role}-{chapter}.json"
            # The original two-chapter recordings retain their own logs.
            baseline = EVIDENCE / args.squad_baseline if chapter == "squad" else EVIDENCE
            error = compare(baseline / name, args.directory / name)
            print(name, "OK", f"max axis delta {error:.2g}")


if __name__ == "__main__":
    main()
