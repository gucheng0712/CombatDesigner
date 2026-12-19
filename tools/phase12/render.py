"""Record three live 1v2 or 1v3 fights, or one class's full Boss run with optional 1v3."""
import argparse
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
ROLES = {"iris": "剑士 · 招架与双挑空", "assassin": "刺客 · 替身与转火", "mage": "战斗法师 · 火与水"}


FINAL = {"squad": "领阵魔像 · 1v3", "boss": "裂钟守卫 · 双阶段 Boss"}
SQUAD = {role: title.split(" · ")[0] + " · 钟庭 1v3" for role, title in ROLES.items()}


def record(engine, role, squad_only=False, boss_only=False):
    parent = ROOT / "build/phase12"
    parent.mkdir(parents=True, exist_ok=True)
    take = Path(tempfile.mkdtemp(prefix="movie.", dir=parent))
    print("Recording in", take, flush=True)
    game = take / "game"
    home = take / "home"
    home.mkdir()
    shutil.copytree(ROOT / "combat-designer", game, ignore=shutil.ignore_patterns(".godot", ".DS_Store"))
    (game / "override.cfg").write_text(
        "[display]\nwindow/size/viewport_width=1920\nwindow/size/viewport_height=1080\n")
    env = dict(os.environ, HOME=str(home), XDG_CONFIG_HOME=str(home), XDG_DATA_HOME=str(home),
               XDG_CACHE_HOME=str(home), APPDATA=str(home), LOCALAPPDATA=str(home))

    def run(name, *options):
        log = take / (name + ".log")
        with log.open("w") as out:
            subprocess.run([engine, "--path", game, *options], env=env, check=True, stdout=out,
                           stderr=subprocess.STDOUT, timeout=600)
        if re.search(r"^(?:SCRIPT ERROR:|ERROR:|FAIL )", log.read_text(), re.M):
            raise RuntimeError(f"See {log}")

    run("import", "--headless", "--editor", "--import")
    script = "final_play" if role or squad_only else "bell_play"
    options = [f"--only={role}"] if role else []
    limit = "9800" if role else "2100"
    if boss_only:
        options.append("--boss-only")
    if squad_only:
        options = ["--squad-only"]
        limit = "14000"  # Three 4500-step encounters, including victory holds and resets.
    run("shoot", "--disable-vsync", "--fixed-fps", "60", "--write-movie", take / "fight.avi", "--quit-after", limit,
        "--script", f"res://tests/phase12/{script}.gd", "--", "--movie", *options, f"--evidence-dir={take}")
    return take


def chapter_plan(log, boss_only=None):
    # Three squad chapters share the same encounter id. Pair starts and
    # settlements by occurrence, retaining the role for each chapter.
    starts = re.findall(r"^START (\w+) (\d+)(?: (\w+))?$", log, re.M)
    ends = re.findall(r"^END (\w+) (\d+) ", log, re.M)
    modes = [mode for mode, _, _ in starts]
    cast = [role for _, _, role in starts]
    if [mode for mode, _ in ends] != modes:
        raise ValueError("Chapter starts and settlements do not match")
    if modes == ["squad"] * len(SQUAD) and cast == list(SQUAD):
        chapters = SQUAD
        title, name = "钟庭 1v3 · 三职业实战", "court-squad"
    elif modes == list(ROLES):
        chapters = ROLES
        title, name = "钟庭 1v2 · 三职业实战", "bell-court"
    elif modes == ["boss"] and cast[0] in ROLES:
        chapters = {"boss": FINAL["boss"]}
        title = ROLES[cast[0]].split(" · ")[0] + " · 裂钟守卫"
        name = cast[0] + "-boss"
    elif modes == list(FINAL) and cast[0] == cast[1] and cast[0] in ROLES:
        chapters = FINAL
        title = ROLES[cast[0]].split(" · ")[0] + " · 领阵与裂钟守卫"
        name = "court-" + cast[0]
    else:
        raise ValueError("Missing encounters or incorrect chapter order")
    # MovieWriter renders the reset pose before the first simulated step.
    first = int(starts[0][1]) - 1
    total = int(re.search(r"^(\d+) frames at 60 FPS", log, re.M)[1]) - first
    cuts = [int(frame) - 1 - first for _, frame, _ in starts] + [total]
    for role, start, stop, (_, duration) in zip(chapters, cuts, cuts[1:], ends):
        if chapters is not ROLES and stop - start != int(duration) + 91:
            raise ValueError(f"Frame count mismatch for {role}, expected {int(duration)+91}, got {stop-start}")
        if stop - start < int(duration) + 88:
            raise ValueError(f"Truncated victory hold for {role}")
    if boss_only:
        if chapters is ROLES or "boss" not in chapters or cast[-1] != boss_only:
            raise ValueError(f"No Boss fight recorded for {boss_only}")
        if chapters is FINAL:
            # Export from the original capture, retaining the reset pose
            # and the entire victory hold. Audio is sampled at 800 samples/frame.
            start = cuts[1]
            first += start
            cuts = [0, total - start]
            chapters = {"boss": FINAL["boss"]}
            title = ROLES[boss_only].split(" · ")[0] + " · 裂钟守卫"
            name = boss_only + "-boss"
    return chapters, title, name, first, cuts


