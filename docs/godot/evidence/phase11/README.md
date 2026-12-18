# 第十一阶段 · 战斗法师验收

[战斗与连招设计](../../战斗法师战斗与连招设计.md) · [阶段计划](../../第十一阶段开发计划.md) · [初版记录](validation.json)

<a id="phase11-checks"></a>

## P11-07 · 2026-12-18 技术验收

基于 `godot@d91b38cf` 复跑原有 46 组、6030 项检查，再对修复后的工作区运行完整回归。新增 [71 项编织检查](../../../../combat-designer/tests/phase11/mage_weave_check.gd)和 [11 项 HUD 与实际输入检查](../../../../combat-designer/tests/phase11/mage_response.gd)。共 **47 组、6112 项通过，0 失败**。[逐组结果](acceptance-checks.json)

| 核对内容 | 结果 |
|---|---|
| 三职业实战 | 逐条比对录制时的战斗事件和结算。法师 971 步、88 HP，剑士 1132 步、88 HP，刺客 970 步、100 HP。三段 MP4 的 SHA-256 均与录制记录一致 |
| 法师操作 | 编织、四属性、地面、空战和完整对局五条路线均另用键盘与鼠标事件重放，动作与结算一致 |
| 编织 | 56 种配方覆盖 15 个法术本体。旧版在新增检查中有 6 项失败。修复后，单体法术击杀不转靶，范围推退分别远离施法者。另验证了成形前中断、区域边界、延迟架势和脆化消耗 |
| HUD | 完美招架显示「硬直」，架势归零才显示「失衡」。训练场验证 F 格挡、F 弹反、右键弹反和 2 替身术。编织期间 E 变灰，保留剩余外放时间 |
| Editor | 赤贯伤害 24 → 25 → 24，弦月接赤贯的优先级 33 → 34 → 33。保存、重载后，修改前后的 971 步 Trace 逐字节相同，40 次接触全部定位成功 |
| 制作回放 | 重新建立赤贯六条轨道、三条轻重派生和两条命中后战纹派生。恢复后的 Behavior Graph 共 36 个动作、145 条规则，revision 与原资源一致 |

从仓库根目录运行下列命令。每条命令都使用工作区的独立副本，日志保存在 `build/phase11/`。第一条统计主回归，后两条单独检查 Editor，不重复计数。第三条需要 macOS 图形环境，仅保留检查用截图。

```bash
engine="$PWD/../GD-SNG/bin/godot.macos.editor.arm64"
python3 tools/phase11/check_combat.py "$engine"
bash tools/phase11/check_editor.sh "$engine"
python3 tools/phase11/record_editor.py --godot "$engine" --check-only
```

## 2026-12-18 · 三职业完整实战

三场都从玩家 100 HP、精英魔像 450 HP 开始。下列影片保留 P11-06e 版本的 HUD，招架时头顶的旧提示请以本轮修正为准。Godot MovieWriter 录制可玩场景，演示脚本负责输入，战斗系统判定命中和胜负。每场保留 HUD、原声和胜利画面，全程原速，无中途剪切。各自从 F5 启动后的默认剑士训练场进入。

| 完整视频 | 复现 | 观察点 | 结算 |
|---|---|---|---|
| [战斗法师 · 17.68 秒](duel-mage.mp4) | K → Y | 1.9–4.1 秒前压折镜、追月、土弹反弹、穿步赤贯。8.6 秒风弹续空，14.5 秒水弹定身后流星坠碎冰 | 第 971 步，剩 88 HP |
| [剑士 · 20.35 秒](duel-iris.mp4) | B → P | 7–10.7 秒挑空追身、空中三斩、踩敌续空、下砸接爆发 | 第 1132 步，剩 88 HP |
| [刺客 · 17.65 秒](duel-assassin.mp4) | J → B → P | 1.3–3.5 秒替身换位、背刺、飞燕腿三段穿梭接里莲华。11.4 秒第二段后提前抱摔，最后一次打满三段 | 第 970 步，剩 100 HP |

