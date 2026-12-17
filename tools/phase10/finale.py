"""Cut the 2560x1440 MovieWriter take of finale_check.gd at its native 60 Hz."""
import argparse
import json
from pathlib import Path

from duel import IRIS, ASSASSIN, changes, window
from movie import OUT, WHITE, bar, ffmpeg, title

NAVY, AQUA, ROSE, GOLD = "0x101826", "0x88f1e4", "0xffafd6", "0xffd184"


def footage(graph, data, frames, name, crop, size, pan=""):
    start = data["start"]
    end = start + frames
    graph.append(f"[0:v]trim=start_frame={start}:end_frame={end},setpts=PTS-STARTPTS,"
                 f"crop={crop},scale={size}:flags=lanczos:out_range=tv,setsar=1,format=yuv420p[{name}]")
    graph.append(f"[0:a]atrim=start_sample={start*800}:end_sample={end*800},asetpts=PTS-STARTPTS"
                 f"{pan},afade=in:d=0.018,afade=out:st={frames/60-.065}:d=0.065[{name}snd]")


def opening(graph, left, right):
    if left["contacts"][0][:4] != right["contacts"][0][:4] or left["step"] != right["step"]:
        raise ValueError("The two flurry openings are not synchronized")
    # MovieWriter may draw the next reset on the final tick of a take.
    # Cut on the last complete presentation, before the reset.
    frames = left["step"] - 1
    footage(graph, left, frames, "left", "1532:1320:640:60", "952:820", ",pan=stereo|c0=0.90*c0|c1=0.18*c1")
    footage(graph, right, frames, "right", "1640:1412:460:14", "952:820", ",pan=stereo|c0=0.18*c0|c1=0.90*c1")
    layers = [f"hstack,pad=1920:1080:8:124:{NAVY}", bar(956, 124, 8, 820, NAVY)]
    for x, name, note, tint in [(52, "剑士   /   Iris", "格挡首拳    ·    弹反第二拳    ·    逆刃", AQUA),
                                (1012, "刺客", "替身换位    ·    背刺挑空    ·    里莲华", ROSE)]:
        layers += [bar(x, 42, 6, 41, tint), title(name, x+25, 41, 41, tint),
                   title(note, x, 993, 37, WHITE)]
    layers += [title("左右连拳    /    1× 原速", "908-tw", 49, 30, WHITE),
               title("左右连拳    /    1× 原速", "1868-tw", 49, 30, WHITE)]
    graph.append("[left][right]" + ",".join(layers) + "[intro]")
    graph.append("[leftsnd][rightsnd]amix=inputs=2:normalize=0,volume=-4dB[introa]")
    return frames


def battle(graph, data, role):
    iris = role == "iris"
    tint, name, resource, cap = (AQUA, "剑士    /    Iris", "蓄力", 5) if iris else (ROSE, "刺客", "内力", 10)
    cues = IRIS if iris else ASSASSIN
    rows = data["values"]
    if data["result"] != "win" or data["step"] != cues[-1][0] or rows[0][1:3] != [100, 450]:
        raise ValueError("The contact timings changed. Review the captions before rendering.")
    frames = data["step"] + 89
    crop = "2176:1224:192:108" if iris else "2368:1332:96:54"
    footage(graph, data, frames, role, crop, "1920:1080")
    layers = [bar(0, 0, 1920, 104, NAVY), bar(0, 976, 1920, 104, NAVY),
              title(name, 50, 21, 34, tint), title("精英魔像", "1870-tw", 21, 34, GOLD),
              title("精英对决    /    1× 原速", "(w-tw)/2", 36, 32),
              bar(50, 72, 610, 9, "0x384458"), bar(1260, 72, 610, 9, "0x384458"),
              bar(50, 1010, 6, 38, tint), title(resource, 1450, 1014, 28, WHITE)]
    for index, align, color, limit in [(1, "660-tw", tint, 100), (2, 1260, GOLD, 450)]:
        for hp, when in changes(rows, index):
            layers.append(title(f"{hp}  /  {limit} HP", align, 27, 26, WHITE, when))
            if hp:
                w = round(610*hp/limit)
                layers.append(bar(50 if index == 1 else 1870-w, 72, w, 9, color) + f":enable='{when}'")
    layers.append(bar(1540, 1019, 270, 18, "0x384458"))
    for value, when in changes(rows, 3):
        layers.append(title(str(value), "1870-tw", 1013, 29, tint, when))
        if value:
            layers.append(bar(1540, 1019, value*270//cap, 18, tint) + f":enable='{when}'")
    for i in range(1, cap):
        layers.append(bar(1538+i*270//cap, 1019, 4, 18, NAVY))
    for i, (step, move, caption) in enumerate(cues):
        when = window(step, cues[i+1][0] if i+1 < len(cues) else frames+1)
        if step == data["step"]:
            caption = f"{step/60:.2f} 秒     /     剩余 {rows[-1][1]} HP"
        layers += [title(move, 78, 1009, 37, tint, when), title(caption, 310, 1012, 32, WHITE, when)]
    graph.append(f"[{role}]" + ",".join(layers) + f"[{role}v]")
    graph.append(f"[{role}snd]volume=-1.5dB[{role}a]")
    return frames


def render(take, video):
    def read(name):
        return json.loads((take / (name+".json")).read_text(encoding="utf-8"))
    graph = []
    frames = opening(graph, read("iris_flurry"), read("assassin_flurry"))
    for role in ("iris", "assassin"):
        print(role, frames/60)
        frames += battle(graph, read(role), role)
    graph.append("[intro][introa][irisv][irisa][assassinv][assassina]concat=n=3:v=1:a=1[v][a]")
    ffmpeg("-i", take/"fight.avi", "-filter_complex", ";".join(graph), "-map", "[v]", "-map", "[a]",
           "-c:v", "libx264", "-preset", "veryfast", "-crf", "16", "-r", "60", "-pix_fmt", "yuv420p",
           "-c:a", "aac", "-b:a", "224k", "-movflags", "+faststart", video)
    print(video, frames, frames/60)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("take", type=Path, help="Directory containing fight.avi and four JSON logs")
    parser.add_argument("--output", type=Path, default=OUT/"finale.mp4")
    args = parser.parse_args()
    render(args.take, args.output)
