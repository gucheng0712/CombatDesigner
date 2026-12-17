# CombatDesigner

本分支是 CombatDesigner 的 Godot 实现，使用 GD-SNG 开发。打开 [工程](combat-designer/project.godot)，按 F5 运行唯一的可玩示例 [演武庭 · 自由连段](combat-designer/samples/freestyle/README.md)。

[第八阶段已完成](docs/godot/第八阶段开发计划.md#phase8-signoff)。[第九阶段开发计划](docs/godot/第九阶段开发计划.md)已加入横扫、跳砸和连拳，等待试玩验收。按 **B** 开始五招精英对决，训练场按 **4 / 5 / 6** 可指定新招开局。**R** 再战，**B** 或 **Tab** 返回单靶。

**[打击感分屏对比与原速实战](docs/godot/evidence/phase9/impact/impact.mp4)**　按 **F2** 切换镜头冲击，**F3** 试回锋推近。按 **Tab → P** 观察八靶穿返，或在 [Combat Timeline](docs/godot/第九阶段打击感专项设计.md#impact-build) 分段调整顿帧与镜头。参见[复测说明](tools/phase9/README.md)。

- [战斗插件和编辑器](combat-designer/addons/combat_designer) 可独立复用。
- [连招图](combat-designer/samples/freestyle/iris_graph.tres) 默认使用单手剑剑士 Iris。[精英魔像](combat-designer/samples/freestyle/elite.tres)使用独立对手配置，直撞与蓄势重击可在 [Timeline](combat-designer/samples/freestyle/README.md#在-godot-editor-复现一次弹反) 修改。
- [测试](combat-designer/tests) 保留规则、物理和编辑器用例。测试夹具和编辑器试招入口不随试玩包导出。
- [设计与验收记录](docs/godot) 中旧阶段的目录、命令及归档包对应当时的工程版本。

在仓库根目录用 PowerShell 7 运行下面的命令。将引擎目录改为本机 GD-SNG 的 bin 路径。导出需要同一版本的编辑器、发布模板和 D3D12Core.dll。

```powershell
$engine = 'D:/GitRepo/ProjectSNG/GD-SNG/bin'
./tools/test_windows.ps1 -EngineBin $engine
./tools/export_windows.ps1 -EngineBin $engine -OutputDirectory ./build/roles/blade-court/release
```

原 Unity 版本的资料见 [项目 Wiki](https://github.com/gucheng0712/CombatDesigner/wiki)。
