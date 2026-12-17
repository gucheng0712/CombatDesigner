"""Record the playable scene with Godot MovieWriter, then cut a 60 Hz comparison."""
import argparse
import os
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "build/phase10"
FF = os.environ.get("ff", "ffmpeg")
ENGINE = os.environ.get("engine", "godot")
FONT = os.environ.get("MOVIE_FONT", "/System/Library/Fonts/Hiragino Sans GB.ttc")
VIDEO = ROOT / "docs/godot/evidence/phase10/assassin.mp4"
INK, WHITE, BLUE, PINK = "0x151626", "0xfffbf4", "0x92f5ff", "0xff9fc4"


def record(names):
    for name in names:
        subprocess.run([ENGINE, "--path", ROOT / "combat-designer", "--fixed-fps", "60",
                        "--resolution", "1536x864", "--write-movie", OUT / (name + ".avi"),
                        "--script", Path(__file__).with_name("capture.gd").resolve(),
                        "--", "--clip=" + name], check=True)


def ffmpeg(*args):
    subprocess.run([FF, "-hide_banner", "-v", "error", "-y", *args], check=True)


def title(text, x, y, size=23, color=WHITE, when=""):
    flag = (":enable='" + when + "'") if when else ""
    return (f"drawtext=fontfile={FONT}:text='{text}':x={x}:y={y}:fontsize={size}"
            f":fontcolor={color}:borderw=1:bordercolor={color}@0.38{flag}")


def bar(x, y, w, h, color=INK):
    return f"drawbox=x={x}:y={y}:w={w}:h={h}:color={color}:t=fill"


def header(text, note):
    return [bar(0, 0, 1280, 64), bar(30, 20, 5, 25, PINK),
            title(text, 50, 19, 26), title(note, "w-tw-32", 23, 19, BLUE)]


def footer(text, color=WHITE):
    return [bar(0, 654, 1280, 66), title(text, "(w-tw)/2", 675, 23, color)]


def segment(index, names, video, audio, seconds):
    inputs = [arg for name in names for arg in ("-i", OUT / (name + ".avi"))]
    graph = video + "[v];" + audio + f",apad,atrim=duration={seconds},afade=t=out:st={seconds-.12}:d=0.12[a]"
    ffmpeg(*inputs, "-filter_complex", graph, "-map", "[v]", "-map", "[a]",
           "-t", str(seconds), "-c:v", "libx264", "-crf", "15", "-preset", "veryfast",
           "-pix_fmt", "yuv420p", "-r", "60", "-c:a", "pcm_s16le", OUT / f"cut{index}.mkv")


def footage(start, slow, framing, source=0):
    return (f"[{source}:v]trim=start_frame={start},setpts=(PTS-STARTPTS)*{slow},fps=60,"
            f"{framing},setsar=1,format=yuv420p")


def sound(start, slow, source=0):
    s = f"[{source}:a]atrim=start={start/60},asetpts=PTS-STARTPTS"
    while slow > 1:
        s += ",atempo=0.5"
        slow //= 2
    return s


