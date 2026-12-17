"""Record two ordinary 450 HP duels and one alternate input at step 262."""
import argparse
import json
import subprocess

from movie import ROOT, ENGINE, OUT, WHITE, BLUE, PINK, INK, assemble, bar, footage, segment, sound, title

CAP = OUT / "duel"
VIDEO = OUT / "duel.mp4"
GOLD = "0xffc478"
MUTED = "0xb8c3db"
# The driver enters the scene, selects the mode, then samples input. Thus
# world step 1 is AVI frame 3. All on-screen numbers come from that run.
START = 3
IRIS = [
    (1, "正面迎击", "直撞将至，右键弹反，左键逆刃"),
    (116, "借墙追击", "魔像撞上石墩，贴近补出三剑"),
    (205, "再接直撞", "第一次被击中，下一拳弹反回击"),
    (340, "蓄势重击", "滑出攻击范围，等它落拳后挑空"),
    (430, "空中追击", "踩敌再起，第二轮连斩后下砸"),
    (570, "折潮回锋", "消耗五格蓄力，折潮穿刺再回身斩击"),
    (688, "回身横扫", "长按右键，守住扇形攻击"),
    (764, "左右连拳", "挡住第一拳，松开再按，弹反第二拳"),
    (873, "逆刃击退", "魔像被推远，留意下一次落点"),
    (953, "跃进重砸", "滑步避开落点，挑空后追击"),
    (1132, "剑士胜利", "18.87 秒     /     剩余 88 HP"),
]
ASSASSIN = [
    (1, "替身换位", "直撞将至，按 2 接拳，换到背后"),
    (90, "背刺挑空", "左键背刺，按 F 影舞叶，再按 F 穿梭"),
    (174, "三段抱摔", "里莲华落地，内力耗尽"),
    (232, "短刀回内", "第二刀命中后向前错步，避开直撞"),
    (287, "重击蓄势", "趁蓄力打满三刀，回复 5 点内力"),
    (342, "绕背潜行", "按 1 入隐，再按 1 木叶旋风"),
    (406, "回身横扫", "短刀唤醒魔像，错步退到扇形外"),
    (518, "左右连拳", "替身接第一拳，背刺截断第二拳"),
    (602, "二段收尾", "折返后左键抱摔，落在起跳侧"),
    (700, "拉开距离", "补一刀，错步后撤，引出跃进重砸"),
    (788, "闪过落点", "穿到背后，潜行、背刺再补一刀"),
    (880, "空中追击", "三段穿梭，里莲华砸地终结"),
    (970, "刺客胜利", "16.17 秒     /     剩余 100 HP"),
]


def capture():
    for route in ("iris", "assassin", "greedy"):
        subprocess.run([ENGINE, "--path", ROOT / "combat-designer", "--fixed-fps", "60",
                        "--write-movie", CAP / f"{route}.avi", "--script", "res://tests/phase10/duel_check.gd",
                        "--", "--movie", f"--case={route}", f"--evidence-dir={CAP}"], check=True)


def window(start, stop):
    return f"between(n,{start-1},{stop-2})"


def changes(rows, index):
    values = [(r[0], r[index]) for j, r in enumerate(rows) if not j or rows[j-1][index] != r[index]]
    for j, (at, value) in enumerate(values):
        yield value, window(at, values[j+1][0] if j+1 < len(values) else 2000)


