"""Render the uninterrupted I duel, then three half-speed studies of that take."""
import argparse
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument("movie", type=Path, help="1080p60 mage_ground_duel.gd MovieWriter AVI")
parser.add_argument("video", type=Path)
parser.add_argument("--ffmpeg", default="ffmpeg")
parser.add_argument("--font", default="/System/Library/Fonts/Hiragino Sans GB.ttc")
parser.add_argument("--start", type=int, default=4, help="START in the capture log")
args = parser.parse_args()

cmd = [args.ffmpeg, "-v", "error", "-y", "-filter_complex_threads", "4"]
filters = []
segments = []
base = "setpts=PTS-STARTPTS,scale=out_color_matrix=bt709:out_range=tv,format=yuv420p,setsar=1"


def source(first, count):
    index = cmd.count("-i")
    cmd.extend(["-threads", "2", "-ss", f"{(first + args.start) / 60:.8f}",
                "-t", f"{(count + 3) / 60:.8f}", "-i", str(args.movie)])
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


source(0, 1080)
segment(f"[0:v]{base}", 0, 1080, 1)
for first, frames, title, note in [
    (131, 120, "赤贯蹬地，侧星回扫", "压低重心，后脚蹬地送枪。按 Shift 闪过重砸，侧移按 X 回扫，再接火弹和穿步。"),
    (247, 90, "回澜退枪，归潮反刺", "重 → 轻 → 轻      看脚下圆环，双方间距从 1.57 米拉到 2.43 米，再收回到 1.40 米。"),
]:
    idx = source(first, frames)
    shot = (f"[{idx}:v]{base},crop=1440:612:186:212,scale=1920:816:flags=lanczos,setsar=1,"
            "pad=1920:1080:0:0:0x0e192c,drawbox=x=0:y=816:w=1920:h=4:color=0x74dfd7:t=fill")
    shot += text(f"0{idx}", 76, 864, 49, "74dfd7")
    shot += text(title, 173, 864, 49)
    shot += text("地面枪术     /     0.5×", "w-tw-78", 880, 29, "afc5db")
    shot += text(note, 78, 966, 35, "c2d5e6")
    segment(shot, idx, frames)

# Different exchanges in this one fight. Align both parries to frame 30.
for j, first in enumerate((49, 497)):
    idx = source(first, 120)
    filters.append(f"[{idx}:v]{base},crop=1120:682:400:152,scale=944:574:flags=lanczos,"
                   f"setsar=1,pad=960:574:8:0:0x0e192c[p{j}]")
pair = ("[p0][p1]hstack,pad=1920:1080:0:206:color=0x0e192c"
        ",drawbox=x=8:y=201:w=944:h=5:color=0x74dfd7:t=fill"
        ",drawbox=x=968:y=201:w=944:h=5:color=0xffc766:t=fill")
pair += text("03", 76, 43, 44, "74dfd7")
pair += text("折镜的两种接法", 167, 43, 44)
pair += text("同场两次招架     /     0.5×     /     左侧原声慢放", "w-tw-78", 54, 28, "afc5db")
pair += text("前压   /   F → D + X → 1", "480-tw/2", 133, 37, "74dfd7")
pair += text("抽身   /   F → A + X → 1", "1440-tw/2", 133, 37, "ffc766")
pair += text("往前挑起，往后拉开", "(w-tw)/2", 844, 52)
pair += text("左侧穿步在魔像离地 0.68 米时命中。右侧先退到相距 3.52 米，再穿步追击。", "(w-tw)/2", 953, 35, "c2d5e6")
segment(pair, idx - 1, 120)
filters.append("".join(f"[v{i}][a{i}]" for i in range(len(segments))) +
               f"concat=n={len(segments)}:v=1:a=1[cut][a]")
filters.append(f"[cut]fps=60,tpad=stop=3:stop_mode=clone,trim=end_frame={sum(segments)}[v]")
subprocess.run(cmd + ["-filter_complex", ";".join(filters), "-map", "[v]", "-map", "[a]",
                      "-c:v", "libx264", "-threads", "6", "-crf", "18", "-preset", "medium",
                      "-profile:v", "high", "-pix_fmt", "yuv420p", "-r", "60", "-fps_mode", "cfr",
                      "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
                      "-c:a", "aac", "-b:a", "224k", "-movflags", "+faststart", str(args.video)], check=True)
