@tool
class_name CDBehaviorLibrary
extends RefCounted

const BehaviorDef = preload("res://addons/combat_designer/behavior_def.gd")
const Track = preload("res://addons/combat_designer/behavior_track.gd")
const Transition = preload("res://addons/combat_designer/behavior_transition.gd")
const Region = preload("res://addons/combat_designer/spatial/attack_region.gd")
const Hurt = preload("res://addons/combat_designer/spatial/hurt_region.gd")


static func load_behavior(path: String) -> BehaviorDef:
	var definition := ResourceLoader.load(path) as BehaviorDef
	if definition == null:
		push_error("Cannot load a combat behavior from %s" % path)
		return null
	var problem := validation_error(definition)
	if not problem.is_empty():
		push_error("%s: %s" % [path, problem])
		return null
	return definition


static func validation_error(definition: BehaviorDef) -> String:
	for issue: Dictionary in diagnostics(definition):
		if issue.severity == "error":
			return "%s · %s" % [issue.field, issue.message]
	return ""


static func _issue(field: String, message: String, track: StringName = &"", rule: StringName = &"", severity: String = "error") -> Dictionary:
	return {"severity":severity, "field":field, "message":message, "track_id":track, "rule_id":rule}


static func diagnostics(value: Resource, legacy_rules: bool = true) -> Array[Dictionary]:
	var issues: Array[Dictionary] = []
	if value is Hurt:
		var hurt := value as Hurt
		if hurt.part.is_empty():
			issues.append(_issue("part", "缺少受击部位标识"))
		if not hurt.offset.is_finite() or not is_finite(hurt.radius) or hurt.radius <= 0.0:
			issues.append(_issue("radius / offset", "受击球需要有限的中心和正半径"))
		var reference_error := hurt.reference_error(-1)
		if not reference_error.is_empty():
			issues.append(_issue("reference_mode", reference_error))
		return issues
	var definition := value as BehaviorDef
	if definition == null:
		issues.append(_issue("resource", "缺少资源或不支持此类型"))
		return issues
	if definition.schema_version != 1:
		issues.append(_issue("schema_version", "不支持的格式版本 %d" % definition.schema_version))
	if definition.behavior_id.is_empty():
		issues.append(_issue("behavior_id", "缺少行为标识"))
	if definition.frame_count < 1:
		issues.append(_issue("frame_count", "行为至少需要一帧"))
	if legacy_rules and not definition.loop and definition.end_behavior.is_empty():
		issues.append(_issue("end_behavior", "非循环行为需要指定结束去向"))
	var motion_end := definition.frame_count if definition.motion_end_frame == -1 else definition.motion_end_frame
	if definition.motion_start_frame < 0 or definition.motion_start_frame >= motion_end or motion_end > definition.frame_count:
		issues.append(_issue("motion_start_frame / motion_end_frame", "位移区间必须落在行为帧内且非空"))
	if not definition.motion_local_direction.is_finite() or not is_zero_approx(definition.motion_local_direction.y) or Vector2(definition.motion_local_direction.x,definition.motion_local_direction.z).is_zero_approx():
		issues.append(_issue("motion_local_direction", "位移方向须为非零的水平向量"))
	if not is_finite(definition.motion_distance):
		issues.append(_issue("motion_distance", "位移距离必须为有限值"))
	if not is_finite(definition.ground_warp_extra) or definition.ground_warp_extra < 0.0 or not is_finite(definition.ground_warp_stop) or definition.ground_warp_stop < 0.0:
		issues.append(_issue("ground_warp_extra / ground_warp_stop", "地面贴近的补距和停距必须是非负有限值"))
	if definition.ground_warp_extra > 0.0 and (definition.motion_source != 0 or definition.motion_curve == null or definition.motion_distance <= 0.0 or definition.motion_uses_input or definition.motion_local_direction.normalized() != Vector3.FORWARD):
		issues.append(_issue("ground_warp_extra", "地面贴近需要向前的正向时间轴位移曲线"))
	if not definition.entry_horizontal_velocity.is_finite() or not is_finite(definition.entry_vertical_speed):
		issues.append(_issue("entry_horizontal_velocity / entry_vertical_speed", "进入速度必须为有限值"))
	if not is_finite(definition.gravity_scale) or definition.gravity_scale < 0.0:
		issues.append(_issue("gravity_scale", "重力倍率必须是非负有限值"))
	if definition.air_hold_start < 0 or definition.air_hold_frames < 0 or definition.air_hold_start + definition.air_hold_frames > definition.frame_count:
		issues.append(_issue("air_hold_frames", "滞空区间必须落在行为帧内"))
	if definition.target_float_frames < 0 or definition.assist_frames < 0 or definition.assist_frames > definition.frame_count:
		issues.append(_issue("assist_frames", "浮空步数不能为负，贴近帧数不能超过行为长度"))
	if not is_finite(definition.assist_range) or definition.assist_range <= 0.0:
		issues.append(_issue("assist_range", "空中贴近距离必须是正有限值"))
	if not is_finite(definition.air_pull_speed) or definition.air_pull_speed < 0.0:
		issues.append(_issue("air_pull_speed", "空中目标吸附速度必须是非负有限值"))
	if not is_finite(definition.assist_speed) or definition.assist_speed < 0.0 or not is_finite(definition.chase_lift) or definition.chase_lift < 0.0:
		issues.append(_issue("assist_speed / chase_lift", "贴近速度与追击升力必须是非负有限值"))
	if definition.motion_source == 1:
		for message in definition.Motion.errors(definition):
			issues.append(_issue("root_track", message))
	elif definition.motion_source == 2:
		var extracted := definition.extracted_motion
		if extracted == null or extracted.right == null or extracted.forward == null or extracted.right.point_count < 2 or extracted.forward.point_count < 2:
			issues.append(_issue("extracted_motion", "缺少可用的水平累计位移曲线"))
	elif definition.motion_source != 0:
		issues.append(_issue("motion_source", "未知位移来源"))
	var first := definition.animation_start
	var last := definition.animation_end
	if not is_finite(first) or not is_finite(last) or first < 0.0 or (last != -1.0 and last < first):
		issues.append(_issue("animation_start / animation_end", "片段裁剪范围无效"))
	if definition.animation_sampling not in [0,1,2]:
		issues.append(_issue("animation_sampling", "未知的姿态采样方式"))
	var tracks: Dictionary = {}
	var windows: Dictionary = {}
	for index: int in definition.tracks.size():
		var track := definition.tracks[index] as Track
		if track == null:
			issues.append(_issue("tracks[%d]" % index, "轨道缺失或无法识别"))
			continue
		var prefix := "tracks[%d]" % index
		if track.track_id.is_empty() or tracks.has(track.track_id):
			issues.append(_issue(prefix + ".track_id", "轨道标识缺失或重复", track.track_id))
		tracks[track.track_id] = track
		if track.kind not in [&"attack",&"event",&"window",&"effect",&"spawn"]:
			issues.append(_issue(prefix + ".kind", "未知轨道类型 %s" % track.kind, track.track_id))
		if track.start_frame < 0 or track.start_frame >= track.end_frame or track.end_frame > definition.frame_count:
			issues.append(_issue(prefix + ".start_frame / end_frame", "区间越界或为空", track.track_id))
		if not track.follow_attack.is_empty():
			var segment := definition.attack_for(track.follow_attack)
			if track.kind != &"window" or not track.is_built_in() or segment == null:
				issues.append(_issue(prefix + ".follow_attack", "关联窗口须内嵌，并引用本行为的有效攻击段", track.track_id))
			elif track.start_frame != segment.start_frame or track.end_frame != segment.end_frame + 1:
				issues.append(_issue(prefix + ".follow_attack", "响应窗口须与攻击段同帧开始，晚一帧结束", track.track_id))
		if track.on_enter and (track.kind != &"effect" or track.start_frame != 0):
			issues.append(_issue(prefix + ".on_enter", "进入效果必须从第 0 帧开始", track.track_id))
		if track.kind == &"spawn":
			var reason := "缺少技能引用" if track.skill == null else track.skill.problem()
			if not track.spawn_offset.is_finite() or track.direction_policy not in [0,1,2]: reason = "spawn_offset / direction_policy"
			if track.end_frame != track.start_frame + 1: reason = "生成只占一帧"
			if not reason.is_empty():
				issues.append(_issue(prefix + ".skill", "%s/%s/%s/%s" % [definition.behavior_id, track.track_id, track.skill.skill_id if track.skill else &"", reason], track.track_id))
		if track.kind == &"window":
			windows[track.track_id] = track
		if track.kind != &"attack" and track.attacker_freeze_once:
			issues.append(_issue(prefix + ".attacker_freeze_once", "仅攻击段可设置首次顿帧", track.track_id))
		if track.kind != &"attack" and not track.regions.is_empty():
			issues.append(_issue(prefix + ".regions", "仅攻击段可拥有攻击区域", track.track_id))
		var region_ids: Dictionary = {}
		for region_index: int in track.regions.size():
			var region := track.regions[region_index] as Region
			var location := "%s.regions[%d]" % [prefix,region_index]
			if region == null:
				issues.append(_issue(location, "攻击区缺失或类型无效", track.track_id))
				continue
			if region.region_id.is_empty() or region_ids.has(region.region_id):
				issues.append(_issue(location + ".region_id", "同段区域标识不能为空或重复", track.track_id))
			region_ids[region.region_id] = true
			var ref_error := region.reference_error(definition.frame_count)
			if not ref_error.is_empty():
				issues.append(_issue(location + ".reference_mode", ref_error, track.track_id))
			if not region.offset.is_finite() or not region.motion.is_finite() or region.radius <= 0.0 or not is_finite(region.radius):
				issues.append(_issue(location + ".radius / offset", "攻击球需要有限的几何与正半径", track.track_id))
			if region.attacker_freeze < 0 or region.target_freeze < 0:
				issues.append(_issue(location + ".attacker_freeze / target_freeze", "顿帧不能为负", track.track_id))
			if region.camera_impulse != null:
				var errors := region.camera_impulse.diagnostics()
				for field: String in errors:
					issues.append(_issue(location + ".camera_impulse." + field, errors[field], track.track_id))
			if region.impact_mode < Region.ImpactMode.AUTO or region.impact_mode > Region.ImpactMode.KEEP:
				issues.append(_issue(location + ".impact_mode", "受击速度模式无效", track.track_id))
			if not is_finite(region.yaw_start_degrees) or not is_finite(region.yaw_travel_degrees) or not region.knockback.is_finite():
				issues.append(_issue(location + ".yaw / knockback", "区域角度和击退速度必须为有限数值", track.track_id))
	if not legacy_rules:
		return issues
	var rules: Dictionary = {}
	var prior: Array[Transition] = []
	var used_windows: Dictionary = {}
	for index: int in definition.transitions.size():
		var rule := definition.transitions[index] as Transition
		if rule == null:
			issues.append(_issue("transitions[%d]" % index, "转移规则缺失或类型无效"))
			continue
		var field := String(rule.rule_id)
		if rule.rule_id.is_empty() or rules.has(rule.rule_id):
			issues.append(_issue("transitions[%d].rule_id" % index, "规则标识缺失或重复", &"", rule.rule_id))
		rules[rule.rule_id] = true
		if rule.intent.is_empty() or rule.target.is_empty():
			issues.append(_issue(field + ".target / intent", "转移必须有目标和操作意图", &"", rule.rule_id))
		if rule.cost < 0 or rule.cooldown_steps < 0:
			issues.append(_issue(field + ".cost / cooldown_steps", "费用与冷却必须非负", &"", rule.rule_id))
		if rule.required_direction not in [&"", &"forward", &"back"] or rule.footing not in [0,1,2]:
			issues.append(_issue(field + ".required_direction / footing", "未知方向或接地条件", &"", rule.rule_id))
		if not rule.required_hit.is_empty() and (not tracks.has(rule.required_hit) or tracks[rule.required_hit].kind != &"attack"):
			issues.append(_issue(field + ".required_hit", "缺少攻击段 %s" % rule.required_hit, rule.required_hit, rule.rule_id))
		var window: Track = windows.get(rule.window_id)
		if window == null:
			issues.append(_issue(field + ".window_id", "找不到窗口 %s" % rule.window_id, rule.window_id, rule.rule_id))
			continue
		used_windows[rule.window_id] = true
		for other: Transition in prior:
			var other_window: Track = windows[other.window_id]
			if rule.priority == other.priority and window.start_frame < other_window.end_frame and other_window.start_frame < window.end_frame:
				issues.append(_issue(field + ".priority", "与规则 %s 同时开放且优先级相同" % other.rule_id, rule.window_id, rule.rule_id))
		prior.append(rule)
	for id: StringName in windows:
		if not used_windows.has(id):
			issues.append(_issue("window_id", "窗口目前未被转移引用", id, &"", "warning"))
	return issues
