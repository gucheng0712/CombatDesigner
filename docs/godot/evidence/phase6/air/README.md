# 空战变量复测

## 如何自己改招

在连招图打开 [自由空战角色](../../../../../combat-designer/samples/phase5/free_air/fighter.tres)。图中变量是每个角色的初始配置。进入场景后，每个角色分别持有自己的运行值。可以先用默认配置试一轮，再修改图的副本做对照。

| 想要调整 | 从哪里找 | 预期 |
|---|---|---|
| 第三刀后封锁重新起手 | 「回锋」进入时将「允许空中攻击」设置为否。「空中横斩」的主动进入条件要求该值为是。 | 进入回锋即生效。第三刀挥空、Shift 取消、普通下落、二段跳均不解除。 |
| 踩敌后恢复空攻 | 「踏空」要求「剩余踩敌次数」大于 0，进入时减少 1 并将「允许空中攻击」设置为是。 | 踩敌失败不扣次数、不恢复。已有的命中、目标、距离、高差和精力限制仍生效。 |
| 五次踩敌 | 将「剩余踩敌次数」的上限和默认值都从 2 改成 5。 | 一次离地最多成功五次，第六次拒绝。落地恢复 5 次。 |
| 三段跳 | 将「剩余二段跳次数」的上限和默认值都从 1 改成 2。 | 一次地面起跳后可以额外跳两次。示例中已为二段跳节点配置了再次进入自己的规则。 |

保存后重新试招。要在编辑器中跑完整自由空战，可运行 [free_air.tscn](../../../../../combat-designer/samples/phase5/free_air/free_air.tscn)。发布包用的是导出当时的图，只能用于对照。修改工程不会改变已经导出的包。

在演武庭、标准空战、混合空战或自由空战按 **M** 切换变量面板，**N** 切换练习者与陪练，**H** 只显示最近一次写入改变了数值的变量，超过四行时用 **Page Up / Page Down** 翻页。**F6** 暂停，**F7** 推进一个战斗步。条件失败的具体原因可以在连招图的追踪中查看。

[回锋起手关闭空攻](../monitor/third.png) · [二段跳没有恢复空攻](../monitor/jump.png) · [落地后恢复](../monitor/landed.png) · [独立程序窗口记录](../monitor/verification.json)

## 证据和测试边界

- [本轮源码与包内资源对照](comparison.json)分别以当前源工程和解压后的原始资源包启动 GD-SNG。用外部测试脚本向真实场景发送键鼠事件，每秒 60 步。未使用实体手柄，未把脚本回放当作真人手感测试。
- 自由空战的 [源码记录](source/air-variables.json) 和 [包内记录](pack/air-variables.json) 包含 13 条路线，记录了输入、动作切换、命中、变量修改、条件拒绝和恢复。五次踩敌与三段跳使用内存中的角色配置副本，仅修改变量的默认值和上限。距离过远和挥空两条反例会移动陪练，其他路线通过玩家操作完成。全程未按 Q。
- 四套场景的 [二段跳源码记录](source/double-jump.json) 与 [包内记录](pack/double-jump.json) 包含 36 个共同项目。源码多一项 [编辑器试招录制重放](source/replay.json)，该场景没有进入发布包。
- [旧资源兼容](legacy/comparison.json)通过 SHA-256 核对第五阶段候选工程中的全部 65 份资源文件，在当前工程的临时副本中载入。比较 [旧图二段跳](legacy/double-jump.json)、[旧图空战](legacy/verification.json) 与原包相同路线的结果。再在临时自由空战图增加一个无关的布尔变量，检查 [二段跳](legacy/incremental-double-jump.json) 和 [踩敌次数上限](legacy/incremental-verification.json)，防止只新增一个变量就误停旧次数机制。

复查时可在 `air-variables.json` 内查找 `cases.lock`。定时样例在第 78 步进入回锋，第 119 步点左键。第 121 步转入下落，第 122 步检查缓存输入时，`denials` 记录了实际值为否、所需值为是、上次修改来自第 78 步的回锋。第 149 步触地恢复。另一条 `cases.step` 在第 95 步成功踩敌，第 104 步即可重新横斩。Windows 窗口从进入场景到第一次点击的世界步不同，应直接对照各自的记录。

在仓库根目录复验，输出到新的临时目录。第二条命令需要保留第五阶段的工程副本，也可通过 `--saved-project` 指定路径。

```powershell
$out = "build/phase6/recheck-air"
$zip = "docs/godot/evidence/phase6/candidate/windows/CombatDesigner-phase6-win64.zip"
python -B tools/phase6/air_delivery.py --archive $zip --output $out
python -B tools/phase6/air_legacy.py --saved-project "build/phase5/assist/combat-designer" --output "$out/legacy"
```
