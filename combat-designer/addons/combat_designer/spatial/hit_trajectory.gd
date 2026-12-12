@tool
class_name CDHitTrajectory
extends Resource
## Bone transforms in the actor's local space, indexed by behavior frame.
@export var positions := PackedVector3Array()
@export var rotations_degrees := PackedVector3Array()
@export var scales := PackedVector3Array()
@export var source_clip: StringName
@export var source_socket: StringName
@export var source_revision: String

func validation_error() -> String:
	if positions.is_empty() or positions.size() != rotations_degrees.size() or positions.size() != scales.size():
		return "轨迹的位置、旋转和缩放键数量必须一致且非空"
	for i in positions.size():
		if not positions[i].is_finite() or not rotations_degrees[i].is_finite() or not scales[i].is_finite() or scales[i][scales[i].min_axis_index()] <= 0.0:
			return "第 %d 个轨迹键的变换无效" % i
	return ""

func _key(index: int) -> Transform3D:
	var basis := Basis.from_euler(rotations_degrees[index] * (PI / 180.0))
	return Transform3D(basis.scaled_local(scales[index]), positions[index])

func pose_at(frame: float) -> Transform3D:
	var index := clampf(frame, 0.0, float(positions.size() - 1))
	var lower := floori(index)
	var a := _key(lower)
	if index == lower:
		return a
	return a.interpolate_with(_key(lower + 1), index - lower)
