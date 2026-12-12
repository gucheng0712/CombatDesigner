@tool
extends RefCounted
## Static sample-host pose mappings shared by the visible knight and its hit volumes.
## Gait, recoil and directional dodges also need gameplay state and stay in the host.
const HORIZONTAL := &"1H_Melee_Attack_Slice_Horizontal"
const DIAGONAL := &"1H_Melee_Attack_Slice_Diagonal"
const CHOP := &"1H_Melee_Attack_Chop"
const THRUST := &"1H_Melee_Attack_Stab"

# Keys are (combat frame, seconds within the source animation). The weapon tip
# reaches the front of the fighter during the authored active interval.
const FIRST_CUT := [
		Vector2(0, 0.0), Vector2(14, 0.178), Vector2(17, 0.207),
		Vector2(18, 0.242), Vector2(22, 0.271),
		Vector2(26, 0.385), Vector2(36, 0.63), Vector2(53, 1.0667),
]
const FOLLOW_CHOP := [
		Vector2(0, 0.05), Vector2(10, 0.425), Vector2(13, 0.546),
		Vector2(14, 0.577), Vector2(20, 0.598),
		Vector2(25, 0.68), Vector2(45, 1.0667),
]
const THIRD_CUT := [
		Vector2(0, 0.0), Vector2(13, 0.22), Vector2(19, 0.355),
		Vector2(20, 0.381), Vector2(26, 0.409),
		Vector2(32, 0.53), Vector2(45, 0.77), Vector2(61, 1.0),
]
const SPECIAL_STAB := [Vector2(0,0),Vector2(5,0.28),Vector2(7,0.350),Vector2(12,0.427),
		Vector2(18,0.83),Vector2(32,1.60)]
const AIR_CUT := [
		Vector2(0,0.04), Vector2(8,0.20), Vector2(15,0.34),
		Vector2(16,0.381), Vector2(22,0.409),
		Vector2(28,0.62), Vector2(36,0.82), Vector2(45,1.0)]
const HURT := [Vector2(0,0.12),Vector2(4,0.25),Vector2(15,0.667)]
const LAND := [Vector2(0,0.15),Vector2(2,0.3),Vector2(6,0.667)]
const AIR_LAND := [Vector2(0,0.04),Vector2(5,0.24),Vector2(10,0.32),Vector2(19,0.667)]


static func resolve(profile: StringName, frame: int) -> Dictionary:
	match profile:
		&"light_attack":
			return {"clip": HORIZONTAL, "time": _key_time(frame, FIRST_CUT)}
		&"light_follow":
			return {"clip": CHOP, "time": _key_time(frame, FOLLOW_CHOP)}
		&"light_third":
			return {"clip": DIAGONAL, "time": _key_time(frame, THIRD_CUT)}
		&"special":
			return {"clip": THRUST, "time": _key_time(frame, SPECIAL_STAB)}
		&"air_attack":
			return {"clip": DIAGONAL, "time": _key_time(frame, AIR_CUT)}
		&"jump":
			return {"clip": &"Jump_Start", "time": lerpf(0.25, 0.6, frame / 20.0)}
		&"land":
			return {"clip": &"Jump_Land", "time": _key_time(frame, LAND)}
		&"air_land":
			return {"clip": &"Jump_Land", "time": _key_time(frame, AIR_LAND)}
		&"hurt":
			return {"clip": &"Hit_A", "time": _key_time(frame, HURT)}
	return {}


static func _key_time(frame: int, keys: Array) -> float:
	var previous: Vector2 = keys[0]
	for i: int in range(1,keys.size()):
		var point: Vector2 = keys[i]
		if frame <= point.x:
			return remap(clampf(frame,previous.x,point.x),previous.x,point.x,previous.y,point.y)
		previous = point
	return previous.y
