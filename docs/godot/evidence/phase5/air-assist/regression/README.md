# 第四阶段签收包与空战调整候选包回归

本次在 Windows 隔离桌面分别解压并运行两份独立包。没有切换用户桌面，也没有向前台发送输入。两个无参数启动的进程均创建了自己的可见游戏窗口，收到关闭消息后正常退出，退出码为 0。此项未截取桌面画面。视角采样图和动作录像来自场景回归。输入由程序生成，未验收实体手柄。

| 对照 | 原有 13 份报告 | 8 份状态 | 8 份转移轨迹 |
| --- | --- | --- | --- |
| [第四阶段重跑与原签收证据](baseline-comparison.json) | 13 份通过 | 8 份通过 | 8 份通过 |
| [候选包与本次第四阶段重跑](candidate-comparison.json) | 13 份通过 | 8 份通过 | 8 份的图修订号发生变化，原口径未通过 |
| [图修订号专项核查](revision-audit.json) | 沿用上行 | 沿用上行 | 8 份仅有已确认的修订号变化 |

演武庭增加了二段跳节点和转移。专项核查逐个检查图顶层、双方角色和每条记录中的修订号，共 2,837 处。只允许签收图指纹 `583d4937…` 替换为二段跳图指纹 `03fe1c1f…`。本次另对 16 个解压后的文本逐字节核查，替换这组指纹后均完全一致。原始对照保留了未通过状态。新增动作由[独立跳跃用例](../jump/README.md)验证。

## 原始证据

[重放原件](replay.zip)含 139 个文件，解压后 `baseline/` 是签收包本次重跑，`candidate/` 是候选包本次重跑。两者均保留了无参数启动、场景报告、图轨迹、视角截图、录像和对照结果。归档后已逐个回读，与本次产物一致。

| 文件 | SHA-256 |
| --- | --- |
| 第四阶段签收包 | `66350531943C23CF740189E9AC350B4C1D1C606D5AF6994E982BC63C59E9B845` |
| 本次候选包 | `5FDB406986D057EDE9480EFC1CD7BA104EE870800238FCAC4446B90483E4A2C5` |
| 重放原件 | `BBF7FF75AF257A34BFAE2FF68D56DED1506474148FB0FE7BE1CB3FC3F77C6456` |

## 复验

从仓库根目录在 Windows PowerShell 运行，使用 Python 3.11 或更高版本，安装 pywin32、Pillow 并确保 FFmpeg 可用。工具自动读取并校验第四阶段签收包，输出到新的工作目录。每次重跑都应使用一个新目录。

```powershell
$archive = "docs/godot/evidence/phase5/air-assist/candidate/windows/CombatDesigner-phase5-win64.zip"
$out = "build/phase5/assist/recheck-" + [guid]::NewGuid().ToString("N")
python -B tools/phase5/verify_assist_regression.py --archive $archive --output $out
Get-Content "$out/baseline/comparison.json"
Get-Content "$out/candidate/comparison.json"
Get-Content "$out/candidate/revision-audit.json"
```

本入口以专项核查结论返回退出码。检查原规则时请直接看两份 `comparison.json` 的 `passed` 和每项差异。
