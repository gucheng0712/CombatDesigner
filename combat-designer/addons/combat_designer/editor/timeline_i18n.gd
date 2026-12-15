@tool
class_name CDTimelineI18n
extends RefCounted
## Lightweight EN / ZH localization following the active Godot editor locale.

const STRINGS := {
	# Plugin & dock
	"dock_title": ["Combat Timeline", "战斗时间轴"],
	"combo_graph": ["Combo Graph", "连招图"],

	# Top command bar
	"picker_empty": ["Select…", "选择…"],
	"picker_tooltip": ["Switch behavior or hurt region resource", "切换行为或受击部位资源"],
	"open_tip": ["Open Resource…", "打开资源…"],
	"reload_tip": ["Reload from Disk", "从磁盘重新载入"],
	"new_tip": ["New Behavior…", "新建行为…"],
	"fork_tip": ["Fork Independent Copy…", "复制为独立招式…"],
	"undo_tip_named": ["Undo: %s (Ctrl+Z)", "撤销：%s (Ctrl+Z)"],
	"undo_tip_empty": ["Nothing to Undo (Ctrl+Z)", "无可撤销操作 (Ctrl+Z)"],
	"redo_tip": ["Redo (Ctrl+Shift+Z)", "重做 (Ctrl+Shift+Z)"],
	"redo_tip_empty": ["Nothing to Redo (Ctrl+Shift+Z)", "无可重做操作 (Ctrl+Shift+Z)"],
	"save": ["Save", "保存"],
	"save_tip": ["Save Draft (Ctrl+S)", "保存草稿 (Ctrl+S)"],
	"test": ["Test", "试招"],
	"test_tip": ["Launch Saved Version in Arena", "用已保存版启动演武庭试招"],
	"return_behavior_tip": ["Return to Reference Behavior (%s)", "返回参考行为（%s）"],

	# Meta summary & badges
	"meta_behavior": ["%df · %.2fs · %d %s · %.2fm", "%d 帧 · %.2fs · %d %s · %.2fm"],
	"word_track_one": ["track", "轨道"],
	"word_track_many": ["tracks", "轨道"],
	"meta_behavior_tip": ["%s\nFrames: %d (%.2fs @ 60Hz) · Tracks: %d · Transitions: %d · Motion: %.2fm", "%s\n总帧数：%d (%.2fs @ 60Hz) · 轨道：%d · 转移：%d · 位移：%.2fm"],
	"meta_hurt": ["Part: %s · r=%.2fm", "部位：%s · 半径 %.2fm"],
	"meta_hurt_tip": ["%s\nTarget Hurt Region · Part: %s · Radius: %.2fm", "%s\n角色受击部位 · 部位：%s · 半径：%.2fm"],
	"new_draft": ["Unsaved Draft", "新建草稿"],
	"select_prompt": ["Select a behavior or create a new one.", "选择行为资源开始制作，或新建招式。"],

	# 3D viewport toolbar & status
	"view_menu_tip": ["Camera View", "切换视角"],
	"view_iso": ["Isometric (Default)", "默认斜视"],
	"view_front": ["Front", "正面"],
	"view_side": ["Side", "侧面"],
	"view_top": ["Top", "顶视"],
	"view_reset": ["Reset Camera", "复位视角"],
	"overlay_menu_tip": ["Viewport Overlays", "显示图层"],
	"ov_attack": ["Attack Regions", "攻击判定区"],
	"ov_hurt": ["Hurt Regions", "目标受击区"],
	"ov_path": ["Motion Path", "预期位移轨迹"],
	"ov_grid": ["Floor Grid", "地面参考网格"],
	"ov_ghost": ["Always Show Selected", "非有效帧显示选中区"],
	"reset_cam_tip": ["Reset Camera (Orbit / Pan / Zoom)", "复位镜头（旋转 / 平移 / 缩放）"],
	"viewport_nav_tip": ["Right-drag: Orbit · Middle-drag / Shift+Right: Pan · Wheel: Zoom\nOrange: Active Attack · Blue: Target Hurt · Cyan: Expected Motion", "右键拖动旋转 · 中键或 Shift+右键平移 · 滚轮缩放\n橙色：有效攻击区 · 蓝色：目标受击区 · 青色：预期位移轨迹"],
	"preview_empty": ["Select a behavior or hurt region to preview", "选择行为或受击部位以预览"],
	"preview_no_adapter": ["Geometry only", "仅配置几何"],
	"preview_status_compact": ["F%d · %.3fs · %.2fm · %d active", "第 %d 帧 · %.3fs · %.2fm · %d 有效"],
	"preview_status_full": ["Frame %d · %s (%.3fs) · Expected Motion %.2fm · Active Regions: %d", "第 %d 帧 · %s (%.3f 秒) · 预期位移 %.2f 米 · 有效区域 %d"],
	"preview_status_no_clip": ["Frame %d · %s · Expected Motion %.2fm · Active Regions: %d", "第 %d 帧 · %s · 预期位移 %.2f 米 · 有效区域 %d"],
	"preview_hurt_status": ["Hurt Part · %s", "受击部位 · %s"],

	# Transport & timeline bar
	"first_frame_tip": ["First Frame (Home)", "跳到第 0 帧 (Home)"],
	"prev_frame_tip": ["Previous Frame (←)", "上一帧 (←)"],
	"play_tip": ["Play / Pause Preview (Space)", "播放 / 暂停被动预览 (Space)"],
	"next_frame_tip": ["Next Frame (→)", "下一帧 (→)"],
	"last_frame_tip": ["Last Frame (End)", "跳到末帧 (End)"],
	"loop_tip": ["Loop Playback", "循环播放"],
	"speed_tip": ["Playback Speed", "预览播放速率"],
	"cursor_tip": ["Current Behavior Frame (%.3fs @ 60Hz)", "当前行为帧 (%.3f 秒 @ 60Hz)"],
	"add_track_tip": ["Add Track at Current Frame", "在当前帧新建轨道"],
	"add_spawn": ["Spawn skill entity", "生成技能实体"],
	"kind_spawn": ["Skill", "技能实体"],
	"add_event": ["Event Track", "事件轨道"],
	"add_attack": ["Attack Track", "攻击轨道"],
	"add_effect": ["Effect Track", "效果轨道"],
	"add_window": ["Window Track", "窗口轨道"],
	"move_up_tip": ["Move Track Up", "轨道上移"],
	"move_down_tip": ["Move Track Down", "轨道下移"],
	"delete_track_tip": ["Delete Selected Track (Delete)", "删除当前轨道 (Delete)"],
	"zoom_tip": ["Timeline Zoom (Ctrl+Wheel)", "时间轴缩放 (Ctrl+滚轮)"],
	"zoom_fit": ["Fit (100%)", "适配 (100%)"],

	# Timeline canvas
	"tracks_header": ["Tracks", "轨道"],
	"tracks_header_count": ["Tracks (%d)", "轨道 (%d)"],
	"tracks_empty_hint": ["No tracks yet — click + above to add Event, Attack, Effect, or Window", "暂无轨道 — 点击上方 + 按钮添加事件、攻击、效果或窗口"],
	"kind_attack": ["Attack", "攻击段"],
	"kind_event": ["Event", "瞬时事件"],
	"kind_window": ["Window", "转移窗口"],
	"kind_effect": ["Effect", "持续效果"],
	"ext_badge": ["Ext", "外"],
	"callout_event": ["F%d%s", "帧 %d%s"],
	"ruler_tip_gutter": ["Drag ruler to scrub pose · Ctrl+Wheel to zoom", "拖动标尺预览姿态 · Ctrl+滚轮缩放时间轴"],
	"ruler_tip_frame": ["Frame %d (%.3fs @ 60Hz)", "第 %d 帧 (%.3f 秒 @ 60Hz)"],
	"ruler_tip_motion": ["\nMotion [%d, %d) · Cumulative %.2fm", "\n位移区间 [%d, %d) · 累计 %.2f 米"],
	"track_tip_id": ["ID: %s", "稳定标识：%s"],
	"track_tip_event_frame": ["Trigger Frame: %d (%.3fs)", "触发帧：第 %d 帧 (%.3f 秒)"],
	"track_tip_span": ["Interval: [%d, %d) · %d frames (%.3fs)", "区间：[%d, %d) · 共 %d 帧 (%.3f 秒)"],
	"track_tip_ext": ["External shared track (read-only): %s", "外部共享轨道（只读）：%s"],
	"track_tip_regions": ["Attack Regions: %d", "攻击区域数：%d"],
	"track_tip_rules": ["Referenced by: %s", "引用规则：%s"],
	"none": ["None", "无"],
	"track_tip_drag": ["Drag edges to trim, drag body to move, Esc to cancel.", "拖动边缘调起止帧，拖动中部平移，按 Esc 取消拖动。"],

	# Inspector tabs & sections
	"tab_behavior": ["Behavior", "行为"],
	"tab_track": ["Track & Hitbox", "轨道与判定"],
	"tab_motion": ["Motion", "位移"],
	"insp_empty": ["Select a behavior or hurt region from the toolbar, or create a new one.", "请在顶部选择一个行为或受击部位资源，或点击新建按钮开始制作。"],
	"insp_invalid": ["Resource could not be edited. See diagnostics below.", "当前资源加载失败或格式不受支持，请查看下方诊断信息。"],
	"expand_all_tip": ["Expand All Sections", "展开全部分组"],
	"collapse_all_tip": ["Collapse Secondary Sections", "收起次要分组"],
	"sec_hurt": ["Hurt Region · %s", "角色受击部位 · %s"],
	"hurt_ref_note": ["Overlaying reference behavior \"%s\" (frame %d). Saves to the target hurt resource.", "当前视口叠加参考行为「%s」（第 %d 帧），修改将随角色受击配置保存。"],
	"sec_basic": ["Basic · %s", "基础属性 · %s"],
	"sec_anim": ["Animation & Sampling", "动画与姿态采样"],
	"sec_rules": ["Transitions (%d)", "转移规则 (%d)"],
	"sec_rules_tip": ["Read-only overview · Click a rule to jump to its window track", "只读一览 · 点击规则跳转到对应窗口轨道"],
	"no_rules": ["No transition rules configured.", "当前行为未配置转移规则。"],
	"rule_tip_window": ["Window: %s [%d, %d)", "窗口：%s [%d, %d)"],
	"rule_tip_missing": ["Window: missing %s", "窗口：缺失 %s"],
	"rule_tip_meta": ["Priority %d", "优先级 %d"],
	"rule_tip_cost": ["Cost %d", "消耗 %d"],
	"rule_tip_hit": ["Requires hit: %s", "需命中：%s"],
	"rule_jump_tip": ["Click to select window track and jump to start frame", "点击选中窗口轨道并跳转至起始帧"],
	"sum_anim_default": ["Default", "默认映射"],
	"sum_anim_end": ["end", "片尾"],
	"sum_rules_count": ["%d rule(s)", "%d 条规则"],
	"sum_rules_broken": ["%d missing", "%d 处缺失"],
	"sum_hit": ["DMG %d · Fz %d/%d", "伤害 %d · 顿帧 %d/%d"],
	"sum_sweep_off": ["Off", "关闭"],
	"sum_sweep_on": ["Sweep", "路径检测"],
	"sum_keys": ["%d keys", "%d 关键点"],
	"ph_display_name": ["Optional label (uses ID)", "可选显示名（留空用标识）"],
	"ph_end_behavior": ["e.g. idle", "例如 idle"],
	"ph_anim_clip": ["Default clip if empty", "留空沿用姿态配置"],
	"ph_pose_profile": ["Default host profile", "留空按行为标识映射"],
	"ph_signal_id": ["Uses track ID if empty", "留空沿用轨道标识"],

	# Field labels
	"f_part": ["Hurt Part", "受击部位"],
	"f_offset": ["Local Offset", "局部偏移"],
	"f_radius": ["Radius", "半径"],
	"f_display_name": ["Display Name", "显示名"],
	"f_frame_count": ["Frame Count", "总帧数"],
	"f_loop": ["Loop", "循环"],
	"f_end_behavior": ["End Behavior", "结束行为"],
	"f_anim_clip": ["Animation Clip", "动画片段"],
	"f_pose_profile": ["Pose Profile", "姿态配置"],
	"f_anim_start": ["Trim Start", "裁剪起点"],
	"f_anim_end": ["Trim End", "裁剪终点"],
	"f_sampling": ["Sampling", "采样"],
	"samp_auto": ["By Behavior Type", "按动作类型"],
	"samp_align": ["Align Start / End", "首末姿态对齐"],
	"samp_interval": ["Frame Interval Start", "帧区间起点"],
	"bool_on": ["On", "启用"],
	"bool_off": ["Off", "关闭"],

	# Track tab
	"no_track_sel": ["Click any track in the timeline below to inspect and edit it.", "在下方时间轴点击任意轨道以查看和编辑其属性。"],
	"track_event_span": ["Frame %d", "第 %d 帧"],
	"track_range_span": ["[%d, %d) · %df", "[%d, %d) · %d 帧"],
	"ext_track_note": ["External shared track (read-only): %s", "外部共享轨道（只读）：%s"],
	"f_track_id": ["Stable ID", "稳定标识"],
	"f_signal_id": ["Signal ID (opt.)", "触发标识（留空随轨道）"],
	"f_start_frame": ["Start", "起始帧"],
	"f_end_frame": ["End", "结束边界"],
	"f_on_enter": ["Apply on Enter", "进入行为生效"],
	"sec_win_refs": ["Referencing Transitions", "引用此窗口的转移规则"],
	"win_unused": ["No transition currently references this window.", "当前没有转移规则引用此窗口。"],
	"sec_regions": ["Attack Regions (%d)", "攻击判定球（%d 个）"],
	"add_region_tip": ["Add Attack Sphere", "新增攻击球区"],
	"del_region_tip": ["Remove Selected Sphere", "删除选中球区"],
	"no_regions": ["Click + to add an attack sphere to this track.", "点击 + 为当前攻击段添加第一个球形判定区。"],
	"missing_region": ["Missing Region", "缺失区域"],
	"f_region": ["Region", "攻击区域"],
	"ext_region_note": ["External shared region (read-only): %s", "外部共享区域（只读）：%s"],
	"sec_sweep": ["Sweep & Path Check", "扫掠与路径检测"],
	"f_sweep": ["Path Sweep", "逐区路径检测"],
	"f_sweep_motion": ["Sweep Motion", "扫掠局部位移"],
	"f_yaw_start": ["Yaw Start", "起始偏航"],
	"f_yaw_travel": ["Yaw Travel", "偏航变化"],
	"sec_hit": ["Hit & Hitstop", "命中与顿帧参数"],
	"f_damage": ["Damage", "伤害"],
	"f_atk_freeze": ["Atk Freeze", "攻击顿帧"],
	"f_tgt_freeze": ["Tgt Freeze", "受击顿帧"],
	"f_block_cost": ["Block Cost", "格挡消耗"],
	"f_interrupt": ["Interrupt", "强制打断"],
	"f_knockback": ["Knockback", "击退速度"],
	"f_impact_mode": ["Hit velocity", "受击速度"],
	"impact_auto": ["Auto (zero adds no impulse)", "自动（零向量不施加击退）"],
	"impact_set": ["Set (zero clears velocity)", "指定（零向量清除原速度）"],
	"impact_keep": ["Keep current velocity", "继承受击前速度"],

	# Motion tab & curve editor
	"sec_curve": ["Motion Curve", "累计位移曲线"],
	"sec_keypoints": ["Keypoints (%d)", "关键点 (%d)"],
	"sec_direction": ["Local Direction", "角色局部方向"],
	"add_key_tip": ["Insert Linear Keypoint", "新增线性关键点"],
	"curve_preset_tip": ["Apply Curve Preset", "套用曲线预设"],
	"preset_linear": ["Linear", "线性"],
	"preset_ease_out": ["Ease Out (Fast Start)", "前快后慢"],
	"preset_ease_in": ["Ease In (Slow Start)", "前慢后快"],
	"preset_ease_io": ["Ease In-Out", "缓入缓出"],
	"curve_tooltip": ["Drag keypoints to shape cumulative curve · Double-click to insert · Esc to cancel", "拖动关键点调整累计位移曲线 · 双击空白处插点 · 按 Esc 取消拖动"],
	"curve_empty": ["No motion curve configured", "未配置累计曲线"],
	"curve_readout": ["F%d · %.2f / %.2fm", "帧 %d · %.2f / %.2f m"],
	"curve_point_readout": ["Key #%d · t=%.2f, d=%.2f", "关键点 #%d · t=%.2f, d=%.2f"],
	"f_distance": ["Distance", "总距离"],
	"f_follow_input": ["Follow Input", "跟随输入"],
	"f_motion_end": ["End (-1)", "结束(-1)"],
	"sec_dir_keys": ["Direction & Keypoints", "方向与关键点数值"],
	"dir_preset_tip": ["Quick Local Direction", "快捷局部方向"],
	"dir_fwd": ["Forward (-Z)", "前 (-Z)"],
	"dir_back": ["Back (+Z)", "后 (+Z)"],
	"dir_left": ["Left (-X)", "左 (-X)"],
	"dir_right": ["Right (+X)", "右 (+X)"],
	"f_local_dir": ["Local Direction", "角色局部方向"],
	"ext_curve_note": ["External shared curve (read-only): %s", "外部共享曲线（只读）：%s"],
	"remove_key_tip": ["Remove Keypoint", "移除关键点"],

	# Diagnostics, dialogs, status, shortcuts
	"diag_prefix": ["Diagnostics: ", "诊断："],
	"diag_errors": ["%d Error(s)", "%d 个错误"],
	"diag_warnings": ["%d Warning(s)", "%d 个提示"],
	"diag_hint": ["Click item to locate track & field", "点击项目定位到对应轨道与字段"],
	"sev_error": ["Error", "错误"],
	"sev_warn": ["Warning", "提示"],
	"shortcuts_hint": ["Space Play · ←/→ Step · Esc Cancel · Ctrl+S Save", "Space 播放 · ←/→ 单帧 · Esc 取消拖动 · Ctrl+S 保存"],
	"dlg_filter": ["Text Resources", "文本资源"],
	"dlg_id_title": ["Behavior ID", "行为标识"],
	"dlg_new_title": ["New Behavior", "新建行为"],
	"dlg_fork_title": ["Fork Independent Behavior", "复制为独立招式"],
	"dlg_id_placeholder": ["e.g. heavy_slash", "例如 heavy_slash"],
	"dlg_reload_text": ["Discard unsaved draft and reload this resource from disk?", "放弃当前草稿，从磁盘重新载入这份资源？"],
	"st_fill_id": ["Please enter a behavior ID.", "请填写行为标识。"],
	"st_unused_path": ["Choose an unused path for the independent behavior.", "为独立招式选择尚未使用的资源路径。"],
	"st_saved": ["Saved · %s", "已保存 · %s"],
	"st_fix_diag": ["Fix diagnostics below before saving or testing.", "请先修复下方诊断，然后保存或开测。"],
	"st_save_first": ["Save current draft before testing saved version.", "请先保存当前草稿，再载入已保存版试招。"],
	"st_no_test_scene": ["Valid combat_designer/authoring/test_scene is not configured.", "项目尚未配置有效的 combat_designer/authoring/test_scene。"],
	"st_req_fail": ["Failed to write playtest request.", "无法写入试招请求。"],
	"st_test_started": ["Launched arena test from disk · %s", "已从磁盘启动试招 · %s"],
	"st_ext_track": ["Shared external tracks are edited in their own resource.", "共享轨道在外部资源中维护。"],
	"st_diag_count": ["%d diagnostic error(s) — fix before saving or testing.", "存在 %d 处诊断错误，修复后可保存或试招。"],
	"st_dirty": ["Unsaved changes (Ctrl+S to save)", "草稿有未保存改动（Ctrl+S 保存）"],
	"st_ready": ["Ready", "已就绪"],

	# Undo action titles
	"act_prefix": ["Timeline · ", "时间轴 · "],
	"act_interval": ["Edit Interval", "移动或调整区间"],
	"act_add_track": ["Add Track", "新建轨道"],
	"act_del_track": ["Delete Track", "删除轨道"],
	"act_reorder": ["Reorder Track", "重排轨道"],
	"act_edit_field": ["Edit %s", "修改 %s"],
	"act_regions": ["Edit Attack Regions", "编辑攻击球列表"],
	"act_curve": ["Edit Motion Curve", "调整累计曲线"],
	"act_move_key": ["Move Curve Keypoint", "调整累计曲线关键点"],
	"act_del_key": ["Remove Curve Keypoint", "移除累计曲线关键点"],
	"act_add_key": ["Add Curve Keypoint", "新增累计曲线关键点"],
}

