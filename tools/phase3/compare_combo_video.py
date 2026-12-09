"""Rebuild the four-package combo comparison from recorded Windows package videos and traces."""
import argparse
import gzip
import hashlib
import json
import subprocess
import tempfile
from itertools import accumulate, repeat
from pathlib import Path
from PIL import Image, ImageChops, ImageDraw, ImageFont, ImageStat

ROOT = Path(__file__).resolve().parents[2]
EVIDENCE = ROOT / "docs/godot/evidence/phase3"
GROUPS = (
    ("baseline", "第二阶段签收原包", 37),
    ("candidate", "第三阶段候选包", 37),
    ("window", "仅改连段窗口", 41),
    ("restored", "撤销并重新导出", 37),
)
FIRST, LAST = 1, 72
WIDTH, HEIGHT = 1360, 860
FPS = 60
HELD = {4:36, 22:42, 47:100, 48:88, 49:52, 62:100, 63:88, 72:42}
KEYS = (47, 48, 62, 63)
ACCENT = "#85ddd0"
AMBER = "#f4c582"
TEXT = "#f1f3ef"
SOFT = "#a9bbc0"

def probe(path):
    result = subprocess.check_output(["ffprobe", "-v", "error", "-select_streams", "v:0",
        "-show_entries", "stream=codec_name,pix_fmt,width,height,r_frame_rate,avg_frame_rate,nb_frames,duration:format=size,duration",
        "-of", "json", str(path)])
    return json.loads(result)

def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()

def trace_and_video(root, group):
    folder = root / group / "motion"
    path = folder / ("window.mp4" if group == "window" else "combat-redesign.mp4")
    trace = folder / "pose-steps.jsonl.gz"
    with gzip.open(trace, "rt", encoding="utf-8") as stream:
        all_rows = list(map(json.loads, stream))
    rows = [r for r in all_rows if r["case"] == "combo"]
    assert [r["step"] for r in rows] == list(range(1, 113)), "双击路线不完整"
    package_report = json.loads((folder / ("capture.json" if group == "window" else "motion-results.json")).read_text("utf-8"))
    video = probe(path)
    stream = video["streams"][0]
    assert (stream["r_frame_rate"], stream["width"], stream["height"]) == ("60/1", 1152, 648)
    # The writer stores three initial pictures before the 1,023 simulated steps.
    # This is verified from the baked-in game HUD at steps 47, 48, 62 and 63.
    startup = int(stream["nb_frames"]) - len(all_rows)
    assert startup == 3
    offset = startup + next(i for i,r in enumerate(all_rows) if r["case"] == "combo")
    recorded = digest(path)
    assert recorded == package_report["video"]["sha256"]
    return path, rows, offset, {"video":path.relative_to(root).as_posix(), "trace":trace.relative_to(root).as_posix(),
        "video_sha256":recorded, "trace_sha256":digest(trace), "ffprobe":video,
        "package_sha256":package_report.get("archive_sha256", package_report.get("candidate_sha256")),
        "trace_steps":len(all_rows),"leading_video_frames":startup,"source_index_for_step_1":offset}

def read_recording(path, offset):
    # The gameplay crop excludes the source caption. Keep the unaltered HUD
    # strip below it for a separate contact sheet documenting synchronization.
    graph = (f"[0:v]select=between(n\\,{offset+FIRST-1}\\,{offset+LAST-1}),split=2[body][hud];"
             "[body]crop=480:320:346:172[game];[hud]crop=480:36:336:68[clock];[game][clock]vstack")
    p = subprocess.run(["ffmpeg","-hide_banner","-loglevel","error","-i",str(path),"-filter_complex",graph,
        "-fps_mode","passthrough","-f","rawvideo","-pix_fmt","rgb24","pipe:1"], check=True, stdout=subprocess.PIPE)
    frame_size = 480*356*3
    assert len(p.stdout) == frame_size * (LAST-FIRST+1)
    return [Image.frombytes("RGB",(480,356),p.stdout[i:i+frame_size]) for i in range(0,len(p.stdout),frame_size)]

def ledger(rows):
    result = {"press":[],"commit":[],"hits":[]}
    for row in rows:
        for event in row["events"]:
            if event["actor"] == "player" and event["kind"] == "input" and event.get("pressed"):
                result["press"].append(row["step"])
            if event["actor"] == "player" and event["kind"] == "input_consume" and event["rule"] == "follow":
                result["commit"].append([row["step"],event["frame"]])
            if event["actor"] == "rival" and event["kind"] == "hit":
                result["hits"].append([row["step"],event["id"],event["damage"]])
    return result

