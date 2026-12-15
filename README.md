# CombatDesigner

本分支是 CombatDesigner 的 Godot 实现，使用 GD-SNG 开发。打开 [工程](combat-designer/project.godot)，按 F5 运行唯一的可玩示例 [演武庭 · 自由连段](combat-designer/samples/freestyle/README.md)。

- [战斗插件和编辑器](combat-designer/addons/combat_designer) 可独立复用。
- [连招图](combat-designer/samples/freestyle/iris_graph.tres) 和 [动作](combat-designer/samples/freestyle/actions) 使用单手剑剑士的配置。
- [测试](combat-designer/tests) 保留规则、物理和编辑器用例。测试夹具和编辑器试招入口不随试玩包导出。
- [设计与验收记录](docs/godot) 中旧阶段的目录、命令及归档包对应当时的工程版本。

在仓库根目录用 PowerShell 7 运行下面的命令。将引擎目录改为本机 GD-SNG 的 bin 路径。导出需要同一版本的编辑器、发布模板和 D3D12Core.dll。

```powershell
$engine = 'D:/GitRepo/ProjectSNG/GD-SNG/bin'
./tools/test_windows.ps1 -EngineBin $engine
./tools/export_windows.ps1 -EngineBin $engine -OutputDirectory ./build/roles/blade-court/release
```

原 Unity 版本的资料见 [项目 Wiki](https://github.com/gucheng0712/CombatDesigner/wiki)。
