"""Cut the uninterrupted O duel and five 60 Hz comparisons from real sessions."""
import argparse
from pathlib import Path
import subprocess

parser = argparse.ArgumentParser()
parser.add_argument("chasers", type=Path, help="mage_chaser_duel.gd MovieWriter AVI")
parser.add_argument("weave", type=Path, help="mage_duel.gd MovieWriter AVI")
parser.add_argument("video", type=Path)
parser.add_argument("--phase10-duel", required=True, type=Path, help="Archived Phase 10 dual-class duel")
parser.add_argument("--previous-response", required=True, type=Path, help="Archived first mage revision")
parser.add_argument("--ffmpeg", default="ffmpeg")
parser.add_argument("--font", default="/System/Library/Fonts/Hiragino Sans GB.ttc")
parser.add_argument("--start", type=int, default=4, help="START in the capture logs")
args = parser.parse_args()
mage = args.chasers
p10 = args.phase10_duel
previous = args.previous_response
for path in (mage, args.weave, p10, previous):
    if not path.is_file():
        parser.error(f"Missing input video: {path}")
# Left and right shots in the first two pairs have different inputs. Only
# the third comparison aligns the previous and current P routes step for step.
pairs = [
    (120, "拉开距离后，谁来追？",
     (p10, 250, "剑士   /   逆刃撞墙"),
     (mage, 311, "战斗法师   /   火弹接穿步"),
     "剑士等回弹，法师自己追上去",
     "右侧火弹击中失衡的精英。间距拉到 4.28 米，穿步追到 1.94 米时命中。"),
    (150, "挑空后，谁先落地？",
     (p10, 1468, "刺客   /   替身、穿梭、里莲华"),
     (mage, 574, "战斗法师   /   风弹、追月、逆震"),
     "刺客带敌落地，法师先落地再补一发",
     "风弹挑起魔像。空中追月命中，重新取得外放机会。土弹赶在魔像落地前击中。"),
    (120, "同一枚火弹，前后两版",
     (previous, 1200 + 146, "上版法师   /   外放后原地接枪"),
     (args.weave, 146, "本版法师   /   外放后追近"),
     "同一帧命中，都打掉 20 HP",
     "同一组按键。看魔像的脚和地面圆环，右侧精英架势还在，击退距离较短。"),
    (120, "风弹挑空，两种收尾",
     (mage, 158, "风 → 1   /   御风砸落"),
     (mage, 620, "风 → X → 土   /   追月接逆震"),
     "直接追砸，或留一枚土炫纹补击",
     "左侧只需风炫纹。右侧先存风、土两枚，追月单独命中，法师落地后可以再按 E。"),
    (120, "能不能截住下一拳？",
     (mage, 779, "火弹遇到霸体   /   重拳继续"),
     (mage, 379, "冰封截住横扫   /   断环碎冰"),
     "先看对手的动作，再决定要不要发射",
     "左侧精英顶住火弹，法师损失 18 HP。右侧横扫被冻住，碎冰一击打掉 37 HP 和 55 架势。"),
]

cmd = [args.ffmpeg, "-v", "error", "-y", "-filter_complex_threads", "4"]
graph = []


def read(path, frame, count):
    offset = args.start if path in (mage, args.weave) else 0
    idx = cmd.count("-i")
    cmd.extend(["-threads", "2", "-ss", f"{(frame + offset) / 60:.8f}",
                "-t", f"{(count + 3) / 60:.8f}", "-i", str(path)])
    return idx


def label(title, x, y, size, color="f5f5ed"):
    return (f",drawtext=fontfile='{args.font}':text='{title}':x={x}:y={y}"
            f":fontsize={size}:fontcolor=0x{color}")


def sound(track, scene, count, speed):
    length = count * speed / 60
    # One real soundtrack per scene. Sample-rate conversion preserves the
    # contact frame at half speed, including the delay before the floor hit.
    filters = "asetrate=24000,aresample=48000," if speed == 2 else ""
    graph.append(f"[{track}:a]atrim=end_sample={count * 800},asetpts=PTS-STARTPTS,"
                 f"{filters}volume=-1dB,apad,atrim=duration={length:.8f},"
                 f"afade=t=in:d=0.015,afade=t=out:st={length-.07:.8f}:d=0.065[a{scene}]")


normal = "setpts=PTS-STARTPTS,scale=out_color_matrix=bt709:out_range=tv,format=yuv420p,setsar=1"
read(mage, 0, 1020)
graph.append(f"[0:v]{normal},fps=60,trim=end_frame=1020[v0]")
sound(0, 0, 1020, 1)
for i, (count, chapter, left, right, title, note) in enumerate(pairs, start=1):
    for j, (path, first, _) in enumerate((left, right)):
        idx = read(path, first, count)
        crop = "1472:828:224:126" if path == p10 else "1232:694:344:194"
        if i == 1 and j == 1:
            crop = "1232:694:400:194"
        if i == 3:
            crop = "1120:630:460:190"
        graph.append(f"[{idx}:v]trim=end_frame={count},{normal},crop={crop},"
                     f"scale=944:532:flags=lanczos,setsar=1,pad=960:532:8:0:0x0c1926[p{i}_{j}]")
    layout = (f"[p{i}_0][p{i}_1]hstack,pad=1920:1080:0:222:color=0x0c1926"
              ",drawbox=x=8:y=217:w=944:h=5:color=0xa0b3cd:t=fill"
              ",drawbox=x=968:y=217:w=944:h=5:color=0x69e1cb:t=fill")
    layout += label(f"0{i}   /   05      {chapter}", 52, 44, 41)
    layout += label("演武庭    /    0.5×    /    右侧音轨", "w-tw-54", 52, 28, "afc3dc")
    layout += label(left[2], "480-tw/2", 136, 38, "c3d1e4")
    layout += label(right[2], "1440-tw/2", 136, 38, "79ead3")
    layout += label(title, "(w-tw)/2", 829, 47)
    layout += label(note, "(w-tw)/2", 935, 32, "c4d2e5")
    graph.append(layout + f",setpts=2*PTS,tpad=stop=6:stop_mode=clone,fps=60,trim=end_frame={count*2}[v{i}]")
    sound(idx, i, count, 2)
scenes = len(pairs) + 1
graph.append("".join(f"[v{i}][a{i}]" for i in range(scenes)) + f"concat=n={scenes}:v=1:a=1[cut][a]")
total_frames = 1020 + 2 * sum(pair[0] for pair in pairs)
graph.append(f"[cut]fps=60,tpad=stop=3:stop_mode=clone,trim=end_frame={total_frames}[v]")
subprocess.run(cmd + ["-filter_complex", ";".join(graph), "-map", "[v]", "-map", "[a]",
                      "-c:v", "libx264", "-threads", "6", "-crf", "19", "-preset", "medium",
                      "-profile:v", "high", "-pix_fmt", "yuv420p", "-r", "60", "-fps_mode", "cfr",
                      "-colorspace", "bt709", "-color_primaries", "bt709", "-color_trc", "bt709",
                      "-c:a", "aac", "-b:a", "224k", "-movflags", "+faststart", str(args.video)], check=True)