const EXACT_DIAG_EN := {
	"缺少受击部位标识": "Missing hurt part ID",
	"受击球需要有限的中心和正半径": "Hurt sphere requires finite offset and positive radius",
	"缺少资源或不支持此类型": "Missing or unsupported resource type",
	"缺少行为标识": "Missing behavior ID",
	"行为至少需要一帧": "Behavior requires at least 1 frame",
	"非循环行为需要指定结束去向": "Non-looping behavior requires an end_behavior",
	"位移区间必须落在行为帧内且非空": "Motion interval must be non-empty and within frame_count",
	"位移方向须为非零的水平向量": "Motion direction must be a non-zero horizontal vector",
	"位移距离必须为有限值": "Motion distance must be finite",
	"片段裁剪范围无效": "Invalid animation clip trim range",
	"未知的姿态采样方式": "Unknown animation sampling mode",
	"轨道缺失或无法识别": "Missing or unrecognized track",
	"轨道标识缺失或重复": "Missing or duplicate track_id",
	"区间越界或为空": "Interval is empty or out of bounds",
	"进入效果必须从第 0 帧开始": "On-enter effects must start at frame 0",
	"仅攻击段可拥有攻击区域": "Only attack tracks may own attack regions",
	"攻击区缺失或类型无效": "Missing or invalid attack region",
	"同段区域标识不能为空或重复": "Region ID cannot be empty or duplicated within a track",
	"攻击球需要有限的几何与正半径": "Attack sphere requires finite geometry and positive radius",
	"区域角度和击退速度必须为有限数值": "Region yaw and knockback must be finite",
	"受击速度模式无效": "Invalid hit velocity mode",
	"转移规则缺失或类型无效": "Missing or invalid transition rule",
	"规则标识缺失或重复": "Missing or duplicate rule_id",
	"转移必须有目标和操作意图": "Transition requires both intent and target",
	"费用与冷却必须非负": "Cost and cooldown must be non-negative",
	"未知方向或接地条件": "Unknown direction or footing condition",
	"窗口目前未被转移引用": "Window is not referenced by any transition",
	"请先将当前资源保存到磁盘": "Save the current resource to disk first",
	"磁盘修订已更改，请重新打开后试招": "Disk revision changed; reload before testing",
	"资源缺失或类型不受支持": "Missing or unsupported resource type",
	"独立行为需要新的非空标识": "Independent copy requires a new non-empty ID",
	"请选择 .tres 资源路径": "Select a .tres resource path",
	"目标已存在或磁盘修订已更改，重新打开后再保存": "Target exists or disk revision changed; reload before saving",
	"原文件已移走，另存到新位置或重新打开": "Original file moved; save elsewhere or reload",
}


