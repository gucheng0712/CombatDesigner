# 第七阶段复测

在仓库根目录使用 PowerShell。证据为[第七阶段候选记录](../../docs/godot/evidence/phase7-r3/verification.json)。只核对签收包、候选包、原始证据和汇总时运行第一条。第二条还会检查当前开发目录的 322 份导出源文件与本目录的复测工具，后续开发改变文件时会提示不一致。

```powershell
python -B tools/phase7/verify.py
python -B tools/phase7/verify.py --source
```

当前默认核对第七阶段空战调整后的第三份候选。第二份可指定 `--evidence docs/godot/evidence/phase7-r2`。核对初版归档请用 `python -B tools/phase7/verify.py --evidence docs/godot/evidence/phase7`。初版源码和复测工具已经更新，初版仅验证归档。

## 重跑两版

本次机器用 Windows 11、Python 3.13、GD-SNG `4.8.rc.custom_build.a98fd89c1`，需要 pywin32、Pillow 和可从命令行调用的 FFmpeg 等旧验收依赖。工具沿用历史驱动里的 GD-SNG 路径。下列命令在新目录复测已交付的两包。Windows 窗口驱动在私有桌面操作自己启动的进程，含录像，需可用的图形桌面。先关闭正在写入工程资源的工具。若命令非零退出，先保留日志并排查。

```powershell
$ErrorActionPreference = 'Stop'
$env:PYTHONUTF8 = '1'
$e = 'D:/GitRepo/ProjectSNG/GD-SNG/bin/godot.windows.editor.x86_64.console.exe'
$t = 'tools/phase7'
$root = (New-Item -ItemType Directory -Path ("build/phase7-recheck-" + [Guid]::NewGuid().ToString('N'))).FullName
$old = "$root/old"
$base = 'docs/godot/evidence/phase6'
$ref = "$base/candidate/windows/CombatDesigner-phase6-win64.zip"
$pkg = 'docs/godot/evidence/phase7-r3/candidate/windows/CombatDesigner-phase7-win64.zip'
$sha = '3f16e4e8ca42af705a2c9c06bf075950639a2a14'
New-Item -ItemType Directory -Path $old,"$root/base" | Out-Null
git archive --format=tar -o "$root/old.tar" $sha combat-designer tools docs/godot/evidence/phase6 docs/godot/evidence/phase5/air-assist/candidate/windows/CombatDesigner-phase5-win64.zip docs/godot/evidence/phase5/free-air/movie.json
tar -xf "$root/old.tar" -C $old
python -B "$old/tools/phase6/verify.py"
Copy-Item "$old/$base/verification.json" "$root/base/integrity.json"
python -m zipfile -e "$base/regression/reports.zip" "$root/historic"
& $e --headless --editor --path "$old/combat-designer" --import
& $e --headless --path "$old/combat-designer" --script (Resolve-Path "$t/original.gd") -- "$root/base/original.json"
& $e --headless --editor --path combat-designer --import

function Invoke-CombatReplay($source, $zip, $dest, $reference) {
    foreach ($group in 'ground','compare','rules','rhythm','editor','legacy','windows') {
        python -B "$t/replay.py" $group --source $source --archive $zip --output $dest --reference $reference
        if ($LASTEXITCODE -ne 0) { throw "$dest $group" }
    }
}
Invoke-CombatReplay $old $ref "$root/base" "$root/historic/candidate"
python -B "$t/audit.py" $base "$root/base" --historic
Invoke-CombatReplay '.' $pkg "$root/final" "$root/base/ground"
python -B "$t/audit.py" "$root/base" "$root/final"
python -B "$t/source_pairs.py" $old '.' $root
```

第六阶段核验器会写入自身的 `verification.json`，只对副本执行。归档命令带上的第五阶段 ZIP 供旧核验器复核历史指纹，`movie.json` 提供九击按键序列。实际运行基线始终是 `$ref`。复跑报告里 `*-run.json` 的 `--worker` 和随机桌面名由脚本生成，不应手工照抄。`audit.py` 从原 51 行计算第五次命中应有的 53 行记录，逐字段比较。`source_pairs.py` 单独断言构建环境和工程路径，再比较剩余字段。

