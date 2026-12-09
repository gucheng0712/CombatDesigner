"""Plot C3 using exported collision.json. Requires Python and Matplotlib."""
import argparse
import json
from pathlib import Path

import matplotlib

matplotlib.use("Agg")
from matplotlib import font_manager, pyplot as plt
from matplotlib.lines import Line2D
from matplotlib.patches import Circle, FancyBboxPatch, Patch, Rectangle


def view(proof, name):
    return next(c["actual"] for c in proof["checks"] if c["description"] == name)


def shape(row, kind, actor):
    return next(s for s in row["shapes"] if s["kind"] == kind and s["actor"] == actor)


def x_y(v):
    return v[0], v[1]


PALETTE = {
    "actual": "#176cac",
    "expected": "#b76a10",
    "attack": "#ce5847",
    "hurt": "#138971",
    "ink": "#172e43",
    "muted": "#577088",
    "grid": "#dfe6ec",
    "purple": "#6f4ea0",
}


def decorate(ax, title):
    ax.set_title(title, loc="left", pad=13, fontsize=14, fontweight="bold")
    ax.set_xlim(-2.65, 2.65)
    ax.set_ylim(0.45, 3.18)
    ax.set_aspect("equal", adjustable="box")
    ax.set_xticks([-2, -1, 0, 1, 2])
    ax.set_yticks([0.5, 1, 1.5, 2, 2.5, 3])
    ax.set_xlabel("世界 X（米）")
    ax.set_ylabel("世界 Y 高度（米）")
    ax.grid(visible=True, color=PALETTE["grid"], linewidth=0.75)
    ax.set_axisbelow(True)
    for spine in ax.spines.values():
        spine.set_color("#c7d2de")


def volumes(ax, row):
    for kind, actor, color in [("attack", "source", "attack"), ("hurt", "target", "hurt")]:
        sample = shape(row, kind, actor)
        ax.add_patch(Circle(x_y(sample["pos"]), sample["radius"], edgecolor=PALETTE[color],
                            facecolor=PALETTE[color] + "28", linewidth=2.2, zorder=5))