def edit():
    # The camera and world run once per frame. Slow motion duplicates
    # captured frames without interpolating contacts or changing hit-stop.
    wide = "scale=1280:720:out_range=tv"
    close = "crop=1024:576:64:54,scale=1280:720:out_range=tv"
    captions = header("演武庭    /    刺客完整连招", "精英魔像     ·     原速     /     60 FPS")
    captions += footer("替身术      →      背刺      →      影舞叶      →      燕飞腿三段      →      里莲华", BLUE)
    segment(1, ["3"], ",".join([footage(3, 1, wide)] + captions), sound(3, 1), 3.4)

    captions = header("拆招    /    从第一拳到抱摔", "一次 F 启动三段     ·     1/4 速度")
    captions += [bar(0, 631, 1280, 89)]
    cues = [(0, "2", "替身术", "接住第一拳，绕背入隐"),
            (34, "左键", "背刺", "眩晕打断第二拳"),
            (51, "F", "影舞叶", "挑空后可以直接按左键抱摔"),
            (79, "F", "燕飞腿  ·  一段", "斜穿至对侧       + 8"),
            (97, "自动", "燕飞腿  ·  二段", "折返横穿       + 10"),
            (112, "自动", "燕飞腿  ·  三段", "下潜反踢       + 14"),
            (129, "左键", "里莲华", "合身抓取，消耗 3 点内力"),
            (133, "倒悬", "里莲华", "抱腰翻转，旋转两圈下坠"),
            (153, "落地", "里莲华", "砸地 + 54       /       整套 120")]
    for i, (frame, key, move, detail) in enumerate(cues):
        stop = cues[i+1][0] if i+1 < len(cues) else 210
        show = f"between(n,{4*frame},{4*stop-1})"
        accent = PINK if i >= 6 else BLUE
        captions += [title(key, 48, 659, 29, accent, show),
                     title(move, 186, 659, 29, WHITE, show),
                     title(detail, "w-tw-44", 664, 23, accent, show),
                     bar(0, 628, round((i+1)*1280/len(cues)), 4, accent) + ":enable='" + show + "'"]
    segment(2, ["3"], ",".join([footage(2, 4, close)] + captions), sound(2, 4), 12)

    tiles = []
    for i, (name, damage) in enumerate(zip(("直接抱摔", "斜穿后收", "折返后收", "反踢后收"), (54,62,72,86))):
        tile = [footage(57, 4, "crop=1080:540,scale=636:318:out_range=tv", i),
                "tpad=stop_mode=clone:stop_duration=4", bar(0, 0, 636, 40, INK + "@0.86"),
                title(f"0{i}    {name}", 20, 10, 19),
                title(f"空连伤害    {damage}", "w-tw-20", 10, 19, PINK if i==3 else BLUE)]
        tiles.append(",".join(tile)+f"[q{i}];")
    stack = "[q0][q1][q2][q3]xstack=inputs=4:layout=0_0|644_0|0_324|644_324:fill="+INK
    tiles.append(",".join([stack, "pad=1280:720:0:76:"+INK] +
                 header("同一次挑空    /    四种收尾", "同时起播     ·     1/4 速度     ·     伤害不含影舞叶")))
    segment(3, ["0","1","2","3"], "".join(tiles), sound(57, 4, 3), 8)

    captions = header("主动入隐    /    潜行接木叶旋风", "单靶训练     ·     1/2 速度")
    captions += footer("V  固定朝向      →      绕至背后      →      1  潜行      →      1  木叶旋风", BLUE)
    segment(4, ["stealth"], ",".join([footage(3, 2, wide)] + captions), sound(3, 2), 5.4)

    pair = (footage(3, 2, "crop=648:580,scale=636:570:out_range=tv",0) + "[a1];" +
            footage(3, 2, "crop=718:644,scale=636:570:out_range=tv",1) + "[a2];" +
            "[a1][a2]xstack=inputs=2:layout=0_0|644_0:fill="+INK+",pad=1280:720:0:70:"+INK)
    captions = header("同一招左右连拳    /    两种应对", "精英魔像     ·     1/2 速度")
    captions += [title("Iris    /    格挡   →   弹反   →   逆刃", "(636-tw)/2", 666, 22, BLUE),
                 title("刺客    /    替身术   →   木叶旋风   →   瘫痪", "644+(636-tw)/2", 666, 22, PINK)]
    mixed = sound(3, 2, 0) + "[s1];" + sound(3, 2, 1) + "[s2];[s1][s2]amix=inputs=2:duration=longest"
    segment(5, ["iris","sweep"], ",".join([pair]+captions), mixed, 4.1)

    captions = [title("原速实战    /    J  切换刺客       6  左右连拳开局", 64, 9, 18, BLUE),
                title("2     →     左键     →     F  挑空     →     F  自动三段     →     左键  里莲华", "(w-tw)/2", 693, 19, WHITE)]
    segment(6, ["full"], ",".join([footage(3, 1, "scale=1152:648:out_range=tv,pad=1280:720:64:36:"+INK)]+captions),
            sound(3, 1), 3.5)
    return assemble(1, 7, VIDEO)


def assemble(start, stop, destination):
    listing = OUT / f"cuts-{start}.txt"
    listing.write_text("".join(f"file cut{i}.mkv\n" for i in range(start, stop)))
    destination.parent.mkdir(parents=True, exist_ok=True)
    ffmpeg("-f", "concat", "-safe", "0", "-i", listing, "-c:v", "libx264", "-crf", "18", "-preset", "fast",
           "-pix_fmt", "yuv420p", "-r", "60", "-c:a", "aac", "-b:a", "160k", "-movflags", "+faststart", destination)
    return destination


def passes():
    """Keep the proof of movement separate from the checked-in reel."""
    view = "scale=1280:720:out_range=tv"
    notes = header("燕飞腿    /    一次 F，三次穿身", "固定镜头     ·     原速")
    notes += footer("影舞叶挑空     →     按一次 F     →     自动打满三段，自然落地", BLUE)
    segment(7, ["passes"], ",".join([footage(3, 1, view)] + notes), sound(3, 1), 3.0)

    notes = header("燕飞腿    /    看刺客与魔像的相对位置", "固定镜头     ·     1/4 速度")
    notes.append(bar(0, 654, 1280, 66))
    for a, b, text, color in [
        (50, 79, "影舞叶    /    挑空", WHITE),
        (79, 97, "F    /    一段斜穿    ·    右侧到左侧", BLUE),
        (97, 112, "自动    /    二段折返    ·    左侧到右侧", PINK),
        (112, 138, "自动    /    三段下潜反踢    ·    右侧到左侧", BLUE),
        (138, 175, "未按左键    /    落地，保留 3 点内力", WHITE),
    ]:
        notes.append(title(text, "(w-tw)/2", 675, 23, color, f"between(n,{4*(a-50)},{4*(b-50)-1})"))
    segment(8, ["passes"], ",".join([footage(52, 4, view)] + notes), sound(52, 4), 8.0)

    notes = header("燕飞腿    /    接里莲华", "实战镜头     ·     原速")
    notes += footer("三段连击中，任一段命中后按左键均可收尾", PINK)
    segment(9, ["3"], ",".join([footage(3, 1, view)] + notes), sound(3, 1), 3.4)
    return assemble(7, 10, OUT / "assassin-passes.mp4")



if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--reuse", action="store_true", help="Reuse AVI captures in build/phase10")
    OUT.mkdir(parents=True, exist_ok=True)
    parser.add_argument("--passes", action="store_true", help="Save the fixed-camera preview in build/phase10")
    args = parser.parse_args()
    if not args.reuse:
        record(("passes", "3") if args.passes else ("full", "3", "2", "1", "0", "stealth", "iris", "sweep"))
    print(passes() if args.passes else edit())
