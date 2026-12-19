# CombatDesigner

本分支是 CombatDesigner 的 Godot 实现，使用 GD-SNG 开发。打开 [工程](combat-designer/project.godot)，按 F5 运行唯一的可玩示例 [演武庭 · 自由连段](combat-designer/samples/freestyle/README.md)。

**[第十二阶段已正式签收 · 钟庭守卫](docs/godot/第十二阶段开发计划.md#phase12-signoff)**　[P12-09 三职业实战与 Boss 评审](docs/godot/evidence/phase12/09/README.md) · [Editor 改招与回放](docs/godot/evidence/phase12/editor.md)

**三职业 1v3 + 双阶段 Boss**　[剑士](docs/godot/evidence/phase12/09/court-iris.mp4) · [刺客](docs/godot/evidence/phase12/09/court-assassin.mp4) · [战斗法师](docs/godot/evidence/phase12/09/court-mage.mp4)　｜　[章节时间与战报](docs/godot/evidence/phase12/09/README.md#checks)

**F5** 后按 **7** 进入钟庭 1v2，**8** 挑战领阵魔像 1v3，**9** 挑战双阶段 Boss 裂钟守卫。**P** 从满血演示，移动或出招即可接管。滚轮切敌，中键恢复自动选敌。**R** 重开，**Tab** 返回训练后用 **J / K** 切换职业。

**[第十一阶段技术验收通过 · 战斗法师](docs/godot/第十一阶段开发计划.md#phase11-signoff)**　[P11-07 检查结果与复测](docs/godot/evidence/phase11/README.md#phase11-checks) · [实战评审](docs/godot/战斗法师实战评审与改版.md) · [Combat Timeline 与 Behavior Graph 回放](docs/godot/evidence/phase11/README.md) · [战斗机制和连招](docs/godot/战斗法师战斗与连招设计.md)

剑士和法师都能完美招架打出长硬直。剑士逆刃后原地接斩。法师按 **E** 可取消地面枪术的前后摇，火弹还能把沿途魔像一起撞退。按 **F5 → K → T** 后打 **轻轻重 → E** 试三人列阵。

**2026-12-18 · 三职业完整实战**　对阵同一名 450 HP 精英　[战斗法师](docs/godot/evidence/phase11/duel-mage.mp4) · [剑士](docs/godot/evidence/phase11/duel-iris.mp4) · [刺客](docs/godot/evidence/phase11/duel-assassin.mp4)。按 **F5 → K → Y** 接管法师对局，试试前压折镜转追月、土炫纹反弹后落地穿步接赤贯。[三职业操作与 Editor 回放](docs/godot/evidence/phase11/README.md)

按 **F5 → K → U** 观看空中枪术和炫纹实战。手动时长按右键挑空，看到追月提示按 **X**。逐次按左键出三枪，挥枪时按 **E** 发射炫纹，右键可提前接流星坠。

**I** 看地面枪术穿插炫纹，**O** 看四种炫纹实战，**P** 看五槽编织。移动或攻击可以接管。按 **B** 从对决返回训练，按 **J** 回到 Iris。

左键轻击，右键重击。前三段轻击命中后可接 **F** 招架。完美招架后，朝敌人按 **X** 挑起，背离敌人按 **X** 抽身，命中后按 **1** 穿步追枪。轻轻重后按 **E → 1** 火弹击退接穿步，重轻轻后按 **E → 2** 冰封接断环。敌人失衡时可按 **Z** 处决。

**[第十阶段已验收 · 双职业实战](docs/godot/第十阶段开发计划.md#phase10-signoff)**　[双职业实战存档 · 41 秒](https://github.com/gucheng0712/CombatDesigner/blob/d761f8dc4a6882995ad37ddd5ae8a0d7b95d4e4b/docs/godot/evidence/phase10/duel.mp4) · [七招与连招](docs/godot/刺客战斗与连招设计.md) · [实测记录](docs/godot/evidence/phase10/README.md)

F5 默认进入 Iris 单靶。在训练场按 **J** 切换 Iris 和刺客，按 **B → P** 从满血看到精英对决结算，按 **6 → P** 对照两种左右连拳应对。移动或按战斗键即可接管，**B** 返回训练。

切到刺客后，训练场按 **P** 看完整连招，或按 **6** 手动迎战左右连拳。第一拳将至时按 **2**，换位入隐后左键背刺，**F** 挑空。松开 **F**，看到目标浮空后再按一次，燕飞腿就会自动连出三段穿梭。挑空后可直接按左键接里莲华，也可等任一脚命中后按左键收尾。

[第八阶段已完成](docs/godot/第八阶段开发计划.md#phase8-signoff)。[第九阶段开发计划](docs/godot/第九阶段开发计划.md)已加入横扫、跳砸和连拳，等待试玩验收。按 **B** 开始五招精英对决，训练场按 **4 / 5 / 6** 可指定新招开局。**R** 再战，**B** 或 **Tab** 返回单靶。

**[打击感分屏对比与原速实战](https://github.com/gucheng0712/CombatDesigner/blob/3bdfd6f34d3f5c2f3f2d2f35c08299530a75ffda/docs/godot/evidence/phase9/impact/impact.mp4)**　按 **F2** 切换镜头冲击，**F3** 试回锋推近。按 **Tab → P** 观察八靶穿返，或在 [Combat Timeline](docs/godot/第九阶段打击感专项设计.md#impact-build) 分段调整顿帧与镜头。参见[复测说明](tools/phase9/README.md)。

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