def note(ax, label, at, offset, align="center"):
    ax.annotate(label, x_y(at), xytext=offset, textcoords="offset points", ha=align,
                va="center", fontsize=9, color=PALETTE["ink"], zorder=7,
                bbox=dict(facecolor="white", edgecolor="none", pad=1, alpha=0.82))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("json", type=Path)
    parser.add_argument("png", type=Path)
    args = parser.parse_args()
    data = json.loads(args.json.read_text(encoding="utf-8-sig"))
    wall = view(data, "实际运动受墙截断")
    reset = view(data, "瞬移后从新起点取样并标记断点")
    font = next((f.name for f in font_manager.fontManager.ttflist
                 if f.name in ("Microsoft YaHei", "Noto Sans CJK SC", "SimHei")), None)
    if not font:
        raise SystemExit("Install Microsoft YaHei or Noto Sans CJK SC to render Chinese.")
    plt.rcParams.update({"font.family": font, "axes.unicode_minus": False, "font.size": 10,
                         "text.color": PALETTE["ink"], "axes.labelcolor": PALETTE["muted"],
                         "xtick.color": PALETTE["muted"], "ytick.color": PALETTE["muted"]})
    fig, axes = plt.subplots(1, 2, figsize=(12.5, 5.4), dpi=165)
    fig.subplots_adjust(left=0.072, right=0.98, top=0.80, bottom=0.23, wspace=0.20)
    fig.text(0.065, 0.92, "三维碰撞验收 · 受阻与瞬移", size=21, fontweight="bold")
    fig.text(0.066, 0.864, "C3   /   GD-SNG 固定物理步采样   /   X–Y 剖面，坐标与半径均按米等比绘制",
             color=PALETTE["muted"], size=10.5)
    left, right = axes
    decorate(left, f"墙体截断　｜　世界步 {wall['step']}")
    decorate(right, f"瞬移断点　｜　世界步 {reset['previous_step']} → {reset['step']}")
    wall_center, dims = wall["wall"]["center"], wall["wall"]["size"]
    left.add_patch(Rectangle((wall_center[0]-dims[0]/2, wall_center[1]-dims[1]/2),
                             dims[0], dims[1], color="#45566d", alpha=0.42))
    c = wall["capsule"]
    cx, cy = x_y(c["center"])
    radius, height = c["radius"], c["height"]
    left.add_patch(FancyBboxPatch((cx-radius, cy-height/2), radius*2, height,
                                  boxstyle=f"round,pad=0,rounding_size={radius}",
                                  linewidth=1.3, edgecolor=PALETTE["actual"],
                                  facecolor=PALETTE["actual"]+"11", zorder=3))
    path = wall["paths"]["source"]
    before, expected, reached = path["points"][0], path["expected"], path["actual"]
    left.plot([before[0], expected[0]], [before[1], expected[1]], color=PALETTE["expected"],
              linestyle=(0, (3, 2)), linewidth=2.5, zorder=2)
    left.plot([p[0] for p in path["points"]], [p[1] for p in path["points"]],
              color=PALETTE["actual"], linewidth=3.4, zorder=4)
    left.scatter(*x_y(before), s=28, c=PALETTE["actual"], zorder=5)
    left.scatter(*x_y(expected), s=39, marker=">", c=PALETTE["expected"], zorder=5)
    left.scatter(*x_y(reached), s=31, c=PALETTE["actual"], zorder=5)
    note(left, f"起点 {before[0]:+.2f}", before, (0, -14))
    note(left, f"实际 {reached[0]:+.2f}", reached, (-11, -14))
    note(left, f"预期 {expected[0]:+.2f}", expected, (0, -14))
    note(left, "墙", [wall_center[0], 2.9], (0, 0))
    volumes(left, wall)
    note(left, "目标", shape(wall, "hurt", "target")["pos"], (0, 16))
    old = reset["previous_source_position"]
    new = shape(reset, "break", "source")["pos"]
    right.scatter(*x_y(old), s=65, facecolors="none", edgecolors=PALETTE["muted"],
                  linewidth=1.4, zorder=5)
    note(right, f"上一步 {old[0]:+.2f}", old, (0, -15))
    right.scatter(*x_y(new), s=74, marker="x", color=PALETTE["purple"], linewidth=2.5, zorder=6)
    note(right, f"新起点 {new[0]:+.2f}", new, (0, -15))
    volumes(right, reset)
    note(right, "目标", shape(reset, "hurt", "target")["pos"], (0, 16))
    note(right, "本步攻击区", shape(reset, "attack", "source")["pos"], (0, 16))
    legend = [Line2D([], [], color=PALETTE["expected"], linestyle="--", linewidth=2, label="预期位移"),
              Line2D([], [], color=PALETTE["actual"], linewidth=3, label="实际位移"),
              Patch(edgecolor=PALETTE["attack"], facecolor=PALETTE["attack"]+"28", label="攻击区"),
              Patch(edgecolor=PALETTE["hurt"], facecolor=PALETTE["hurt"]+"28", label="目标受击区"),
              Line2D([], [], linestyle="", marker="x", color=PALETTE["purple"], markersize=8,
                     markeredgewidth=2, label="轨迹断点")]
    fig.legend(handles=legend, loc="lower center", bbox_to_anchor=(0.5, 0.085),
               ncols=len(legend), frameon=False, columnspacing=2.2)
    fig.text(0.5, 0.053,
             f"墙厚 {dims[0]:.2f} 米，角色实体半径 {radius:.2f} 米。"
             f"墙后目标收到 {len(wall['contacts'])} 次接触；瞬移跨过目标的两点之间收到 {len(reset['contacts'])} 次接触。",
             ha="center", color=PALETTE["muted"], size=9.8)
    args.png.parent.mkdir(exist_ok=True, parents=True)
    fig.savefig(args.png, facecolor="white")
    plt.close(fig)


if __name__ == "__main__":
    main()
