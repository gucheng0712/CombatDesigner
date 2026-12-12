@tool
class_name CDMotionAsset
extends Resource
## Horizontal root samples in character-local metres. The final key at 1.0
## stores the clip endpoint for the interval between consecutive cycles.

@export var right: Curve
@export var forward: Curve
@export var source_path: String
@export var source_revision: String
@export var track_path: NodePath
@export var clip_begin: float
@export var clip_end: float
@export var frames: int
@export var sampling: int
@export var looping: bool


static func errors(definition: Resource) -> PackedStringArray:
	var anim: Animation = definition.root_animation
	if anim == null:
		return PackedStringArray(["缺少根运动动画"])
	var track: int = anim.find_track(definition.root_track, Animation.TYPE_POSITION_3D)
	if track < 0 or not anim.track_is_enabled(track) or anim.track_get_key_count(track) == 0:
		return PackedStringArray(["根轨道 %s 缺失或无可用位置键" % definition.root_track])
	var begin: float = definition.animation_start
	var end: float = anim.length if definition.animation_end == -1.0 else definition.animation_end
	if definition.frame_count < 1 or not is_finite(begin) or not is_finite(end) or begin < 0.0 or end <= begin or end > anim.length:
		return PackedStringArray(["根运动的采样范围须落在有效片段内"])
	return PackedStringArray()


static func _root_position(definition: Resource, anim: Animation, track: int, sample: int) -> Vector3:
	var time: float = definition.animation_time_at(sample, anim.length)
	if sample == definition.frame_count:
		time = anim.length if definition.animation_end < 0.0 else definition.animation_end
	# An imported looping pose may interpolate from the last root key back to
	# the first. Locomotion must hold its endpoint across that unkeyed tail.
	var last := anim.track_get_key_count(track) - 1
	var position: Vector3
	if time <= anim.track_get_key_time(track, 0):
		position = anim.track_get_key_value(track, 0)
	elif time >= anim.track_get_key_time(track, last):
		position = anim.track_get_key_value(track, last)
	else:
		position = anim.position_track_interpolate(track, time)
	return Vector3(position.x, 0, position.z)


static func root_delta(definition: Resource, frame: int, wrap: bool) -> Vector3:
	if definition.frame_count <= 1 or (frame == 0 and not wrap):
		return Vector3.ZERO
	var animation: Animation = definition.root_animation
	var track := animation.find_track(definition.root_track, Animation.TYPE_POSITION_3D)
	if frame == 0:
		frame = definition.frame_count
	return _root_position(definition, animation, track, frame) - _root_position(definition, animation, track, frame - 1)


static func root_offset(definition: Resource, sample: int) -> Vector3:
	var anim: Animation = definition.root_animation
	if anim == null:
		return Vector3.ZERO
	var track := anim.find_track(definition.root_track, Animation.TYPE_POSITION_3D)
	if track < 0 or anim.track_get_key_count(track) == 0:
		return Vector3.ZERO
	return _root_position(definition, anim, track, sample) - _root_position(definition, anim, track, 0)


static func _curve(values: PackedFloat32Array) -> Curve:
	var curve := Curve.new()
	var low := 0.0
	var high := 0.0
	for value in values:
		low = minf(low, value)
		high = maxf(high, value)
	curve.min_value = minf(-0.01, low)
	curve.max_value = maxf(0.01, high)
	for i in values.size():
		curve.add_point(Vector2(float(i) / (values.size()-1), values[i]), 0, 0, Curve.TANGENT_LINEAR, Curve.TANGENT_LINEAR)
	return curve


static func extract(definition: Resource) -> CDMotionAsset:
	if not errors(definition).is_empty():
		return null
	var result := new()
	var animation: Animation = definition.root_animation
	result.source_path = animation.resource_path
	result.track_path = definition.root_track
	result.clip_begin = definition.animation_start
	result.clip_end = animation.length if definition.animation_end < 0 else definition.animation_end
	result.frames = definition.frame_count
	result.sampling = definition.animation_sampling
	result.looping = definition.loop
	var track := animation.find_track(result.track_path, Animation.TYPE_POSITION_3D)
	var origin := _root_position(definition, animation, track, 0)
	var xs := PackedFloat32Array()
	var forward_values := PackedFloat32Array()
	for i in range(result.frames + 1):
		var offset := _root_position(definition, animation, track, i) - origin
		xs.append(offset.x)
		forward_values.append(-offset.z)
	result.right = _curve(xs)
	result.forward = _curve(forward_values)
	result.source_revision = var_to_str([result.track_path, result.clip_begin, result.clip_end,
			result.sampling, result.looping, xs, forward_values]).sha256_text()
	return result


func position(sample: int, count: int) -> Vector3:
	var time := clampf(float(sample) / count, 0, 1)
	return Vector3(right.sample(time), 0, -forward.sample(time))


func delta(frame: int, count: int, wrap: bool) -> Vector3:
	if count <= 1 or (frame == 0 and not wrap):
		return Vector3.ZERO
	if frame == 0:
		frame = count
	return position(frame, count) - position(frame-1, count)
