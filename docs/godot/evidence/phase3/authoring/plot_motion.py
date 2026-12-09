"""Render the measured phase-three paths in runtime.json (Pillow, Windows)."""
import json
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

folder = Path(__file__).resolve().parent
rows = json.loads((folder / "runtime.json").read_text(encoding="utf-8"))["steps"]
im = Image.new("RGB", (1500, 638), "#f8fafb")
draw = ImageDraw.Draw(im)
font_dir = Path("C:/Windows/Fonts")
fonts = {size: ImageFont.truetype(str(font_dir / "msyh.ttc"), size) for size in (16, 18, 22, 28, 34)}
text = "#1b3444"
grid = "#d8e2e7"
blue, red, violet, gold = "#146a93", "#bf4e3c", "#7245a4", "#826519"
draw.text((45,22), "战斗位移实测", font=fonts[34], fill=text)
draw.text((45,75), "每个点来自一次固定世界步结束后的角色实际位置。向前为正，地面与墙体由 Jolt 解算。", font=fonts[22], fill=text)


def panel(left, title, max_y, y_step, series):
    x0, x1, y0, y1 = left + 60, left + 650, 177, 435
    steps = 16
    draw.text((left,125), title, font=fonts[28], fill=text)
    def position(i, value):
        return x0 + (x1-x0)*i/steps, y1 - (y1-y0)*value/max_y
    for k in range(round(max_y/y_step)+1):
        y = position(0, k*y_step)[1]
        draw.line((x0,y,x1,y), fill=grid)
        draw.text((x0-8,y), f"{k*y_step:.1f}", font=fonts[16], fill=text, anchor="rm")
    for i in range(0,steps+1,2):
        x = position(i,0)[0]
        draw.text((x,y1+8), str(i), font=fonts[16], fill=text, anchor="mt")
    draw.text((x1,y1+35), "世界步", font=fonts[18], fill=text, anchor="rt")
    draw.text((left+4,y0-3), "米", font=fonts[16], fill=text)
    for j, (key, label, color) in enumerate(series):
        pts = [position(0,0)] + [position(r["step"], -r["actual_z"]) for r in rows[key][:steps]]
        draw.line(pts, fill=color, width=3)
        for x,y in pts[1:]:
            draw.ellipse((x-2,y-2,x+2,y+2), fill=color)
        x, y = left + (j%2)*310, 510 + (j//2)*36
        draw.line((x,y+12,x+32,y+12),fill=color,width=4)
        draw.text((x+42,y),label,font=fonts[18],fill=text)


panel(50, "40 帧校准招式 · [2,10) 内前进 0.80 米", 1, 0.2, [
    ("free","空地／设计曲线",blue), ("wall","墙前，第 7 步起受阻",red),
    ("frozen","第 6～7 步顿帧",violet), ("interrupted","第 5 步末强制受击",gold)
])
panel(790, "16 帧闪避 · 累计关键点变化", 2.5, 0.5, [
    ("dodge_original","原曲线，第 8 步 1.20 米",blue),
    ("dodge_midpoint","改后，第 8 步 0.60 米",red)
])
draw.text((50,592), "闪避两版第 16 步均抵达 2.40 米，无敌覆盖行为帧 0～5。墙前实走 0.4794 米，详情见同目录逐步记录。", font=fonts[18],fill=text)
im.save(folder/"motion-paths.png")
