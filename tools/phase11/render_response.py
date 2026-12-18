"""Cut the response review from the original MP4 and two 1080p60 MovieWriter takes."""
import argparse
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument("original", type=Path)
parser.add_argument("duel", type=Path)
parser.add_argument("responses", type=Path)
parser.add_argument("video", type=Path)
parser.add_argument("--ffmpeg", default="ffmpeg")
parser.add_argument("--font", default="/System/Library/Fonts/Hiragino Sans GB.ttc")
parser.add_argument("--start", type=int, default=4, help="START logged by mage_duel.gd")
parser.add_argument("--takes", type=int, nargs=3, default=[4, 111, 218],
                    help="TAKE start frames from mage_response.gd")
args = parser.parse_args()
old = (args.original, 0, "初版")
new = (args.duel, args.start, "本次调整")
a, b, c = [(args.responses, f) for f in args.takes]
# The same 38 taps in the first four comparisons. Only the last two change input.
clips = [
    (old, new, 60, 156, 2, "战纹与折镜", "F 拨开拳头，X 借势斜挑",
     "先看魔像的拳头被拨向哪里，再看短刺与赤贯的枪尖停在哪里。"),
    (old, new, 156, 287, 2, "侧星与火外放", "闪过重拳，侧移回扫，火弹追击",
     "火弹从肩侧飞向接触点。随后两次重击耗尽架势，魔像跪地。"),
    (old, new, 853, 960, 2, "反制蓄势重击", "挡开双拳，折镜接断环",
     "完美战纹只接这一击。架势耗尽时，魔像才失去继续出招的能力。"),
    (old, new, 1026, 1110, 2, "星坠处决", "落枪压地，魔像向外低弹",
     "对照两次落点。新版中魔像顺着枪势远离法师。"),
    ((*a, "提前 5 帧按 F"), (*b, "完美时机按 F"), 53, 105, 3, "仅改变格挡时机", "两边都不按 X",
     "左侧法师消耗 24 点架势，右侧魔像损失 30 点架势。双方均未扣血。"),
    ((*new[:2], "外放后等收招"), (*c, "外放命中就接重击"), 151, 255, 2, "外放命中派生", "两边都按 E → 重 → 重",
     "右侧在第 229 步击溃魔像，比左侧早 23 步，约 0.38 秒。随后播放新版原速实战。"),
]
cmd = [args.ffmpeg, "-v", "error", "-y", "-filter_complex_threads", "4"]
graph = []
sources = 0

def read(src, frame, count):
    global sources
    # A few extra frames are decoded at the end and trimmed on the exact 60 Hz grid.
    cmd.extend(["-threads", "2", "-ss", f"{(src[1]+frame)/60:.7f}", "-t", f"{count/60+.06:.7f}", "-i", str(src[0])])
    sources += 1
    return sources-1

def text(label, x, y, size, color="f3f4ef"):
    return (f",drawtext=fontfile='{args.font}':text='{label}':x={x}:y={y}"
            f":fontsize={size}:fontcolor=0x{color}")

def soundtrack(idx, scene, frames, slow):
    length = frames*slow/60
    branch = f"[{idx}:a]atrim=end_sample={frames*800},asetpts=PTS-STARTPTS"
    if slow>1:
        branch += ",asetrate=36000,aresample=48000,volume=-1.5dB"
        branch += ",atempo=0.666666667" if slow==2 else ",atempo=0.5,atempo=0.888888889"
    graph.append(branch+f",apad,atrim=duration={length:.7f},afade=t=in:d=0.025,afade=t=out:st={length-.075:.7f}:d=0.07[a{scene}]")

normalize = "setpts=PTS-STARTPTS,scale=out_color_matrix=bt709:out_range=tv,format=yuv420p,setsar=1"
for i, (left, right, first, last, slow, chapter, title, note) in enumerate(clips):
    count = last-first
    for k, src in enumerate([left,right]):
        idx = read(src, first, count)
        graph.append(f"[{idx}:v]trim=end_frame={count},{normalize},crop=1116:636:402:160,"
                     f"scale=950:542:flags=lanczos,setsar=1,pad=960:542:5:0:color=0x0d1827[p{i}_{k}]")
    speed = "0.5×" if slow==2 else "1/3×"
    layout = (f"[p{i}_0][p{i}_1]hstack,pad=1920:1080:0:228:color=0x0d1827"
              ",drawbox=x=6:y=223:w=950:h=5:color=0x90a2b8:t=fill"
              ",drawbox=x=966:y=223:w=950:h=5:color=0x61e3d0:t=fill")
    layout += text(f"0{i+1}   /   06     {chapter}", 54, 42, 42)
    layout += text(f"战斗法师    /    {speed}    /    右侧音轨", "w-tw-54", 49, 30, "a9bfda")
    layout += text(left[2], "480-tw/2", 133, 39, "becadd")
    layout += text(right[2], "1440-tw/2", 133, 39, "72f1d6")
    layout += text(title, "(w-tw)/2", 850, 49)
    layout += text(note, "(w-tw)/2", 948, 33, "b9cbe1")
    graph.append(layout+f",setpts={slow}*PTS,tpad=stop=4:stop_mode=clone,fps=60,trim=end_frame={count*slow}[v{i}]")
    soundtrack(idx,i,count,slow)
assert sum((end-start)*slow for _,_,start,end,slow,*_rest in clips)==1200
idx = read(new,0,1170)
graph.append(f"[{idx}:v]trim=end_frame=1170,{normalize},tpad=stop=2:stop_mode=clone,fps=60,trim=end_frame=1170[v6]")
soundtrack(idx,6,1170,1)
graph.append("".join(f"[v{i}][a{i}]" for i in range(7))+"concat=n=7:v=1:a=1[video][audio]")
cmd += ["-filter_complex", ";".join(graph), "-map", "[video]", "-map", "[audio]", "-c:v", "libx264",
        "-threads", "5", "-crf", "19", "-preset", "medium", "-profile:v", "high", "-pix_fmt", "yuv420p",
        "-colorspace","bt709","-color_primaries","bt709","-color_trc","bt709","-r","60","-fps_mode","cfr",
        "-c:a","aac","-b:a","224k","-movflags","+faststart",str(args.video)]
subprocess.run(cmd,check=True)