static func is_zh() -> bool:
	var locale := ""
	if Engine.is_editor_hint():
		locale = TranslationServer.get_tool_locale()
	if locale.is_empty():
		locale = TranslationServer.get_locale()
	if locale.is_empty():
		locale = OS.get_locale()
	return locale.to_lower().begins_with("zh")


static func t(key: String, args: Array = []) -> String:
	var pair: Array = STRINGS.get(key, [key, key])
	var template: String = pair[1] if is_zh() else pair[0]
	return template % args if not args.is_empty() else template


static func localize_issue(msg: String) -> String:
	if is_zh() or msg.is_empty():
		return msg
	if EXACT_DIAG_EN.has(msg):
		return str(EXACT_DIAG_EN[msg])
	if msg.begins_with("找不到窗口 "):
		return "Window %s not found" % msg.trim_prefix("找不到窗口 ")
	if msg.begins_with("缺少攻击段 "):
		return "Missing attack track %s" % msg.trim_prefix("缺少攻击段 ")
	if msg.begins_with("不支持的格式版本 "):
		return "Unsupported schema version %s" % msg.trim_prefix("不支持的格式版本 ")
	if msg.begins_with("未知轨道类型 "):
		return "Unknown track kind %s" % msg.trim_prefix("未知轨道类型 ")
	if msg.begins_with("与规则 ") and msg.ends_with(" 同时开放且优先级相同"):
		var other := msg.trim_prefix("与规则 ").trim_suffix(" 同时开放且优先级相同")
		return "Overlaps rule %s with equal priority" % other
	if msg.begins_with("找不到资源 "):
		return "Resource not found: %s" % msg.trim_prefix("找不到资源 ")
	return msg