[法师实战输入](../../../../combat-designer/samples/freestyle/mage_final_route.gd) · [反制与落地续连](../../战斗法师战斗与连招设计.md#反制与落地续连) · [回归、接触记录与视频校验](final-checks.json)

### 在 Editor 里分开看枪刃和炫纹

1. 在 Godot Editor 打开 `samples/freestyle/mage.tres`，从 Test 试招进入，按 **Y** 播放整场。**F6** 暂停，**F7** 单步，**F8** 导出 Trace。双人回放保存最近 1500 步，本场共 971 步。
2. 在 Behavior Graph 的 Trace 勾选「关键接触」，选第 178 步旋月，点「攻击段」定位实际攻击段。再选第 182 步土炫纹。两次接触对应不同的 Combat Timeline，飞弹命中时法师仍在旋月中。
3. 在「双人连段」选择「F8 实战 · 首次命中」或「F8 实战 · 末次命中」。前后拖动查看双方实战姿势和相对位置，彩色标记表示飞弹位置。可在第 516 步和 869 步查看风弹、水弹。同一动作或 Graph 修改后请重新试招并导出，避免新旧版本混用。

新增四条规则。折镜 → 追月使用 `pursuit [9,23)`，穿步 → 赤贯使用 `rebound [12,24)`，流星坠 → 点星 / 穿步使用 `landing [21,34)`。帧区间包含起点，不含终点。

P11-06e 录制时，46 组回归共 6030 项检查通过。三场 MovieWriter 录制的接触记录分别与 headless 一致，法师五条路线另用键鼠事件重放核对。三段 MP4 完整解码，均为 1080p60、H.264、AAC 48 kHz 双声道，综合响度 −18.5 至 −18.4 LUFS。

单独运行 `--editor --script` 时，退出会报告资源释放警告，空脚本也可复现。在隔离副本用正常的 `--headless --editor` 启动插件，逐一定位 40 次接触，复核三枚空中飞弹命中前后的双人回放，正常退出无警告。

## 完美招架、炫纹穿插与撞墙回弹

| 观察点 | 在演武庭复现 |
|---|---|
| 剑士完美招架使魔像大幅后仰，逆刃命中后留在身前 | B → P，或右键弹反后左键逆刃、再接三斩 |
| 法师招架截断攻击，前压折镜转追月，空中推掌发射土炫纹 | K → Y |
| 侧星后摇中 E 改发火弹，穿步接近 | K → I，第 216 步输入 E |
| 重击前摇第 8 帧按 E，撤杖推掌，水弹冻结后接断环 | K → I，第 422 步输入 E |
| 火弹击退后撞石墩，魔像弹回，再出枪 | K → Y，第 252 步火弹命中 |
| 前排撞到后排，第三只撞墙后依次弹回 | K → T，轻轻重 → E |

[穿插与续连测试](../../../../combat-designer/tests/phase11/mage_insert.gd) · [火炫纹测试](../../../../combat-designer/tests/phase11/mage_fire.gd) · [发射动作测试](../../../../combat-designer/tests/phase11/mage_cast_pose.gd)

## 历次验证记录

旧版演示已清理。以下 JSON 保留各轮测试结果和当时的录制信息，文件名与校验值用于追溯。

| 演武庭操作 | 演示内容 | 验证记录 |
|---|---|---|
| K → U | 挑空、追月、空中三枪、炫纹与流星坠 | [P11-06a 至 P11-06c](air-checks.json) |
| K → I | 地面枪术、进退变化与反制 | [第三轮](ground-checks.json) |
| K → O | 火、水、风、土炫纹命中效果 | [第二轮](chaser-checks.json) |
| K → P | 符文生成、编织与外放 | [第一轮](response-checks.json) · [初版](validation.json) |

[实战评审与改版](../../战斗法师实战评审与改版.md) · [手动连招](../../战斗法师战斗与连招设计.md#空中枪术)

## 本地复现

在仓库根目录执行。下例使用相邻的 GD-SNG，并将 Editor 设置、用户数据和录制中间文件放到 build 下。使用其他安装时改为本机的 Godot 和 FFmpeg 路径。编辑器回放脚本使用 macOS Editor 的目录结构，慢放字幕使用系统的 Hiragino Sans GB 字体。

```bash
engine="$PWD/../GD-SNG/bin/godot.macos.editor.arm64"
ffmpeg="$(command -v ffmpeg)"
mkdir -p build
take="$(mktemp -d "$PWD/build/phase11-take.XXXXXX")"
mkdir -p "$take/home"
export HOME="$take/home"
"$engine" --headless --editor --import --path combat-designer
for test in mage_check mage_editor mage_duel mage_response mage_chaser mage_chaser_duel mage_ground mage_ground_duel mage_air mage_air_duel; do
  "$engine" --headless --path combat-designer --fixed-fps 60 \
    --script "res://tests/phase11/$test.gd" || exit 1
done
"$engine" --headless --path combat-designer --fixed-fps 60 \
  --script res://tests/phase11/mage_duel.gd -- --manual

cp -R combat-designer "$take/game"
printf '[display]\nwindow/size/viewport_width=1920\nwindow/size/viewport_height=1080\n' > "$take/game/override.cfg"
"$engine" --headless --editor --import --path "$take/game"
```

### 复现三职业完整实战

沿用上面的 1080p 工程副本和环境变量。脚本会检查对局结果和编码后的帧数，三段成片写入 `$take`。

```bash
for test in mage_insert mage_cast_pose mage_fire mage_return mage_final_editor mage_final_duel; do
  "$engine" --headless --path combat-designer --fixed-fps 60 \
    --script "res://tests/phase11/$test.gd" || exit 1
done
"$engine" --headless --path combat-designer --fixed-fps 60 \
  --script res://tests/phase11/mage_final_duel.gd -- --manual
for role in mage iris assassin; do
  driver=role_duel
  if [ "$role" = mage ]; then driver=mage_final_duel; fi
  mkdir -p "$take/$role"
  "$engine" --path "$take/game" --fixed-fps 60 --write-movie "$take/$role/fight.avi" \
    --script "res://tests/phase11/$driver.gd" -- --movie "--$role" \
    > "$take/$role/shoot.log" 2>&1 || exit 1
done
python3 tools/phase11/render_duels.py "$take" --ffmpeg "$ffmpeg"
```

### 复现空中枪术

使用上方的 1080p 工程副本。三次录制的 START 均为 4。第一段保留 HUD，后两段使用 F1 隐藏 HUD。

```bash
"$engine" --headless --path combat-designer --fixed-fps 60 \
  --script res://tests/phase11/mage_air_duel.gd -- --manual
"$engine" --headless --path combat-designer --fixed-fps 60 \
  --script res://tests/phase11/mage_air_duel.gd -- --manual --fire
"$engine" --path "$take/game" --fixed-fps 60 --write-movie "$take/air.avi" \
  --script res://tests/phase11/mage_air_duel.gd -- --movie
"$engine" --path "$take/game" --fixed-fps 60 --write-movie "$take/air-clean.avi" \
  --script res://tests/phase11/mage_air_duel.gd -- --movie --clean
"$engine" --path "$take/game" --fixed-fps 60 --write-movie "$take/air-fire.avi" \
  --script res://tests/phase11/mage_air_duel.gd -- --manual --fire --movie --clean
python3 tools/phase11/render_air.py "$take/air.avi" "$take/air-clean.avi" \
  "$take/air-fire.avi" "$take/mage-air.mp4" --ffmpeg "$ffmpeg"
```

### 复现地面枪术

使用上方的 1080p 工程副本。三段慢放从同一份 AVI 裁切。

```bash
"$engine" --headless --path combat-designer --fixed-fps 60 \
  --script res://tests/phase11/mage_ground_duel.gd -- --manual
"$engine" --path "$take/game" --fixed-fps 60 --write-movie "$take/ground.avi" \
  --script res://tests/phase11/mage_ground_duel.gd -- --movie
python3 tools/phase11/render_ground.py "$take/ground.avi" "$take/mage-ground.mp4" --ffmpeg "$ffmpeg"
```

### 旧版对照和 Editor 录制

三职业完整实战不依赖旧录像。单独录制 Editor 可运行以下命令。旧版分屏使用特定版本的时间点和字幕，复现时请使用对应的工程副本，并将 archive 指向本地历史素材目录。

```bash
python3 tools/phase11/record_editor.py --godot "$engine" --ffmpeg "$ffmpeg" --output "$take"
"$engine" --path "$take/game" --fixed-fps 60 --write-movie "$take/fight.avi" \
  --script res://tests/phase11/mage_duel.gd -- --movie
python3 tools/phase11/render_duel.py "$take/fight.avi" "$take/mage-duel.mp4" --ffmpeg "$ffmpeg"
```

如录制日志中 `START` 与 4 不同，给最后一行增加 `--start` 和该数字。两段制作录像通过独立项目副本保存，原工程不参与录制脚本的写入。

### 复现炫纹对照

上方的 fight.avi 用于第 3 组。复用相同工程副本，保留 P10 的 duel.mp4 和第一轮的 mage-response.mp4 作为时间基准。

```bash
"$engine" --headless --path combat-designer --fixed-fps 60 \
  --script res://tests/phase11/mage_chaser_duel.gd -- --manual
"$engine" --path "$take/game" --fixed-fps 60 --write-movie "$take/chasers.avi" \
  --script res://tests/phase11/mage_chaser_duel.gd -- --movie
python3 tools/phase11/render_chasers.py "$take/chasers.avi" "$take/fight.avi" \
  "$take/mage-chasers.mp4" --ffmpeg "$ffmpeg" \
  --phase10-duel "$archive/duel.mp4" --previous-response "$archive/mage-response.mp4"
```

### 第一轮对照的录制方法

使用第一轮工程副本，保留初版 MP4 作为左侧输入。先录完第一轮 mage_duel.gd 的 fight.avi，再执行以下命令。当前代码改变了击退距离，不能用旧版字幕描述新结果。

```bash
"$engine" --headless --path combat-designer --fixed-fps 60 --script res://tests/phase11/mage_response.gd
"$engine" --path "$take/game" --fixed-fps 60 --write-movie "$take/responses.avi" \
  --script res://tests/phase11/mage_response.gd -- --movie
python3 tools/phase11/render_response.py "$archive/mage-duel.mp4" \
  "$take/fight.avi" "$take/responses.avi" "$take/mage-response.mp4" --ffmpeg "$ffmpeg"
```

如两次录制的开场步不同，用 `--start` 指定对决的 START，用 `--takes` 依次传入三个 TAKE 的起始帧。
