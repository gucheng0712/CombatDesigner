# P10-04b · 刺客连招试玩记录

2026-12-17，macOS arm64，Apple M4，GD-SNG 4.8.rc.custom_build.a98fd89c1，基于 `godot@3bdfd6f3` 的工作区。战斗按 60 Hz 运行。该版本覆盖 P10-01 至 P10-04b。P10-05 的完整通关与演出调优、P10-06 的双平台包和真人验收仍在后续计划中。

[观看 36.4 秒实机演示](assassin.mp4) · [试玩操作](../../../../combat-designer/samples/freestyle/README.md) · [阶段计划](../../第十阶段开发计划.md) · [技能帧表](../../刺客战斗与连招设计.md#timing)

## 演示章节

| 开始时间 | 画面 |
|---|---|
| 00:00.0 | 精英左右连拳开局，原速完成替身、背刺、影舞叶、三脚燕飞腿和里莲华 |
| 00:03.4 | 四分之一速度回看。第一段由 F 启动，第二、三段标注「自动」 |
| 00:15.4 | 同一次挑空后，四种收尾同步对照。每格独立运行到落地恢复，结束较早的画面保留末帧 |
| 00:23.4 | V 固定训练靶，WASD 绕背，1 潜行，再按 1 木叶旋风 |
| 00:28.8 | 同一组左右连拳。Iris 格挡第一拳，弹反第二拳后逆刃。刺客用替身换位，再以旋踢打断 |
| 00:32.9 | 开启 HUD，原速回看输入、剩余内力和伤害 |

Godot MovieWriter 录制 8 次独立运行。录制脚本给 [flow_trial](../../../../combat-designer/samples/freestyle/flow_trial.gd) 发送按键及鼠标按下、松开事件。伤害、控制、命中和世界步来自游戏。慢放、分屏、字幕与画面裁剪在导出后完成。成片为 1280×720、60 fps、H.264、AAC 双声道，共 2184 帧。已完整解码并抽查各章节。

SHA-256 `6b1fc8528d1e43ee5dd851da801d159dcd1d7f15c2c38633b576732567971456`

## 一次 F 的三次穿梭

按下第一个 F 触发影舞叶，挑空后松开再按一次 F。精英演示中刺客从画面右边出发，斜穿到左边，折返到右边，最后下潜、倒立反踢穿到左边。每段的起止位置在世界坐标和屏幕投影中都要位于目标两侧。伤害判定和第三人阻挡使用实际角色位置。未按左键时三击完成后自然落地，在精英演示中保留 3 点内力。

## 四条收尾实测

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
for test in phase10/{assassin_graph,stealth,air_combo,assassin_presentation,pose,test_trial}_check \
            freestyle/{flow,courtyard}_check phase9/{duel,impact,impact_reaction,editor,impact_editor,play}_check
do
  "$engine" --headless --path combat-designer --fixed-fps 60 --script "res://tests/$test.gd" || exit 1
done
"$engine" --headless --path combat-designer --fixed-fps 60 --script res://tests/phase9/play_check.gd -- \
  --replay="$PWD/docs/godot/evidence/phase9/impact/fixed.json" --no-tips
"$engine" --headless --path combat-designer --fixed-fps 60 -- --reel
```

| 检查 | 通过 | 本次观察 |
|---|---:|---|
| Graph | 92 | 20 个动作。缩短影舞叶离地窗和二段抱摔窗后，边界输入被拒绝，仍能自动接第三段。有效的抱摔输入优先 |
| 入隐与控制 | 62 | 反制第 0、11、12 帧，受阻、AI 记忆位置、背击、唤醒、补刀与八靶转火 |
| 空中连招 | 819 | 两种起手各四条收尾，抓取时间、三次换边、挥空、穿出受阻、扣费、打断及自然落地 |
| HUD、特效和音效 | 163 | 按键数量和伤害统计，胸口投影换侧、鞋尖闪光、残影跟随、落地事件与音效 |
| 姿态 | 238 | 替身位置、三脚轨迹、双腿长度、抱腰与倒悬、头盔触地、翻身与 Timeline 回跳 |
| Editor Test | 39 | 直撞对照，G、Shift+G、F6、F7、F8 和 Trace |
| 演武庭 | 709 + 99 | 20 次切职、重开、训练、Iris 回放 |
| 第九阶段 | 107 + 36 + 29 + 95 + 53 + 49 | 精英对决、受击、镜头、Editor 与场景操作 |
| Iris 固定输入 | 50 | 41 次输入、30 条接触，第 1132 步胜利，剩余 88 HP |

六组第十阶段测试共 1413 项。Iris 单靶 `--reel` 在改动前后都于第 428 步完成，14 击清场。有限生命八靶回放 23 击。所有列出的用例均通过。

## 重录

macOS 上设置 `ff` 为含 drawtext、libx264 的 FFmpeg 可执行文件，默认从 PATH 查找 ffmpeg。字体默认使用 Hiragino Sans GB，可用 `MOVIE_FONT` 指向其他中文字体。运行下列命令会重录并替换本目录的 MP4，原始 AVI 和中间剪辑留在被忽略的 `build/phase10/` 中。

```bash
export engine="$PWD/../GD-SNG/bin/godot.macos.editor.arm64"
python3 tools/phase10/movie.py
```


另录 14.4 秒穿梭演示时，运行 `python3 tools/phase10/movie.py --passes`。结果放在 `build/phase10/assassin-passes.mp4`。前 3 秒为固定镜头原速，接下来 8 秒为同一段的四分之一速度，最后回到实战镜头演示里莲华。固定镜头只改变录制视角，第二次 F 之后无任何输入。
