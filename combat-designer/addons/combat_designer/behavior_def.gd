@tool
class_name CDBehaviorDef
extends Resource
## Authored data shared by every actor using this behavior.
## Execution state belongs to the combat world.

const Track = preload("behavior_track.gd")
const Motion = preload("motion_asset.gd")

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
## Grounded forward curves only. Zero keeps the authored travel unchanged.
@export var ground_warp_extra: float = 0.0
## Horizontal separation between actor centres at the end of assisted travel.
@export var ground_warp_stop: float = 0.9
## Half-open motion interval. -1 uses the behavior's final boundary (legacy resources).
@export var motion_start_frame: int = 0
@export var motion_end_frame: int = -1
@export var motion_local_direction: Vector3 = Vector3.FORWARD
## Orient the curve once using the winning input's world movement direction.
## A neutral input uses facing at startup. Other curves follow the actor's facing.
@export var motion_uses_input: bool = false
@export var exit_speed: float = 0.0
@export var gravity_scale: float = 1.0
@export_group("空中控制")
## Hold height for this interval only. Release with zero vertical momentum.
@export var air_hold_start: int = 0
@export var air_hold_frames: int = 0
## Extra time at the apex of a confirmed upward reaction. Never applies on a block.
@export var target_float_frames: int = 0
## An eligible transition supplies a target. The movement solver bounds each correction.
@export var assist_frames: int = 0
@export var assist_speed: float = 3.0
@export var assist_range: float = 2.4
@export var air_pull_speed: float = 0.0
@export var chase_lift: float = 0.0
@export_group("进入速度")
@export var override_horizontal_speed: bool = false
## Local right and forward in metres per second.
@export var entry_horizontal_velocity := Vector2.ZERO
@export var override_vertical_speed: bool = false
@export var entry_vertical_speed: float = 0.0
@export_group("动画位移")
@export_enum("时间轴曲线", "动画根运动", "提取位移曲线") var motion_source: int = 0
@export var root_animation: Animation
@export var root_track: NodePath
@export var extracted_motion: Motion


func revision_default_fields() -> Dictionary:
	return {"ground_warp_extra":0.0,"ground_warp_stop":0.9,
		"air_hold_start":0, "air_hold_frames":0, "target_float_frames":0,
		"assist_frames":0, "assist_speed":3.0, "assist_range":2.4, "air_pull_speed":0.0, "chase_lift":0.0,
		"override_horizontal_speed":false, "entry_horizontal_velocity":Vector2.ZERO,
		"override_vertical_speed":false, "entry_vertical_speed":0.0, "motion_source":0,
		"root_animation":null, "root_track":NodePath(), "extracted_motion":null}


func holds_height(frame: int) -> bool:
	return frame >= air_hold_start and frame < air_hold_start + air_hold_frames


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


## Displacement from entry through the first 'boundary' executed frames.
func local_motion_at_boundary(boundary: int) -> Vector3:
	if motion_source == 0:
		return motion_axis(Vector3.FORWARD) * motion_at_boundary(boundary)
	var sample := clampi(boundary - 1, 0, frame_count - 1)
	if motion_source == 1:
		return Motion.root_offset(self, sample)
	if extracted_motion != null and extracted_motion.right != null and extracted_motion.forward != null:
		return extracted_motion.position(sample, frame_count) - extracted_motion.position(0, frame_count)
	return Vector3.ZERO


func motion_axis(forward: Vector3) -> Vector3:
	if motion_local_direction == Vector3.FORWARD:
		return forward
	var axis := motion_local_direction.normalized()
	return forward.cross(Vector3.UP) * axis.x - forward * axis.z


func attack_for(id: StringName) -> Track:
	for item: Resource in tracks:
		var track := item as Track
		if track != null and track.kind == &"attack" and track.track_id == id:
			return track
	return null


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
