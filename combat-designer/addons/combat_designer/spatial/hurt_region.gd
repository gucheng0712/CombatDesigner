@tool
class_name CDHurtRegion
extends "region_reference.gd"

const Rig = preload("pose_rig.gd")

@export var part: StringName = &"torso"
@export var offset := Vector3(0, 0.9, 0)
@export_range(0.001, 10.0) var radius: float = 0.43
@export_flags_3d_physics var layer: int = 8
@export_flags_3d_physics var mask: int = 4

## The original single trajectory is valid until a per-action table is authored.
## A nonempty table must cover every action that uses this part.
@export var trajectories_by_behavior: Dictionary[StringName, Trajectory] = {}


func trajectory_for(definition: Resource) -> Trajectory:
	if trajectories_by_behavior.is_empty():
		return trajectory
	if definition == null:
		return null
	return trajectories_by_behavior.get(definition.behavior_id)


func reference_error(frame_count: int) -> String:
	if reference_mode != Mode.TRAJECTORY or trajectories_by_behavior.is_empty():
		return super.reference_error(frame_count)
	for id: StringName in trajectories_by_behavior:
		var entry := trajectories_by_behavior[id]
		if id.is_empty() or entry == null:
			return "受击轨迹缺少行为标识或轨迹资源"
		var problem := entry.validation_error()
		if not problem.is_empty():
			return "%s · %s" % [id, problem]
	return ""


func binding_error(definition: Resource, rig: Rig = null) -> String:
	if reference_mode == Mode.LOCAL:
		return ""
	if definition == null:
		return "请指定受击参考行为"
	if reference_mode == Mode.TRAJECTORY:
		var entry := trajectory_for(definition)
		if entry == null:
			return "%s 缺少受击轨迹" % definition.behavior_id
		if entry.positions.size() != definition.frame_count:
			return "%s 的受击轨迹为 %d 帧，行为为 %d 帧，请重新提取" % [
					definition.behavior_id, entry.positions.size(), definition.frame_count]
		return entry.validation_error()
	if reference_mode == Mode.SOCKET:
		if rig == null:
			return "挂点 %s 缺少角色骨架配置" % socket_id
		return rig.create_sampler().sample(definition, socket_id, 0).get("error", "")
	return "无效的受击区参照系"


func revision_default_fields() -> Dictionary:
	var defaults := super.revision_default_fields()
	defaults[&"trajectories_by_behavior"] = {}
	return defaults