## 专项与交付

```powershell
python -m zipfile -e $pkg "$root/newpack"
& $e --headless --path combat-designer --script (Resolve-Path "$t/rules.gd") --quit-after 50 -- "$root/rules.json" *> "$root/rr.log"
& $e --headless --main-pack "$root/newpack/CombatDesigner.pck" --script (Resolve-Path "$t/rules.gd") --quit-after 50 -- "$root/packrules.json" *> "$root/prr.log"
& $e --headless --fixed-fps 60 --path combat-designer --script (Resolve-Path "$t/field.gd") --quit-after 200 -- "$root/field" *> "$root/field.log"
& $e --headless --fixed-fps 60 --main-pack "$root/newpack/CombatDesigner.pck" --script (Resolve-Path "$t/field.gd") --quit-after 250 -- "$root/packfield" *> "$root/packfield.log"
& $e --headless --fixed-fps 60 --path combat-designer --script (Resolve-Path "$t/ground_feel.gd") --quit-after 160 -- "$root/ground_feel.json" *> "$root/feel.log"
& $e --headless --fixed-fps 60 --main-pack "$root/newpack/CombatDesigner.pck" --script (Resolve-Path "$t/ground_feel.gd") --quit-after 160 -- "$root/packground_feel.json" *> "$root/packfeel.log"
python -m zipfile -e 'docs/godot/evidence/phase7-r2/candidate/windows/CombatDesigner-phase7-win64.zip' "$root/previous"
& $e --headless --fixed-fps 60 --main-pack "$root/previous/CombatDesigner.pck" --script (Resolve-Path "$t/air_feel.gd") --quit-after 450 -- "$root/old.json" *> "$root/old.log"
& $e --headless --fixed-fps 60 --path combat-designer --script (Resolve-Path "$t/air_feel.gd") --quit-after 450 -- "$root/new.json" *> "$root/new.log"
& $e --headless --fixed-fps 60 --main-pack "$root/newpack/CombatDesigner.pck" --script (Resolve-Path "$t/air_feel.gd") --quit-after 450 -- "$root/pack.json" *> "$root/pack.log"
python -B "$t/window.py" $pkg "$root/play"
python -B "$t/editor.py" "$root/play" "$root/production"
python -B "$t/reuse.py" "$root/reuse"
python -B "$t/measure.py" $ref $pkg "$root/performance"
New-Item -ItemType Directory -Path "$root/release" | Out-Null
Copy-Item -Recurse 'docs/godot/evidence/phase7-r3/candidate' "$root/release/candidate" -Force
python -B "$t/archive.py" $root "$root/evidence"
python -B "$t/verify.py" --evidence "$root/evidence" --source
```

`air_feel.gd` 对上次试玩包、本次源码和本次包使用同样的 42 组连招与五场景跳攻输入。偏移四组在追击后主动拉开距离。新版额外校验双向吸附、两种机位、解除锁定和 01 空中按键。场景驱动对 02、03 旧回退用例显式启用测试模式，窗口驱动先验证普通练习再按 F1。

`rules.gd` 使用受控接触与变量，`field.gd` 直接驱动三维试验场，包括构造失效边界的移动、离场和冻结。`window.py` 在独立程序实际窗口投递键鼠消息。`editor.py` 从同一批战报定位，复制项目到临时目录后才改图。`measure.py` 交替运行两版资源包，不计渲染。时间、录制帧号和临时路径会随复测变化。

另行导出使用 `python -B tools/phase7/package.py "$root/release"`，在候选回归前执行，用新产物 `$root/release/candidate/windows/CombatDesigner-phase7-win64.zip` 作为 `$pkg`，跳过上面的候选目录复制。改变导出内容后需重做候选端验证，原始记录留存。

解压[独立复用工程](../../docs/godot/evidence/phase7-r3/reuse/CombatDesigner-multi-workshop.zip)后用 GD-SNG 导入其中的 `project.godot`，运行主场景查看检查结果。打开 `demonstration.tres`，在连招图的实战记录页载入最近战报，筛选 `seek` 与 `pulse`。独立工程不需要本仓库的示例目录。
