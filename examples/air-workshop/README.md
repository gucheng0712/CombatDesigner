# 在第二工程接入空中连段

解压阶段五证据目录中的 `CombatDesigner-air-workshop.zip`，在 GD-SNG 中导入 `project.godot`。运行工程后左键挑空，挑空命中后按 E 追击，再分别按两次左键接空中两刀。R 复位。青色胶囊是玩家，白球显示当前攻击区中心。陪练是本样例的固定锁定目标。

1. 将 `addons/combat_designer/` 与所需行为图、其引用的行为资源复制到新工程。本例的 `actions/` 来自第五阶段空战图，`extensions/air_chase_target.gd` 提供追击条件。按项目自己的目标选择方式实现锁定目标回调，先注册扩展，再向战斗世界添加角色。
2. 在 `actions/fighter.tres` 指定角色骨架配置。训练骨架把逻辑挂点 `weapon_hand` 映射到 `Wrist`。挑空动作使用训练片段 `Swing`，在 `launcher.tres` 的攻击区选择骨骼挂点。区域偏移在挂点局部空间制作。原骑士的同名挂点映射到 `handslot.r`。
3. 给每个参战者登记实体与骨架配置，设置固定步空间查询和受击速度回调。从宿主输入生成 `attack` 和 `special` 操作意图，在每个物理步调用战斗世界。

仓库中的这个目录保留宿主源文件。运行 `python -B tools/phase5/verify_air_reuse.py` 可从当前插件和动作资源重新生成完整工程包，并在干净解压目录中冷导入、启动和验证实际碰撞与连段。
