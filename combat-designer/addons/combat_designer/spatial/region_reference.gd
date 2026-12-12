@tool
extends Resource
const Trajectory = preload("hit_trajectory.gd")
enum Mode { LOCAL, SOCKET, TRAJECTORY }
@export_enum("角色局部", "骨骼挂点", "局部轨迹") var reference_mode: int = Mode.LOCAL
@export var socket_id: StringName
@export var trajectory: Trajectory

func reference_error(frame_count: int) -> String:
	match reference_mode:
		Mode.LOCAL:
			return ""
		Mode.SOCKET:
			return "挂点标识为空" if socket_id.is_empty() else ""
		Mode.TRAJECTORY:
			if trajectory == null:
				return "缺少提取轨迹"
			if frame_count > 0 and trajectory.positions.size() != frame_count:
				return "提取轨迹帧数与行为不同，请重新提取或调整轨迹"
			return trajectory.validation_error()
	return "无效的区域参照系"

func revision_default_fields() -> Dictionary:
	return {&"reference_mode":Mode.LOCAL, &"socket_id":&"", &"trajectory":null}
