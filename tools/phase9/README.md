# 第九阶段复测

从仓库根目录执行。示例使用 macOS arm64、PowerShell 7、Python 3 和同级目录的 GD-SNG。最新结果在[打击感专项](../../docs/godot/evidence/phase9/impact)。[五招版](../../docs/godot/evidence/phase9/arsenal)、[两招修订版](../../docs/godot/evidence/phase9/revision)和第一次[候选版](../../docs/godot/evidence/phase9/candidate)保留作对照，操作说明见[演武庭](../../combat-designer/samples/freestyle/README.md)。

## 工程、录像与战报

```sh
engine="$PWD/../GD-SNG/bin/godot.macos.editor.arm64"
out="$PWD/build/phase9/recheck"
ev="$PWD/docs/godot/evidence/phase9/arsenal"
fixed="$PWD/docs/godot/evidence/phase9/impact/fixed.json"
old="$PWD/docs/godot/evidence/phase9/candidate/play/victory.json"
mkdir -p "$out"
pwsh -NoProfile -File tools/test_windows.ps1 -EngineBin "$(dirname "$engine")" -OutputDirectory "$out/tests"
"$engine" --headless --path combat-designer --fixed-fps 60 -- --reel
python3 tools/phase9/check_editor.py "$engine" "$out/editor" --movie
"$engine" --headless --path combat-designer --fixed-fps 60 --script res://tests/phase9/play_check.gd -- --pier-replay="$old" --evidence-dir="$out/pier"
"$engine" --path combat-designer --fixed-fps 60 --write-movie "$out/edge.avi" --script "$PWD/tools/phase9/pier_view.gd"
"$engine" --headless --path combat-designer --fixed-fps 60 --script res://tests/phase9/play_check.gd -- --replay="$fixed" --no-tips
"$engine" --path combat-designer --fixed-fps 60 --write-movie "$out/duel.avi" --script "$PWD/tools/phase9/impact_view.gd" -- --input="$ev/play/victory.json" --evidence-dir="$out/impact"
"$engine" --path combat-designer --fixed-fps 60 --write-movie "$out/training.avi" --script "$PWD/tools/phase9/impact_view.gd" -- --training
"$engine" --path combat-designer --fixed-fps 60 --write-movie "$out/still.avi" --script "$PWD/tools/phase9/move_view.gd"
"$engine" --path combat-designer --fixed-fps 60 --write-movie "$out/respond.avi" --script "$PWD/tools/phase9/move_view.gd" -- --respond
```

- `impact_view.gd` 按五招版 41 次键鼠输入复现对决，跨版本只比较输入和 30 条接触。新顿帧改变了 Iris 的图修订，严格重放请读本版 `fixed.json`。单独加 `--quiet` 关镜头，或 `--zoom` 开回锋推近，分别输出到不同 AVI。用 `--training` 录制相同世界步输入下的单靶和八靶。要重录旧版画面，给 `--path` 传入从 `52500591` 独立提取、导入后的工程，继续用当前仓库的录制脚本，省略镜头切换参数。
- `duel_check.gd` 使用普通意图和场地物理。只有边界用例另设初始生命、位置和首招。`pattern_0` 不操作，`pattern_-1` 从第一步起长按格挡，正数表示每隔对应步数输入一次普攻。`pressure_*` 保存完整意图序列，`air_loop` 按可追击、空中、地面区分输入。
- `play_check.gd` 通过键鼠事件操控默认场景。重放时逐步读取 `victory.json` 的 `inputs`，核对接触、血量、决策、结算和图修订。首步为 1。录像跳过前置模式检查，完整保留对决。归档 MP4 保留游戏音效和结算后的收招。
- `--pier-replay` 读取旧录像前 645 步，检查空中第三刀到回锋的四次伤害及能量消耗。加 `--movie` 和 `--write-movie` 可重录。`pier_view.gd` 复现石墩边的近身反击。用旧 PCK 加载同一脚本并传 `-- --before` 可验证原版反击落空。
- `check_editor.py` 在临时项目和独立用户目录驱动真实 EditorPlugin。鼠标事件经 FrameLanes 提交。Save、Reload 和 Test 按钮依次触发保存、重开和单独的试招进程。临时 autoload 用 G 或 Shift + G 驱动架招，用 F8 保存战报。Trace 定位按钮回到对应攻击段。默认 headless，添加 `--window` 保存界面，`--movie` 还会采集交互帧并录制七次试招。直撞保留原始、延后、还原、同时调整输入四组，新增横扫、跳砸、连拳第二段的定位。五招版视频使用编辑器操作帧和 1/3 倍速试招画面。战报去掉临时工程绝对路径后可在 Trace 打开。
- `move_view.gd` 依次按 4、5、6，每招录 90 步并按 Tab 返回。默认站立承伤，`--respond` 通过键鼠事件弹反、滑步和反攻。分屏视频把两次录制的相同帧区间对齐，以 0.25 倍速播放。
- 复现基线时，从 `1c440896` 用 `git archive` 提取 `combat-designer` 与 `tools` 到独立目录。该版测试脚本只识别 Windows 文件名，在 macOS 仅需将副本中的编辑器文件名换为 `godot.macos.editor.arm64`。另见[原始命令](../../docs/godot/evidence/phase9/baseline.txt)。

## 核对发布包

```sh
python3 tools/phase9/check_package.py "$ev/windows" --project combat-designer --arsenal
unzip -o "$ev/windows/CombatDesigner-phase9-r3-win64.zip" -d "$out/packed"
"$engine" --headless --fixed-fps 60 --main-pack "$out/packed/CombatDesigner.pck" --script "$PWD/combat-designer/tests/phase9/duel_check.gd"
"$engine" --headless --fixed-fps 60 --main-pack "$out/packed/CombatDesigner.pck" --script "$PWD/combat-designer/tests/phase9/play_check.gd" -- --replay="$ev/play/victory.json"
```

`--arsenal` 额外检查三招资源和横扫预警 Shader。校验脚本读取 ZIP 内三个文件的 SHA-256 及 Godot PCK 文件索引。可选的 `--project` 逐项比对导出时的工程文件，修改源码后请省略。PCK 复测从包外加载测试脚本。

macOS 交叉导出可使用以下命令。脚本验证第八阶段归档、Windows 模板、D3D12Core.dll 和编辑器版本，使用当前工程与当前 Windows preset 导出新包。原始模板与 DLL 的 SHA-256 必须相符。新导出的 ZIP 可能因时间戳而有不同的摘要。

```sh
pwsh -NoProfile -File tools/export_windows.ps1 -EngineBin "$(dirname "$engine")" -UsePhase8Template -OutputDirectory "$out/windows" -ArchiveName CombatDesigner-phase9-r3-win64.zip
```

Windows 本地导出和测试见[仓库入口](../../README.md)。Windows 实机验收请用归档 ZIP 的同目录三个文件，启动 CombatDesigner.exe，核对 B 进入、训练场 4 / 5 / 6 指定起手、R 再战、Tab 返回、P 演示及 F1。再执行 `CombatDesigner.exe -- --reel` 检查自动清场和退出，记录操作系统、显卡、包摘要与结果。
