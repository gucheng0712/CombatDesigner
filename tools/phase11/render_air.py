"""Render the uninterrupted U duel, aerial close-ups and two real endings."""
import argparse
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument("movie", type=Path, help="1080p60 mage_air_duel.gd MovieWriter AVI")
parser.add_argument("clean", type=Path, help="U duel with --clean")
parser.add_argument("fire", type=Path, help="alternate inputs with --manual --fire --clean")
parser.add_argument("video", type=Path)
parser.add_argument("--ffmpeg", default="ffmpeg")
parser.add_argument("--font", default="/System/Library/Fonts/Hiragino Sans GB.ttc")
parser.add_argument("--start", type=int, default=4, help="START in the capture log")
args = parser.parse_args()

cmd = [args.ffmpeg, "-v", "error", "-y", "-filter_complex_threads", "4"]
filters = []
segments = []
base = "setpts=PTS-STARTPTS,scale=out_color_matrix=bt709:out_range=tv,format=yuv420p,setsar=1"


def source(movie, first, count):
    index = cmd.count("-i")
    cmd.extend(["-threads", "2", "-ss", f"{(first + args.start) / 60:.8f}",
                "-t", f"{(count + 3) / 60:.8f}", "-i", str(movie)])
    return index


def text(title, x, y, size, color="f8f4e9"):
    return (f",drawtext=fontfile='{args.font}':text='{title}':x={x}:y={y}"
            f":fontsize={size}:fontcolor=0x{color}")


def segment(video, sound, count, speed=2):
    i = len(segments)
    duration = speed * count / 60
    segments.append(speed * count)
    filters.append(video + f",setpts={speed}*PTS,tpad=stop=6:stop_mode=clone,fps=60,"
                   f"trim=end_frame={count * speed}[v{i}]")
    # The 48 kHz take has 800 stereo samples per tick. Keep contact transients
    # aligned with their frames, including the gap between deflect and answer.
    slow = "asetrate=24000,aresample=48000," if speed == 2 else ""
    filters.append(f"[{sound}:a]atrim=end_sample={count * 800},asetpts=PTS-STARTPTS,"
                   f"{slow}volume=-1dB,apad,atrim=duration={duration:.8f},"
                   f"afade=t=in:d=0.012,afade=t=out:st={duration-.07:.8f}:d=0.065[a{i}]")


source(args.movie, 0, 1110)
segment(f"[0:v]{base}", 0, 1110, 1)

# Inputs run in the playable scene. F1 hides the HUD for these close-ups.
for first, frames, color, title, note in [
    (45, 135, "88e7ff", "空槽起手   /   天穹挑击",
     "长按右键挑空，按 X 追月。左键逐次打出横扫、回旋、贯刺，右键接流星坠。"),
    (334, 165, "64edb0", "风   /   第二次追月",
     "回旋途中按 E，枪刃先中，风弹随后挑起。再按 X 追上，整段空连持续 2.5 秒。"),
    (617, 105, "61cafe", "水   /   半空碎冰",
     "第一枪就发射水炫纹。魔像停在离地 1.94 米处，提前按右键砸碎冰壳，打出 35 点伤害。"),
]:
    idx = source(args.clean, first, frames)
    shot = (f"[{idx}:v]{base},crop=1560:702:180:127,scale=1920:864:flags=lanczos,setsar=1,"
            f"pad=1920:1080:0:0:0x0c1929,drawbox=x=0:y=864:w=1920:h=4:color=0x{color}:t=fill")
    shot += text(f"0{idx}", 72, 900, 45, color)
    shot += text(title, 169, 900, 45)
    shot += text("空中枪术     /     0.5×", "w-tw-72", 915, 27, "afc5db")
    shot += text(note, 74, 990, 34, "ccdae8")
    segment(shot, idx, frames)

# The two endings hit on the same simulation step. Only play the left audio.
for j, movie in enumerate((args.clean, args.fire)):
    idx = source(movie, 818, 150)
    filters.append(f"[{idx}:v]{base},crop=1232:792:344:128,scale=944:606:flags=lanczos,"
                   f"setsar=1,pad=960:606:8:0:0x0c1929[p{j}]")
pair = ("[p0][p1]hstack,pad=1920:1080:0:186:color=0x0c1929"
        ",drawbox=x=8:y=181:w=944:h=5:color=0xffcf61:t=fill"
        ",drawbox=x=968:y=181:w=944:h=5:color=0xff8665:t=fill")
pair += text("04", 72, 35, 44, "74dfd7")
pair += text("同一枪，两个落点", 161, 35, 44)
pair += text("两次实战     /     0.5×     /     左侧音轨", "w-tw-71", 48, 28, "afc5db")
pair += text("土炫纹   /   垂直砸落", "480-tw/2", 119, 37, "ffcf61")
pair += text("火炫纹   /   横向击飞", "1440-tw/2", 119, 37, "ff9370")
pair += text("碰到石墩后弹起", "480-tw/2", 854, 43)
pair += text("场边反弹后跳起接枪", "1440-tw/2", 854, 43)
pair += text("法师先落到地面，接轻、轻、重蓄火。", "480-tw/2", 953, 32, "ccdae8")
pair += text("按 Space 起跳，空中三击接流星坠。", "1440-tw/2", 953, 32, "ccdae8")
segment(pair, idx - 1, 150)
filters.append("".join(f"[v{i}][a{i}]" for i in range(len(segments))) +
               f"concat=n={len(segments)}:v=1:a=1[cut][a]")
filters.append(f"[cut]fps=60,tpad=stop=3:stop_mode=clone,trim=end_frame={sum(segments)}[v]")
subprocess.run(cmd + ["-filter_complex", ";".join(filters), "-map", "[v]", "-map", "[a]",
                      "-c:v", "libx264", "-threads", "6", "-crf", "18", "-preset", "medium",
                      "-profile:v", "high", "-pix_fmt", "yuv420p", "-r", "60", "-fps_mode", "cfr",
                      "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
                      "-c:a", "aac", "-b:a", "224k", "-movflags", "+faststart", str(args.video)], check=True)