def encode(take, ffmpeg, boss_only=None):
    log = (take / "shoot.log").read_text()
    if "failures=0" not in log or "ERROR" in log or "FAIL " in log:
        raise ValueError("Capture failed scene checks")
    chapters, title, name, first, cuts = chapter_plan(log, boss_only)
    total = cuts[-1]
    meta = take / "chapters.txt"
    with meta.open("w", encoding="utf-8") as out:
        out.write(f";FFMETADATA1\ntitle={title}\n")
        for role, start, stop in zip(chapters, cuts, cuts[1:]):
            out.write(f"[CHAPTER]\nTIMEBASE=1/60\nSTART={start}\nEND={stop}\ntitle={chapters[role]}\n")
    movie = take / f"{name}.mp4"
    # A 60 fps double feature can exceed the repository's per-file limit.
    # Keep the original master locally and constrain the distribution copy.
    params = ["-crf", "18"]
    if chapters is FINAL:
        params = ["-crf", "21", "-maxrate", "7000k", "-bufsize", "14000k"]
    elif chapters is SQUAD:
        params = ["-crf", "19", "-maxrate", "9500k", "-bufsize", "19000k"]
    trim = f"trim=start_frame={first}"
    if chapters is not ROLES:
        # MovieWriter draws one cleared viewport after the trial is freed.
        # Hold the previous victory frame for that tick, keeping audio and chapter times.
        trim += f":end_frame={first+total-1},tpad=stop_mode=clone:stop=1"
    subprocess.run([ffmpeg, "-nostdin", "-v", "error", "-y", "-i", take / "fight.avi", "-i", meta,
                    "-map", "0:v", "-map", "0:a", "-map_metadata", "1", "-map_chapters", "1",
                    "-vf", f"{trim},setpts=PTS-STARTPTS,scale=out_color_matrix=bt709:"
                           "out_range=tv,format=yuv420p,setsar=1",
                    "-af", f"atrim=start_sample={first*800},asetpts=PTS-STARTPTS,volume=-2.5dB,"
                           f"afade=t=out:ss={(total-6)*800}:ns=4800",
                    "-c:v", "libx264", "-preset", "medium" if chapters is ROLES else "veryfast", *params, "-profile:v", "high",
                    "-threads", "6", "-r", "60", "-fps_mode", "cfr", "-colorspace", "bt709",
                    "-color_primaries", "bt709", "-color_trc", "bt709", "-c:a", "aac", "-b:a", "224k",
                    "-movflags", "+faststart", movie], check=True)
    report = subprocess.run([ffmpeg, "-hide_banner", "-xerror", "-nostats", "-i", movie, "-af",
                             "ebur128=peak=true:framelog=verbose", "-f", "null", "-"],
                            check=True, capture_output=True, text=True).stderr
    (take / ("boss-av.log" if boss_only else "av.log")).write_text(report)
    if int(re.search(r"frame=\s*(\d+)", report)[1]) != total or not all(
            s in report for s in ["1920x1080", "60 fps", "48000 Hz, stereo", *chapters.values()]):
        raise ValueError("Unexpected video, audio or chapter data")
    if chapters is not ROLES:
        tail = subprocess.check_output([ffmpeg, "-v", "error", "-sseof", "-0.1", "-i", movie,
                                        "-an", "-vf", "scale=96:54", "-pix_fmt", "gray", "-f", "rawvideo", "-"])
        last = tail[-96*54:]
        if len(last) != 96*54 or max(last) - min(last) < 30:
            raise ValueError("Missing victory image at the end of the recording")
    print(movie, total, "frames. Chapter starts in seconds", [round(c/60, 3) for c in cuts[:-1]])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--godot", type=Path, help="Godot editor binary")
    source.add_argument("--take", type=Path, help="Existing directory containing shoot.log and fight.avi")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--role", choices=ROLES, help="Record this class in both complete encounters")
    mode.add_argument("--boss-only", choices=ROLES, help="Record one complete two-phase Boss fight")
    mode.add_argument("--squad-only", action="store_true", help="Record all three classes in 1v3 only")
    parser.add_argument("--ffmpeg", default="ffmpeg")
    args = parser.parse_args()
    take = args.take or record(args.godot.resolve(), args.role or args.boss_only,
                               args.squad_only, bool(args.boss_only))
    encode(take, args.ffmpeg, args.boss_only)