def font_factory(folder):
    path = Path(folder)
    sizes = {}
    def font(size, bold=False):
        key = (size,bold)
        if key not in sizes:
            sizes[key] = ImageFont.truetype(str(path/("msyhbd.ttc" if bold else "msyh.ttc")),size)
        return sizes[key]
    return font

def event_text(step, data):
    commit = data["commit"][0][0]
    hit = data["hits"][1][0]
    if step < 4: return "等待首次输入"
    if step == 4: return "首次按下左键"
    if step < 22: return "首刀起手"
    if step == 22: return "首刀命中  −8"
    if step < 47: return "首刀收势"
    if step < commit: return "输入已缓存"
    if step == commit: return "提交下劈"
    if step == commit+1: return "下劈第 0 帧"
    if step < hit: return "下劈起手"
    if step == hit: return "下劈命中  −13"
    return "下劈已命中"

def commentary(step):
    if step < 22: return "第 4 步第一次按下左键，四包都进入首刀横斩。"
    if step < 47: return "第 22 步首刀命中，四组陪练生命同步从 100 降至 92。"
    if step == 47: return "第二次左键同时按下。原包、候选和还原包在首刀第 40 帧提交下劈，窗口变体将输入留在缓存。"
    if step == 48: return "窗口变体在首刀第 41 帧提交下劈。其余三组已经执行下劈第 0 帧。"
    if step < 62: return "窗口变体从第 49 步开始执行下劈第 0 帧，逐步姿态比其余三组晚一个世界步。"
    if step == 62: return "原包、候选和还原包的下劈命中，陪练生命降至 79。窗口变体的陪练仍有 92 点生命。"
    if step == 63: return "窗口变体的下劈命中，陪练也降至 79。四组付出的输入和造成的伤害相同。"
    return "第二刀命中分别在第 62 和 63 步。连段窗口左端从 37 移到 41，令这次接刀晚一个世界步。"

