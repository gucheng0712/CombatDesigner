# P12-07 · Editor 试招与回放验收

2026-12-18，在 macOS arm64、GD-SNG 4.8 RC（`a98fd89c1`）用隔离副本复跑。P11-07 和 P12 两组 Editor 脚本均通过。脚本以 headless 模式操作实际插件控件，另起进程重读保存后的资源。下文 f 从 0 起算，W 为从 1 起算的世界步。

## 复现一次接触

1. 在 Combat Timeline 打开[直拳](../../../../combat-designer/samples/freestyle/actions/punch.tres)或[落钟](../../../../combat-designer/samples/freestyle/actions/bell.tres)，点击 Test。选玩家动作时保留该职业，用 **7 / 8 / 9** 进入混编 1v2、领队 1v3 或 Boss 战。
2. **[ / ]** 循环混编、双拳卫、单拳卫、单鸣钟手。**N** 换先手，**M** 切换领队或 Boss 首招。**G** 重开并在首个接触、出招中断或落空时暂停。**F6** 暂停或继续，**F7** 单步，**F8** 保存。
3. 在 Behavior Graph 的 Trace 载入最近记录，勾选「关键接触」，按角色实例和受击者筛选。选中一行后，「攻击段」回到原始攻击轨或生成轨，「接触回放」定位到这次接触的世界步。下拉列表可换片段，滑块可倒放，首项返回动作草稿。「阶段索引」可筛选开局、换阶段或结算所在步。

## 改招前后

让鸣钟手先手，在落钟的 `emit_bell` 生成轨改起始帧，保存、重载，再按 G。锁地事件始终是 f24。实战预警圈在第一次伤害时收束。每轮 [Editor Test](../../../../combat-designer/tests/phase12/check_editor.gd) 各 43 项通过。

| 状态 | 生成帧 | 锁地 | 实体生成 | 首次伤害 | graph revision 前缀 |
|---|---|---|---|---|---|
| 原始 | f48 | W25 | W49 | W50 | `aaa6adba` |
| 延后 6 帧 | f54 | W25 | W55 | W56 | `8eabe897` |
| 恢复 | f48 | W25 | W49 | W50 | `aaa6adba` |

改动后旧 Trace 会提示修订不符。恢复后混编和双拳卫的 F8 文件都与原始版本逐字节相同。选双拳卫并让乙先手，`fist_2` 在 W25 打中玩家，`fist_1` 在 W82 接手。两者共用同一张图，筛选可分别定位。

## 领队、Boss 和长战

[多人回放检查](../../../../combat-designer/tests/phase12/check_replay.gd) 64 项通过，覆盖三职业主动攻击的实际受击对象。插件还验证了以下两个回跳。

- **1v3**　从 [captain.tres](../../../../combat-designer/samples/freestyle/captain.tres) 试招，选横扫。领队 W45 锁向，W63 命中并定位到 `sweep_strike`。回放中玩家和领队显示模型，另两人保留位置、朝向及危险区。
- **Boss**　从 [warden.tres](../../../../combat-designer/samples/freestyle/warden.tres) 试招，**H** 将开局 HP 在 1000、501、500 间切换。501 保持第一阶段，500 直接触发第二阶段并固定以悬钟开场。保持原地，等到 W182 后保存。W85 同时生成两个实体，W86 首响，W145 肩撞，W182 回响。回响与首响相隔 96 步。选择 `bell_echo` 的命中记录，可沿实体 1、执行 2 定位到[悬钟](../../../../combat-designer/samples/freestyle/actions/warden/bell.tres)的 `emit_echo`。调整这招的生成帧时，`emit_bell` 和 `emit_echo` 需要保持同帧。

**保存范围**　F8 按世界位置、朝向、动作帧和预警重建接触片段。每局上限 64 段，每段最多保留前 48、后 36 步，开局、暂停和结算会缩短可用区间。片段淘汰后显示「已截断」。回放不含原声、完整镜头和逐骨骼录像。角色修订变化后需要重新试招。

**长战压力检查**　单独提高玩家 HP，把片段上限缩到 8。在 W10 后将 Boss 从 501 HP 压到 500 HP，等肩撞结束后 W68 换阶段。运行至 W1590，淘汰 15 段后仍能访问开局、换阶段和后期接触。这个测试仅验证缓存与阶段索引。

## 旧功能与复跑

P11-07 战斗法师的赤贯伤害从 24 改到 25，连招优先级从 33 改到 34，再恢复原值。前后各 119 项通过，Trace 逐字节一致。插件定位 40 次接触，复现 W182 土、W516 风、W869 水炫纹命中。

在仓库根目录运行，`GODOT` 为本地 Editor 可执行文件的绝对路径。

```bash
bash tools/phase11/check_editor.sh "$GODOT"
bash tools/phase12/check_editor.sh "$GODOT"
```

本次临时证据在 `build/phase11/editor.vKxeTo/` 和 `build/phase12/editor.l8Pw4f/`。P12 的 `before/` 保存 `bell.json`、`pair.json`、`squad.json` 和 `echo.json`，`delayed/` 与 `restored/` 保存改帧对照。实际控件回跳见 `edit-before.log`。每次复跑会生成新目录，原始日志和录制副本留在本机。
