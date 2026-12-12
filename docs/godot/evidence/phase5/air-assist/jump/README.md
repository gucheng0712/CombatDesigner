# 二段跳回归

[实测汇总](comparison.json)核对了导出清单中 281 个工程文件和实际加载的候选包资源。源码 [37 项](source/double-jump.json) 与解压后的原始资源包 [36 项](pck/double-jump.json) 均通过，共同的 36 项实测记录完全一致。仅源码包含编辑器[录制重放](source/replay.json)。

演武庭、标准空战、混合空战、自由空战均覆盖长按只跳一次、下落后二段跳、水平速度继承、落地和重置后恢复，以及从起跳、下落和二段跳接左键。三种空战另测 E 追击后再跳，自由空战验证踩敌窗口按空格仍触发踩敌。演武庭第 3 步起跳，长按时最高约 1.059 米。另一次在第 25 步下降时再按空格，最高约 2.196 米，继续按空格也没有第三跳。

测试在 GD-SNG 中按每秒 60 步向场景发送键鼠事件。资源包用 `--main-pack` 直接加载，测试脚本位于包外。[Windows 主程序回归](../regression/README.md)另行运行。没有验收实体手柄。

## 复验

在仓库根目录通过 Windows PowerShell 执行。可将引擎路径换成同版本的 GD-SNG 编辑器。

```powershell
$gd = "D:/GitRepo/ProjectSNG/GD-SNG/bin/godot.windows.editor.x86_64.console.exe"
$out = "$PWD/build/phase5/assist/jump-" + [guid]::NewGuid().ToString("N")
$out = $out.Replace("\", "/")
$script = "$PWD/tools/phase5/verify_double_jump.gd".Replace("\", "/")
$zip = "docs/godot/evidence/phase5/air-assist/candidate/windows/CombatDesigner-phase5-win64.zip"
Expand-Archive -LiteralPath $zip -DestinationPath "$out/release"
& $gd --headless --fixed-fps 60 --path combat-designer --script $script --quit-after 5200 -- "--out=$out/source" "--review-graph=res://samples/phase4/playable_graph.tres"
Push-Location "$out/release"
try {
    & $gd --headless --fixed-fps 60 --main-pack "$out/release/CombatDesigner.pck" --script $script --quit-after 5200 -- "--out=$out/pck"
} finally {
    Pop-Location
}
```

核查两份 `double-jump.json` 的 `passed` 和 `checks`。除源码独有的 `record_and_replay`，其余记录应逐项一致。