def duel(index, role, seconds):
    data = json.loads((CAP / f"{role}.json").read_text())
    rows = data["values"]
    iris = role == "iris"
    tint, name, resource, cap = (BLUE, "单手剑剑士    IRIS", "蓄力", 5) if iris else (PINK, "刺客", "内力", 10)
    cues = IRIS if iris else ASSASSIN
    if rows[0][1:3] != [100, 450] or data["step"] != cues[-1][0] or data["result"] != "win":
        raise ValueError("The captions no longer match the duel. Review contacts and revise the edit.")
    layers = [footage(START, 1, "scale=1280:720:out_range=tv"),
              bar(0, 0, 1280, 62), bar(0, 655, 1280, 65),
              title(name, 32, 13, 23, tint), title("精英魔像", "w-tw-32", 13, 23, GOLD),
              bar(32, 45, 438, 6, "0x383650"), bar(810, 45, 438, 6, "0x383650"),
              title(f"0{index-10}     /     原速对决", "(w-tw)/2", 20, 20, WHITE),
              bar(31, 677, 4, 23, tint), title(resource, 969, 677, 19, MUTED)]
    for i, x, align, color, total in [(1, 32, "470-tw", tint, 100), (2, 810, 810, GOLD, 450)]:
        for amount, when in changes(rows, i):
            layers.append(title(f"{amount} / {total} HP", align, 16, 17, WHITE, when))
            if amount:
                width = round(438 * amount / total)
                layers.append(bar(x if i == 1 else 1248-width, 45, width, 6, color) + ":enable='" + when + "'")
    for i in range(cap):
        layers.append(bar(1024+i*(180//cap), 681, 180//cap-3, 12, "0x43425b"))
    for amount, when in changes(rows, 3):
        layers.append(title(str(amount), "1248-tw", 676, 20, tint, when))
        if amount:
            layers.append(bar(1024, 681, amount*(180//cap)-3, 12, tint) + ":enable='" + when + "'")
    for i in range(1, cap):
        layers.append(bar(1024+i*(180//cap)-3, 681, 3, 12, INK))
    for i, (step, move, detail) in enumerate(cues):
        when = window(step, cues[i+1][0] if i+1 < len(cues) else 2000)
        layers += [title(move, 52, 675, 24, tint, when),
                   title(detail, 228, 677, 21, WHITE, when)]
    segment(index, ["duel/" + role], ",".join(layers), sound(START, 1), seconds)


def pair(index, names, start, speed, seconds, heading, note, captions, colors):
    # Match the trigger frame, preserving each camera and the live hit stop.
    views = []
    for i, name in enumerate(names):
        # Preserve room for the riposte to push the target to the pier.
        crop = "crop=706:644" if name == "iris" else "crop=670:612"
        views.append(footage(START+start-1, speed, crop + ",scale=636:580:out_range=tv", i)
                     + f"[p{i}];")
    deck = [f"[p0][p1]xstack=inputs=2:layout=0_0|644_0:fill={INK},pad=1280:720:0:70:{INK}",
            title(heading, 30, 21, 26), title(note, "w-tw-30", 24, 19, MUTED)]
    for i, ((name, desc), color) in enumerate(zip(captions, colors)):
        left = 644*i
        deck += [bar(left, 65, 636, 5, color), title(name, left+25, 674, 22, color),
                 title(desc, left+166, 676, 19, WHITE)]
    audio = sound(START+start-1, speed) + "[s0];" + sound(START+start-1, speed, 1)
    audio += "[s1];[s0][s1]amix=inputs=2:duration=shortest"
    segment(index, ["duel/"+n for n in names], "".join(views)+",".join(deck), audio, seconds)


def edit():
    pair(10, ["iris", "assassin"], 32, 2, 4.6, "演武庭    /    同一记直撞", "精英魔像    450 HP      ·      1/2 速度",
         [("剑士", "正面弹反，逆刃击退"), ("刺客", "替身绕背，背刺挑空")], [BLUE, PINK])
    duel(11, "iris", 20.5)
    duel(12, "assassin", 17.8)
    pair(13, ["greedy", "assassin"], 229, 4, 4.6, "第二刀命中后，追击还是错步？", "同一场对决    /    第 262 步分支      ·      1/4 速度",
         [("继续出刀", "直撞打断第三刀，损失 12 HP"), ("Shift 错步", "避开直撞，回身继续攻击")], [GOLD, PINK])
    return assemble(10, 14, VIDEO, crf=20)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--reuse", action="store_true", help="Use the recorded AVIs and their matching value logs")
    args = parser.parse_args()
    CAP.mkdir(parents=True, exist_ok=True)
    if not args.reuse:
        capture()
    print(edit())
