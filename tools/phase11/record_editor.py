"""Run the two native Godot authoring replays in a fresh disposable macOS project."""
from pathlib import Path
import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile

here = Path(__file__).resolve().parent
root = here.parent.parent
parser = argparse.ArgumentParser()
parser.add_argument("--godot", required=True, type=Path)
parser.add_argument("--ffmpeg", default="ffmpeg")
parser.add_argument("--output", default=root / "build/phase11", type=Path)
parser.add_argument("--check-only", action="store_true", help="Verify both workspaces without encoding videos")
args = parser.parse_args()
args.output.mkdir(parents=True, exist_ok=True)
work = Path(tempfile.mkdtemp(prefix="authoring-", dir=args.output)).resolve()
game = work / "project"
home = work / "home"
home.mkdir()
shutil.copytree(root / "combat-designer", game, ignore=shutil.ignore_patterns(".godot", ".DS_Store"))
editor = game / "addons/combat_designer/editor"
print("Project copy", game, flush=True)


def run(label, flags, checks):
    cmd = [str(args.godot.resolve()), "--path", str(game), "--editor", *flags]
    log = work / (label + ".log")
    env = dict(os.environ, HOME=str(home), mode=label, b=str(work))
    with log.open("w") as stream:
        subprocess.run(cmd, env=env, check=True, stdout=stream, stderr=subprocess.STDOUT, timeout=420)
    lines = log.read_text()
    for line in lines.splitlines():
        if line.startswith(("ui>", "CAP completed", "ERR", "SCRIPT ERROR")):
            print(line, flush=True)
    if any(token not in lines for token in checks) or re.search(r"^(?:SCRIPT )?ERR", lines, re.MULTILINE):
        raise SystemExit(f"Inspect the editor run at {log}")


run("import", ["--headless", "--import"], [])
prefs = next((home / "Library/Application Support/Godot").glob("editor_settings-*.tres"))
settings = prefs.read_text()
settings = re.sub(r"(?m)^interface/editor/appearance/display_scale = .*", "interface/editor/appearance/display_scale = 3", settings)
prefs.write_text(settings)
# This local Godot build omits tool translations. Use the plugin's existing
# Chinese strings in this copy regardless of host language.
lang = editor / "timeline_i18n.gd"
lang.write_text(lang.read_text().replace('return locale.to_lower().begins_with("zh")', 'return true'))
plugin = editor / "timeline_plugin.gd"
key = "workspace.behavior_saved.connect(_sync_graph)"
script = plugin.read_text().replace(key, key + '\n\tcall_deferred("_capture")')
plugin.write_text(script + (here / "editor_capture.gd.inc").read_text())
for which, checks in [
    ("tl", ["timeline reload identical true", "CAP completed timeline"]),
    ("graph", ["graph reload identical true", "issues=0", "ui>return res://samples/freestyle/actions/mage/flare.tres"]),
]:
    run(("dry-" if args.check_only else "") + which,
        ["--resolution", "1200x830", "--quit-after", "6000"], checks + ["DONE"])
if args.check_only:
    sys.exit(0)
subprocess.run([sys.executable, str(here / "encode_editor.py"), str(work / "ui"),
                str(args.output), "--ffmpeg", args.ffmpeg], check=True)
