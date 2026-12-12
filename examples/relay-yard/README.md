# 中继站 · 独立接入示例

用 GD-SNG 解压后打开同目录的 `project.godot`。首次导入后按 F6 运行 `relay_yard.tscn`，或按 F5 运行工程。窗口左侧的绿色圆是信使，右侧的橙色信标会向其发出接触。工程用 Godot 原生几何绘制角色和预览。

## 走一次从输入到图边的排查

1. 开局信使距信标 2 米。按 P 暂停，按住空格后按一次句点键执行一步。信使进入 `scan`。松开空格，按住 Enter 再按一次句点键，发送尝试会失败。按 T 保存这一世界步的真实裁决记录。
2. 停止试招，在 Godot 的「项目 → 工具」打开「连招图」（Combo Graph，早期工程包中称为 Behavior Graph），打开 `actions/courier.tres`。切到「实战记录」并加载「最近试招」，按规则 `send_link` 筛选。选中第 3 步的距离条件记录，详情中可见距离 2.0 米、上限 1.0 米。定位规则应选中 `scan → transmit`，定位窗口应打开 `actions/scan.tres` 中的 `reach`。
3. 时间轴将 `reach` 的右端从 10 改为 9，保持起点为 0。保存后关闭编辑器重开，核对区间为 `[0,9)`。图里选择 `scan → transmit`，把 `target_distance` 的参数 `maximum` 改为 2.5，保存后再试，原来的 2 米位置即可发送。进入 `transmit` 后，帧 2 的 `notify` 事件会请求 `ack`。
4. 按 R 重置，在运行中按住方向键 → 靠近信标后按空格、Enter，也能通过原 1 米阈值。按 H 让信标完成一次判定，信使进入 `recoil` 并扣 18 点生命。短行为可用 P 和句点键逐帧观察。生命归零后进入 `shutdown`。

## 把插件接入自己的工程

1. 复制 `addons/combat_designer/`，在编辑器「项目设置 → 插件」启用 CombatDesigner。目录中的 `.gd`、`.uid` 和 `plugin.cfg` 随插件一起复制。缓存由本机首次导入生成。
2. 在时间轴新建自己的行为，用稳定的窗口标识命名转移区间。打开连招图新建图，为每个节点指定行为资源，连接来源窗口、操作意图和目标，再保存为 `.tres`。角色资源使用 `character_config.gd`，指定图、入口、受击和死亡节点。本工程的信使与信标分别由 `actions/courier.tres` 和 `actions/beacon.tres` 配置。
3. 在 `project.godot` 的 `[combat_designer]` 设置 `authoring/graph`、`authoring/character`、`authoring/test_scene`，把扩展的稳定类型标识和脚本路径登记到 `authoring/extensions`。图边保存类型标识与参数，每个引用可用不同参数。编辑器依据同一登记表校验。打开图、选中节点后的「试招」会把已保存的图路径交给宿主场景。
4. 宿主在开局创建战斗世界，按登记表实例化脚本并调用 `register_extension`，然后用 `add_graph_actor` 添加角色。每个物理步把键盘边沿映射为 `{actor, intent, pressed}` 交给 `world.step`。本例把左右键映射为世界位移，把 H 映射为信标对信使的接触，将结果交给同一次核心裁决。角色显示读取 `world.node_for` 与 `snapshot`。宿主把 `world.trace_report()` 附上已运行的图路径、工程路径和修订，保存到 `user://combat_designer_graph_trace.json`。
5. `extensions/target_distance.gd` 用快照查询距离并返回通过与否、实测值和阈值。`relay_request.gd` 的瞬时事件提交候选请求。`relay_marker.gd` 为每条轨道的每次进入发放独立令牌，退出时只清理对应来源。注册到不同工程的脚本可以复用同一接口。

## 独立复核

源码仓库中的 `examples/relay-yard` 维护宿主文件。独立 ZIP 还包含打包当时逐文件哈希相同的插件源码。完整 ZIP 内的 `verify/relay_check.gd` 通过 Godot 视口投递合成键盘事件，与实机共用输入入口。常规测试可执行 `<GD-SNG> --headless --path . --script res://verify/relay_check.gd -- <绝对输出文件.json> baseline`。仓库根目录的 `python -B tools/phase4/verify_authoring_samples.py --section relay` 会从空缓存导入两个隔离副本，依次核对卸载、恢复、改参数、改窗口和冷重开，生成依赖清单及逐步记录。
