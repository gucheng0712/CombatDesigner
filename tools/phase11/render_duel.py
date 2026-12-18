"""Keep the uncut 60 Hz mage run first, then replay four labelled excerpts."""
import argparse
from pathlib import Path
import subprocess

p = argparse.ArgumentParser()
p.add_argument("source", type=Path, help="1920x1080 Godot MovieWriter AVI")
p.add_argument("output", type=Path)
p.add_argument("--ffmpeg", default="ffmpeg")
p.add_argument("--font", default="/System/Library/Fonts/Hiragino Sans GB.ttc")
p.add_argument("--start", type=int, default=4, help="START in the capture log")
args = p.parse_args()
# Half-open ranges measured from the first step of the duel, not from scene loading.
scenes = [
    (0, 1170, "", ""),
    (60, 216, "火符文   /   外放", "轻 → 轻 → 重打出赤贯，闪避追击后按 E"),
    (219, 372, "土符文   /   内化", "两次重击打出镇式，按 C 内化土符文"),
    (694, 844, "五槽编织   /   四相归衡阵", "归潮补齐第五枚，按 3 编织"),
    (911, 1137, "击溃   /   星坠处决", "断环击溃架势，归潮后按 Z 收尾"),
]
cmd = [args.ffmpeg, "-y", "-v", "error"]
filters = []
for i, (first, last, title, caption) in enumerate(scenes):
    t = (first + args.start) / 60
    n = last - first
    length = n / 60
    cmd += ["-ss", f"{t:.7f}", "-t", f"{length + .05:.7f}", "-i", str(args.source)]
    v = f"[{i}:v]trim=end_frame={n},setpts=PTS-STARTPTS,scale=out_color_matrix=bt709:out_range=tv,format=yuv420p"
    a = f"[{i}:a]atrim=end_sample={n * 800},asetpts=PTS-STARTPTS"
    if i:
        length *= 2
        v += ",setpts=2*PTS,tpad=stop=1:stop_mode=clone,fps=60,trim=end_frame=" + str(n*2)
        v += ",drawbox=x=601:y=20:w=718:h=132:color=0x101C30@0.98:t=fill"
        v += ",drawbox=x=601:y=20:w=6:h=132:color=0x68EED6:t=fill"
        text = ",drawtext=fontfile='" + args.font + "':x=(w-tw)/2"
        v += text + f":y=41:fontsize=28:fontcolor=0x83F3DA:text='0.5×   回看  0{i}     {title}'"
        v += text + f":y=91:fontsize=31:fontcolor=0xFFF8E8:text='{caption}'"
        a += ",asetrate=36000,aresample=48000,atempo=0.66666667,volume=-1.3dB"
    a += f",apad,atrim=duration={length:.7f},afade=t=in:d=0.02,afade=t=out:st={length-.085:.7f}:d=0.08"
    filters.extend([v + f"[v{i}]", a + f"[a{i}]"])
filters.append("".join(f"[v{i}][a{i}]" for i in range(len(scenes))) + f"concat=n={len(scenes)}:v=1:a=1[out][audio]")
cmd += ["-filter_complex", ";".join(filters), "-map", "[out]", "-map", "[audio]",
        "-c:v", "libx264", "-threads", "6", "-crf", "19", "-preset", "medium",
        "-profile:v", "high", "-colorspace", "bt709", "-color_primaries", "bt709",
        "-color_trc", "bt709", "-r", "60", "-fps_mode", "cfr", "-c:a", "aac", "-b:a", "224k",
        "-movflags", "+faststart", str(args.output)]
subprocess.run(cmd, check=True)