def paint_frame(step, datasets, font):
    canvas = Image.new("RGB",(WIDTH,HEIGHT),"#101c24")
    draw = ImageDraw.Draw(canvas)
    def text(x,y,s,size,color=TEXT,bold=False):
        draw.text((x,y),s,font=font(size,bold),fill=color,anchor="lt")
    text(32,18,"CombatDesigner   /   第三阶段回归",19,ACCENT)
    text(30,49,"首刀接下劈",38,bold=True)
    text(258,61,"四份 Windows 独立包  ·  相同的两次左键输入",21,SOFT)
    text(982,24,"世界步",19,SOFT)
    text(982,49,f"{step:03d}",38,TEXT,True)
    text(1095,57,"同步定格" if step in HELD else "四分之一速",22,AMBER)
    for i,(group,name,left) in enumerate(GROUPS):
        data = datasets[group]
        row = data["rows"][step-1]
        x = 30 + (i%2)*657
        y = 108 + (i//2)*326
        tint = AMBER if group == "window" else ACCENT
        draw.rounded_rectangle((x,y,x+643,y+314),radius=10,fill="#1b2b35")
        text(x+16,y+13,name,23,TEXT,True)
        text(x+435,y+17,f"连段窗口  [{left}, 54)",17,tint)
        body = data["pictures"][step-FIRST].crop((0,0,480,320)).resize((390,260),Image.Resampling.LANCZOS)
        canvas.paste(body,(x+9,y+46))
        tx = x+416
        text(tx,y+65,"实际播放姿态",15,SOFT)
        action = {"light_attack":"横斩","light_follow":"下劈","idle":"待机"}[row["anim"]["action"]]
        text(tx,y+92,f"{action}   第 {row['anim']['logic_frame']} 帧",22,bold=True)
        text(tx,y+147,"该步战斗记录",15,SOFT)
        text(tx,y+175,event_text(step,data["ledger"]),22,tint,True)
        text(tx,y+232,"陪练生命",15,SOFT)
        health = 100 - sum(damage for at,_,damage in data["ledger"]["hits"] if at<=step)
        text(tx,y+257,f"{health}  /  100",23)
    draw.line((30,769,1329,769),fill="#3e555e",width=1)
    text(30,793,commentary(step),21,TEXT)
    return canvas

def render(root, fonts):
    directory = root/"comparison"
    directory.mkdir(exist_ok=True)
    font = font_factory(fonts)
    datasets,inputs = {},{}
    sheet = Image.new("RGB",(1100,426),"#14232b")
    ink = ImageDraw.Draw(sheet)
    ink.text((16,12),"原始录像内的实战步号   /   四组同一画面时点",font=font(22,True),fill=TEXT)
    for index,(group,name,_) in enumerate(GROUPS):
        path,rows,offset,proof = trace_and_video(root,group)
        events = ledger(rows)
        expected = (48,41,63) if group == "window" else (47,40,62)
        assert events["press"] == [4,47] and events["commit"] == [list(expected[:2])]
        assert events["hits"] == [[22,"strike_a",8],[expected[2],"follow_cut",13]]
        pictures = read_recording(path,offset)
        inputs[group] = {**proof,"combo":events,"source_indices_zero_based":{s:offset+s-1 for s in KEYS}}
        datasets[group] = {"rows":rows,"pictures":pictures,"ledger":events}
        ink.text((14,72+index*90),name,font=font(16),fill=AMBER if group=="window" else TEXT)
        for col,step in enumerate(KEYS):
            x,y = 205+col*222,61+index*90
            hud = pictures[step-FIRST].crop((115,320,365,356)).resize((216,31),Image.Resampling.LANCZOS)
            sheet.paste(hud,(x,y+32))
            ink.text((x+15,y),f"世界步 {step}   ·   源帧 {offset+step-1}",font=font(14),fill=SOFT)
    sheet.save(directory/"combo-source-hud.png")
    target = directory/"combo-four-pack.mp4"
    timeline = []
    with tempfile.TemporaryDirectory() as tmp:
        with subprocess.Popen(["ffmpeg","-y","-v","error","-f","rawvideo","-pix_fmt","rgb24","-s",f"{WIDTH}x{HEIGHT}",
                "-r",str(FPS),"-i","pipe:0","-an","-c:v","libx264","-preset","fast","-crf","17",
                "-pix_fmt","yuv420p","-movflags","+faststart",str(Path(tmp)/"combo.mp4")], stdin=subprocess.PIPE) as enc:
            for step in range(FIRST,LAST+1):
                count = HELD.get(step,4)
                frame = paint_frame(step,datasets,font)
                if step==47: frame.save(directory/"combo-second-press.png")
                pixels = frame.tobytes()
                for raw in repeat(pixels,count): enc.stdin.write(raw)
                timeline.append({"world_step":step,"shown_for_output_frames":count})
            enc.stdin.close()
            if enc.wait(): raise RuntimeError("四格视频编码失败")
        target.write_bytes((Path(tmp)/"combo.mp4").read_bytes())
    info = probe(target)
    frames = sum(t["shown_for_output_frames"] for t in timeline)
    assert int(info["streams"][0]["nb_frames"]) == frames and info["streams"][0]["r_frame_rate"]=="60/1"
    boundaries = accumulate([0]+[t["shown_for_output_frames"] for t in timeline])
    for item,idx in zip(timeline,boundaries): item["first_output_frame_zero_based"] = idx
    decoded_checks = []
    for step in KEYS:
        index = timeline[step-FIRST]["first_output_frame_zero_based"]
        pixels = subprocess.check_output(["ffmpeg","-v","error","-i",str(target),"-vf",f"select=eq(n\\,{index})",
            "-frames:v","1","-f","rawvideo","-pix_fmt","rgb24","pipe:1"])
        decoded = Image.frombytes("RGB",(WIDTH,HEIGHT),pixels)
        mean = ImageStat.Stat(ImageChops.difference(decoded,paint_frame(step,datasets,font))).mean
        assert max(mean) < 3, "编码后的定格画面与所选世界步不符"
        decoded_checks.append({"world_step":step,"output_frame_zero_based":index,"mean_absolute_error_RGB_0_to_255":mean})
    report = {"passed":True,"lane":"combo","fps":FPS,"frame_mapping":"World steps use the in-game HUD. Source frame zero is the first decoded picture.",
        "inputs":inputs,"output":{"video":target.name,"sha256":digest(target),"ffprobe":info,"timeline":timeline,
        "decoded_keyframes":decoded_checks}}
    (directory/"combo-four-pack.json").write_text(json.dumps(report,ensure_ascii=False,indent=2)+"\n",encoding="utf-8")
    print(target, f"{frames} frames / {FPS} fps")

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--evidence",type=Path,default=EVIDENCE)
    parser.add_argument("--fonts",type=Path,default=Path("C:/Windows/Fonts"))
    args = parser.parse_args()
    render(args.evidence.resolve(),args.fonts)
