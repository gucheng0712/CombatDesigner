# 行为变量规则和跨工程复用验收

**同一套 10 组、119 项断言分别在主工程、独立工程和候选包原始资源中通过。** 三次运行的结果文件逐字节一致，四组调试追踪也逐字节一致。[核验汇总](verification.json)记录了启动引擎、外部驱动、压缩包、包内资源、各项结果和插件源文件的 SHA-256。

| 验证对象 | 规则结果 | 追踪记录 |
|---|---|---|
| 主工程源码 | [119 项](host/results.json) | [四组记录](host/trace.json) |
| 全新工程，仅安装本插件 | [119 项](workshop/results.json) | [四组记录](workshop/trace.json) |
| [Windows 64 位候选包](../candidate/windows/CombatDesigner-phase6-win64.zip)中原始资源包 | [119 项](pack/results.json) | [四组记录](pack/trace.json) |

使用同一版 GD-SNG 控制台无窗口运行[外部规则驱动](../../../../../tools/phase6/rules.gd)，包内复测以 `--main-pack` 加载未修改的 `CombatDesigner.pck`。这些记录用于核对战斗规则，Windows 可执行程序的按键、画面和操作手感需另行验证。

- 旧图兼容性使用第五阶段候选包（压缩包指纹前缀 `5FDB4069`）加载不含变量的固定测试图，记录图版本、连续四步报告与追踪指纹。该图在三种新环境中保持这三项指纹。
- V13 用五个目标验证命中计数和同一步派生。第 1 步有效命中三名目标，第 2 步命中第四名，第 3 步命中第五名并立即派生。重复区域、格挡和无敌目标不增加计数。追踪中的 `fifth_hit` 同时检查每次条件读取的实际值及当步修改来源。
- V14、V15 覆盖同图多角色隔离、转移落选与强制打断。其余用例覆盖七种修改时机、条件组合、上下界、缓存与组合键、局部和全局规则、暂停和顿帧、脚本请求、错误配置及引用改名。

## 单独打开独立工程

[下载独立工程](CombatDesigner-variable-workshop.zip)并解压，用 GD-SNG 导入根目录的 `project.godot`。该工程不依赖主工程的样例、测试和导入缓存。压缩包内 100 个插件文件与[本次导出清单](../candidate/windows/project-files.json)对应条目逐一核对一致。

在连招图打开 `visitor.tres`，可以检查 `practice.tres` 中的整数变量 `charges`、进入判定、成功扣次以及时间轴事件恢复。运行主场景会自动执行十个战斗步，在输出中打印结果并退出。该工程用于自动验收，没有操作界面。

共享同一张图的两个角色初始均有两次可用次数。第一名角色连续使用两次后，第 5 步第三次请求被拒绝，第 7 步由恢复事件补满，第 9 步再次成功使用。第二名角色始终保留两次。对照[首次创建](created.json)与[从压缩包冷导入后重开](reopened.json)，图版本、十步序列与追踪指纹一致。

## 复验

在仓库根目录运行以下命令。默认使用本项目的 GD-SNG 控制台和已导入的主工程，输出写到新的构建目录，保留归档原件。

```powershell
$zip = 'docs/godot/evidence/phase6/candidate/windows/CombatDesigner-phase6-win64.zip'
python -B tools/phase6/reuse.py --archive $zip --output build/phase6/recheck-variables
```

[复验脚本](../../../../../tools/phase6/reuse.py)在临时目录中从空工程创建独立角色和图，压缩后重新解压并冷导入，再在三种环境运行同一规则驱动。出现引擎错误、断言失败、重开前后结果不一致或三份记录不一致时返回失败。重新生成的独立工程压缩包可能因资源标识和文件时间不同而有新的文件指纹。
