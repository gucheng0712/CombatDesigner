# 第十阶段 · 剑士与刺客实战对比

[第十阶段签收录像 · 41 秒](https://github.com/gucheng0712/CombatDesigner/blob/d761f8dc4a6882995ad37ddd5ae8a0d7b95d4e4b/docs/godot/evidence/phase10/duel.mp4) · [操作说明](../../../../combat-designer/samples/freestyle/README.md) · [正式签收](../../第十阶段开发计划.md#phase10-signoff) · [检查结果](checks.txt) · [技能帧表](../../刺客战斗与连招设计.md#timing)

当前实战请看[剑士](../phase11/duel-iris.mp4)和[刺客](../phase11/duel-assassin.mp4)。下表的时间点和逆刃击退效果对应提交 `d761f8dc` 的签收录像。

2026 年 12 月 18 日，负责人确认第十阶段验收通过。演示和回归来自 P10-05d-4 工作区，基于 `godot@f46d2a5e`，使用 macOS arm64、Apple M4 和 GD-SNG 4.8.rc.custom_build.a98fd89c1。未单独组织新一轮真人对照或双平台发行包实机验收。

| 开始时间 | 观察重点 |
|---|---|
| 00:00.00 | 同按 6 再按 P。两边第 20 步接住第一拳。左侧 Iris 格挡后弹反第二拳，右侧刺客用替身换位后背刺、挑空、抱摔 |
| 00:02.98 | Iris 原速全程。逆刃击退，借石墩回弹接三剑。滑步、挑空、踩敌续连、折潮回锋，挡第一拳再弹第二拳 |
| 00:23.33 | 刺客原速全程。三段穿梭抱摔后短刀回内，绕背旋踢，第二次挑空在折返后提前抱摔。最后穿过跳砸，主动潜行并完成致命里莲华 |

两场完整实战均用 **B → P** 进入普通对决，场地和出生点相同，玩家初始 100 HP，精英魔像初始 450 HP。AI 自主选择招式。战斗时钟为 60 Hz，结果仅代表两条固定输入路线。

| 普通对决 | 胜利步数 | 实际时长 | 剩余 HP | 剩余资源 | 接触数 |
|---|---:|---:|---:|---:|---:|
| 单手剑剑士 Iris | 1132 | 18.87 s | 88 | 蓄力 5 / 5 | 30 |
| 刺客 | 970 | 16.17 s | 100 | 内力 1 / 10 | 31 |

[录制驱动](../../../../combat-designer/tests/phase10/finale_check.gd)在可玩场景中启动 P 演示。[独立键鼠回放](../../../../combat-designer/tests/phase10/duel_check.gd)另行复核两条路线，Iris 沿用[第九阶段的 41 次输入](../phase9/impact/fixed.json)，刺客按键见 `SHADOW_INPUTS`。两场都经历直撞、蓄势重击、回身横扫、左右连拳和跃进重砸。

Godot MovieWriter 在 Metal 上录制。原速画面保留从开局到胜利姿态的全过程，HP 与职业资源来自录制时的实际记录。成片为 1920×1080、60 fps、2459 帧，H.264 视频和 48 kHz AAC 双声道音频，True Peak 为 −1.8 dBTP。

SHA-256 `ec70492a205d2392c039cab668d76a525a326e29cdd447d2ecb7c481f9ce64c9`

## 第一次落地之后

- 第 210 步，三段穿梭接里莲华，敌人剩 330 HP，刺客内力为 0。第 244、258 步短刀命中，内力回到 2。
- 键鼠回放另测第 262 步的分支。继续出第三刀时，第 266 步被直撞打断，损失 12 HP，第三刀没有回内。向前错步时，攻击穿过无敌帧。下一轮三刀从 2 回到 7，刚好在蓄势重击前脱身。
- 第 377 步，绕背潜行后用木叶旋风使魔像瘫痪。第 413 步，第一刀唤醒魔像并开始 60 步控制保护。第 565 步替身接第一拳，背刺打断第二拳，第 686 步二段提前抱摔，剩 3 内力。
- 第 717 步补刀后拉开距离，引出跃进重砸。错步穿到落点后侧，背后潜行起手。第 970 步砸地致胜。测试核对倒悬停顿、原地翻倒和退场，结算后战斗时钟停止。
- 反例每 5 步按一次，分别重复普攻、替身术、潜行、错步，或交替输入替身术与普攻。五种模式都在 1200 步内被击败。另测短刀挥空、过窗、Hit Stop 中松开方向、内力上限和替身术失败后的冷却。

## P10-04b 历史基线

[36.4 秒连招视频保留在提交 f46d2a5e](https://github.com/gucheng0712/CombatDesigner/blob/f46d2a5e045e266280a984b5522f577afc3e2967/docs/godot/evidence/phase10/assassin.mp4)。以下四种收尾的伤害、穿梭和消耗在 P10-05c 复测通过。

### 一次 F 的三次穿梭

按下第一个 F 触发影舞叶，挑空后松开再按一次 F。精英演示中刺客从画面右边出发，斜穿到左边，折返到右边，最后下潜、倒立反踢穿到左边。每段的起止位置在世界坐标和屏幕投影中都要位于目标两侧。伤害判定和第三人阻挡使用实际角色位置。未按左键时三击完成后自然落地，在精英演示中保留 3 点内力。

### 四条收尾实测

单靶从背面潜行开局，精英以替身接住第一拳开局。两者都从 5 内力起步，背刺 18、影舞叶 16。下表从挑空成功后比较。最快抓住按首次空中派生提交到双人绑定计算，包含 Hit Stop。视频为便于看清动作，按键略晚于最早可用帧。

| 挑空之后 | 最快抓住 | 空连伤害 | 整套伤害 | 单靶剩余内力 | 精英战剩余内力 |
|---|---:|---:|---:|---:|---:|
| 左键 | 8 步 | 54 | 88 | 1 | 0 |
| F → 斜穿后左键 | 18 步 | 62 | 96 | 1 | 0 |
| F → 折返后左键 | 33 步 | 72 | 106 | 1 | 0 |
| F → 反踢后左键 | 49 步 | 86 | 120 | 1 | 0 |

完整录像里，第 20 步接住第一拳，第 40 步背刺打断连拳，第 60 步挑空。第 79 步只按一次 F 启动燕飞腿，第 87、102、118 步先后命中。第 129 步按左键，扣除最后 3 点内力。第 133 步抓住，第 140 步魔像倒悬，第 153 步头盔首次触地结算 54 点，双方冻结各 5 步。刺客 100 HP，精英从 450 降至 330 HP。

额外测试让第二只魔像在挑空后起拳。三脚后抱摔时，起跳侧的拳在原时机和延后 8 步时都挥空。把第二只魔像移到穿出侧，延后 18 步出拳，可在落地前打断投技。中断后双方自然下落，已付内力不退。直接抱摔在上述场景中都能先落地。另测第三人占据落点、按住 F、重复按键、切靶、停手、缺内力、补刀、贴墙和主动跳砸。

## 自动化复测

从仓库根目录运行。工程导入、测试和录制共用同一 GD-SNG。Editor Test 的改窗对照使用独立资源副本，保留源文件。

```bash
export engine="$PWD/../GD-SNG/bin/godot.macos.editor.arm64"
"$engine" --headless --editor --path combat-designer --import
for test in phase10/{assassin_graph,stealth,air_combo,assassin_presentation,pose,test_trial,duel}_check \
            phase10/{decoy,ground,ground_editor,sky,finale,finale_editor}_check \
            freestyle/{flow,courtyard}_check phase9/{duel,impact,impact_reaction,editor,impact_editor,play}_check phase9/impact_camera
do
  "$engine" --headless --path combat-designer --fixed-fps 60 --script "res://tests/$test.gd" || exit 1
done
"$engine" --headless --path combat-designer --fixed-fps 60 --script res://tests/phase9/play_check.gd -- \
  --replay="$PWD/docs/godot/evidence/phase9/impact/fixed.json" --no-tips
"$engine" --headless --path combat-designer --fixed-fps 60 -- --reel
```

| 检查 | 通过 | 本次观察 |
|---|---:|---|
| Graph | 95 | 20 个动作。缩短影舞叶离地窗和二段抱摔窗后，边界输入被拒绝，仍能自动接第三段。有效的抱摔输入优先 |
| 入隐与控制 | 81 | 反制第 0、11、12 帧，受阻、AI 记忆位置、背击、唤醒、补刀与八靶转火 |
| 空中连招 | 819 | 两种起手各四条收尾，抓取时间、三次换边、挥空、穿出受阻、扣费、打断及自然落地 |
| HUD、特效和音效 | 200 | 按键数量和伤害统计，胸口投影换侧、鞋尖闪光、残影跟随、落地事件与音效 |
| 姿态 | 316 | 替身位置、三脚轨迹、双腿长度、抱腰与倒悬、头盔触地、翻身与 Timeline 回跳 |
| Editor Test | 65 | 直撞对照，G、Shift+G、F6、F7、F8 和 Trace |
| 双职业对决 | 46 | 两场普通对决胜利、第三刀反例、致命投技落地 |
| 替身与地面交锋 | 101 + 48 + 29 | 小木桩落点、同招反制、地面控制与 Editor 预览 |
| 空中预览 | 1522 | 逐步对照四种收尾与中断处理 |
| 实战演示与 Trace | 57 + 92 | 接管、重开、F8 保存，逐步对照关闭 Trace、提示、镜头冲击与声音的结果 |
| 演武庭 | 709 + 99 | 20 次切职、重开、训练、Iris 回放 |
| 第九阶段 | 107 + 36 + 29 + 95 + 53 + 51 + 51 | 精英对决、受击、镜头、Editor 与场景操作 |

以上 22 组共 4701 项通过。另在 Editor 中分别定位剑士 30 次和刺客 31 次关键接触，Timeline 均停在对应攻击段首帧。上面的额外 `--replay` 和 `--reel` 命令供单独复查历史基线，不计入 4701 项。

## 重录

macOS 使用带 drawtext、libx264 的 FFmpeg，默认从 PATH 查找 ffmpeg，也可设置环境变量 `ff`。字体默认使用 Hiragino Sans GB，可用 `MOVIE_FONT` 指向其他中文字体。保持项目本身的视口设置不变，录制时在本地副本里指定 2560×1440。

```bash
export engine="$PWD/../GD-SNG/bin/godot.macos.editor.arm64"
mkdir -p build/phase10
take="$(mktemp -d "$PWD/build/phase10/take.XXXXXX")"
cp -R combat-designer "$take/game"
printf '[display]\nwindow/size/viewport_width=2560\nwindow/size/viewport_height=1440\n' > "$take/game/override.cfg"
"$engine" --headless --editor --path "$take/game" --import
"$engine" --path "$take/game" --fixed-fps 60 --write-movie "$take/fight.avi" \
  --script res://tests/phase10/finale_check.gd -- --movie --evidence-dir="$take"
python3 tools/phase10/finale.py "$take"
```

输出为 `build/phase10/finale.mp4`。同一目录的 `duel.mp4` 可以用 `python3 tools/phase10/duel.py` 生成 P10-05c 旧版对照。要复现当时的动作和输入，请使用提交 `d761f8dc` 的工程与录制脚本。
