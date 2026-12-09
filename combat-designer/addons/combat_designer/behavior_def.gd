@tool
class_name CDBehaviorDef
extends Resource
## Authored data shared by every actor using this behavior.
## Execution state belongs to the combat world.

const Track = preload("behavior_track.gd")

@export var behavior_id: StringName
## An optional host pose profile survives copying a behavior under a new ID.
@export var pose_profile: StringName
## An explicit clip overrides the host profile. Bounds are in source seconds.
@export var animation_clip: StringName
@export var animation_start: float = 0.0
@export var animation_end: float = -1.0
@export_enum("按动作类型", "首末姿态对齐", "取帧区间起点") var animation_sampling: int = 0
@export var schema_version: int = 1
@export var frame_count: int = 1
@export var free_action: bool = false
@export var loop: bool = false
@export var end_behavior: StringName
@export var tracks: Array[Resource] = []
@export var transitions: Array[Resource] = []
## Empty landing destination continues this execution on the ground.
@export var landing_behavior: StringName
@export var launch_speed: float = 0.0
@export var ground_speed: float = 0.0
@export var turn_during_action: bool = false
@export var motion_curve: Curve
@export var motion_distance: float = 0.0
## Half-open motion interval. -1 uses the behavior's final boundary (legacy resources).
@export var motion_start_frame: int = 0
@export var motion_end_frame: int = -1
@export var motion_local_direction: Vector3 = Vector3.FORWARD
## Orient the curve once using the winning input's world movement direction.
## A neutral input uses facing at startup. Other curves follow the actor's facing.
@export var motion_uses_input: bool = false
@export var exit_speed: float = 0.0
@export var gravity_scale: float = 1.0


func motion_fraction_at(boundary: int) -> float:
	if motion_curve == null:
		return 0.0
	var last := frame_count if motion_end_frame == -1 else motion_end_frame
	var span := last - motion_start_frame
	if span <= 0:
		return 0.0
	var t := clampf(float(boundary - motion_start_frame) / span, 0.0, 1.0)
	return motion_curve.sample(t)


func motion_at_boundary(boundary: int) -> float:
	return motion_distance * (motion_fraction_at(boundary) - motion_fraction_at(0))


func motion_axis(forward: Vector3) -> Vector3:
	if motion_local_direction == Vector3.FORWARD:
		return forward
	var axis := motion_local_direction.normalized()
	return forward.cross(Vector3.UP) * axis.x - forward * axis.z


func find_window(id: StringName) -> Track:
	for item: Resource in tracks:
		var track := item as Track
		if track != null and track.kind == &"window" and track.track_id == id:
			return track
	return null


func animation_time_at(frame: int, clip_length: float) -> float:
	var start := clampf(animation_start, 0.0, clip_length)
	var end := clip_length if animation_end < 0.0 else clampf(animation_end, start, clip_length)
	if frame_count <= 1:
		return start
	var use_intervals := animation_sampling == 2 or (animation_sampling == 0 and loop)
	var span := frame_count if use_intervals else frame_count - 1
	return lerpf(start, end, float(clampi(frame, 0, frame_count - 1)) / span)
