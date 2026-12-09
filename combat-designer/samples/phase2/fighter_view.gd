@tool
extends Node3D
## Render imported skeletal clips at the authoritative combat frame. The manual
## player never advances during render frames and never drives the physics body.
const KNIGHT := preload("res://samples/phase2/motion/knight.glb")
const PLAYER_ATLAS := preload("res://samples/phase2/motion/teal_atlas.png")
const MODEL_SCALE := 0.72
const TICK := 1.0 / 60.0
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
const LEGS := [&"upperleg.l",&"lowerleg.l",&"foot.l",&"toes.l",&"upperleg.r",&"lowerleg.r",&"foot.r",&"toes.r"]

var _model: Node3D
var _player: AnimationPlayer
var _rig: Skeleton3D
var _sword: MeshInstance3D
var _bones: Dictionary[StringName,int] = {}
var _sword_tip: Vector3
var _action: StringName = &""
var _definition: CDBehaviorDef
var _logic_frame := 0
var _action_ticks := 0
var _walk_phase := 0.0
var _last_position := Vector3.ZERO
var _clip: StringName = &""
var _time := 0.0
var _blend_origin: Array[Transform3D] = []
var _blend_ticks := 0
var _blend_total := 0
var _blend_weight := 1.0
var _shield_recoil := -1
var _gait: StringName = &"Idle"
var _dodge_clip: StringName = &"Dodge_Forward"

func build(is_player: bool) -> void:
	_model = KNIGHT.instantiate() as Node3D
	_model.name = "Knight"
	_model.scale = Vector3.ONE * MODEL_SCALE
	# The source rig looks toward glTF +Z; combat facing is Godot -Z.
	_model.rotation.y = PI
	add_child(_model)
	_player = _model.get_node("AnimationPlayer") as AnimationPlayer
	_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_rig = _model.get_node("Rig/Skeleton3D") as Skeleton3D
	for index: int in _rig.get_bone_count():
		_bones[_rig.get_bone_name(index)] = index
	_sword = _rig.get_node("handslot_r/1H_Sword") as MeshInstance3D
	_sword_tip = _sword.transform * Vector3(0, _sword.get_aabb().end.y, 0)
	if is_player:
		var team_material := _sword.get_active_material(0).duplicate() as StandardMaterial3D
		team_material.albedo_texture = PLAYER_ATLAS
		for part: Node in _rig.find_children("*","MeshInstance3D",true,false):
			(part as MeshInstance3D).material_override = team_material
	else:
		# Separate the silhouettes when the fighters overlap from above.
		(_rig.get_node("head/Knight_Helmet") as MeshInstance3D).hide()
	reset_pose(global_position)

func reset_pose(location: Vector3) -> void:
	_definition = null
	_last_position = location
	_action = &"idle"
	_logic_frame = 0
	_action_ticks = 0
	_walk_phase = 0.0
	_shield_recoil = -1
	_gait = &"Idle"
	_dodge_clip = &"Dodge_Forward"
	_blend_origin.clear()
	_blend_ticks = 0
	_blend_total = 0
	_blend_weight = 1.0
	_clip = &"Idle"
	_time = 0.0
	_sample(_clip,_time)

func block_impact() -> void:
	_shield_recoil = 0

func pose(action: String, frame: int, frozen: bool, location: Vector3,
		motion_direction: Vector3 = Vector3.ZERO, definition: CDBehaviorDef = null) -> void:
	var displacement := location-_last_position
	_last_position = location
	if frozen: return
	_definition = definition
	var profile := StringName(action) if definition == null or definition.pose_profile.is_empty() else definition.pose_profile
	var changed := _action != StringName(action)
	if profile == &"dodge" and (changed or frame == 0):
		var local_direction := global_basis.orthonormalized().inverse() * motion_direction
		_dodge_clip = _pick_dodge_clip(local_direction)
	if changed:
		_action_ticks = 0
		if profile != &"guard": _shield_recoil = -1
	else:
		_action_ticks += 1
	_action = StringName(action)
	_logic_frame = frame
	var previous_gait := _gait
	var local_motion := global_basis.orthonormalized().inverse() * Vector3(displacement.x,0,displacement.z)
	var speed := local_motion.length()/TICK
	_gait = _choose_gait(local_motion,speed)
	if _gait != &"Idle":
		# One full left/right cycle per distance travelled; half a stick produces
		# shorter advances of the same foot cycle rather than running in place.
		var cycle_metres := 1.42 if (_gait == &"Walking_A" or _gait == &"Walking_Backwards") else 2.35
		_walk_phase = fposmod(_walk_phase + local_motion.length()/cycle_metres, 1.0)
	var old_clip := _clip
	_select_clip(frame, profile)
	if changed or old_clip != _clip or (profile == &"guard" and previous_gait != _gait):
		# For a four-frame attack startup only one step is available to blend.
		_blend_total = 2 if profile in [&"light_follow",&"air_attack",&"hurt",&"land"] else 3
		_blend_ticks = 0
		_blend_origin = _capture_pose()
	# The guard keeps its upper body while the legs take real backward/side
	# steps. An airborne cut retains the curled jump legs instead of planting.
	var layer_clip: StringName = &""
	if profile == &"guard" and _gait != &"Idle": layer_clip = _gait
	elif profile == &"air_attack": layer_clip = &"Jump_Idle"
	var leg_poses: Array[Transform3D] = []
	if not layer_clip.is_empty():
		var phase := _walk_phase if profile == &"guard" else fposmod(_action_ticks*TICK,1.0)
		_sample(layer_clip,phase*_player.get_animation(layer_clip).length)
		for bone: StringName in LEGS: leg_poses.append(_rig.get_bone_pose(_bones[bone]))
	_sample(_clip,_time)
	for i: int in leg_poses.size(): _rig.set_bone_pose(_bones[LEGS[i]],leg_poses[i])
	if _blend_ticks < _blend_total:
		_blend_ticks += 1
		_blend_weight = smoothstep(0.0,1.0,float(_blend_ticks)/_blend_total)
		for i: int in _blend_origin.size():
			_rig.set_bone_pose(i,_blend_origin[i].interpolate_with(_rig.get_bone_pose(i),_blend_weight))
	else:
		_blend_weight = 1.0

func _choose_gait(motion: Vector3, speed: float) -> StringName:
	if speed < 0.035: return &"Idle"
	# A small hysteresis around diagonals avoids alternating clips each step.
	var side_bias := 0.87 if _gait in [&"Running_Strafe_Left",&"Running_Strafe_Right"] else 1.12
	if absf(motion.x) > absf(motion.z)*side_bias:
		return &"Running_Strafe_Left" if motion.x < 0.0 else &"Running_Strafe_Right"
	if motion.z > 0.0: return &"Walking_Backwards"
	return &"Walking_A" if speed < 2.7 else &"Running_A"

static func _pick_dodge_clip(local_direction: Vector3) -> StringName:
	# The physics path retains the exact direction, including diagonals.
	if absf(local_direction.x) > absf(local_direction.z) + 0.0001:
		return &"Dodge_Right" if local_direction.x > 0 else &"Dodge_Left"
	return &"Dodge_Backward" if local_direction.z > 0 else &"Dodge_Forward"

func _select_clip(frame: int, profile: StringName) -> void:
	if _definition != null and not _definition.animation_clip.is_empty():
		_clip = _definition.animation_clip if _player.has_animation(_definition.animation_clip) else &"Idle"
		_time = _definition.animation_time_at(frame, _player.get_animation(_clip).length)
		return
	match profile:
		&"light_attack":
			_clip = HORIZONTAL
			_time = _key_time(frame,FIRST_CUT)
		&"light_follow":
			_clip = CHOP
			_time = _key_time(frame,FOLLOW_CHOP)
		&"light_third":
			_clip = DIAGONAL
			_time = _key_time(frame,THIRD_CUT)
		&"special":
			_clip = THRUST
			_time = _key_time(frame,SPECIAL_STAB)
		&"air_attack":
			_clip = DIAGONAL
			_time = _key_time(frame,AIR_CUT)
		&"guard":
			if _shield_recoil >= 0:
				_clip = &"Block_Hit"
				_time = 0.11 + _shield_recoil*0.055
				_shield_recoil += 1
				if _shield_recoil >= 15: _shield_recoil = -1
			else:
				_clip = &"Blocking"
				_time = fposmod(_action_ticks*TICK,_player.get_animation(_clip).length)
		&"dodge":
			_clip = _dodge_clip
			_time = frame/15.0*_player.get_animation(_clip).length
		&"jump":
			_clip = &"Jump_Start"
			_time = lerpf(0.25,0.6,frame/20.0)
		&"fall":
			_clip = &"Jump_Idle"
			_time = fposmod(_action_ticks*TICK,_player.get_animation(_clip).length)
		&"land":
			_clip = &"Jump_Land"
			_time = _key_time(frame,LAND)
		&"air_land":
			_clip = &"Jump_Land"
			_time = _key_time(frame,AIR_LAND)
		&"hurt":
			_clip = &"Hit_A"
			_time = _key_time(frame,HURT)
		&"dead":
			_clip = &"Death_A"
			_time = minf(_action_ticks*TICK,_player.get_animation(_clip).length)
		_:
			_clip = _gait
			var length_seconds := _player.get_animation(_clip).length
			_time = fposmod(_action_ticks*TICK,length_seconds) if _clip == &"Idle" else _walk_phase*length_seconds

func _sample(clip: StringName, time: float) -> void:
	if _player.assigned_animation != clip: _player.play(clip,0.0)
	_player.seek(clampf(time,0.0,_player.get_animation(clip).length),true,true)

## Scrubbing starts from one reproducible neutral pose. Only the initial blend
## and the requested absolute frame are sampled; no simulation or inputs run.
func preview_pose(definition: CDBehaviorDef, frame: int) -> Dictionary:
	var target := clampi(frame, 0, maxi(0, definition.frame_count-1))
	var missing_clip := not definition.animation_clip.is_empty() and not _player.has_animation(definition.animation_clip)
	reset_pose(global_position)
	for startup in range(mini(target, 3)+1):
		pose(definition.behavior_id, startup, false, global_position, -global_basis.z, definition)
	if target > 3:
		_action_ticks = target-1
		pose(definition.behavior_id, target, false, global_position, -global_basis.z, definition)
	var result := animation_state()
	if missing_clip:
		result["warning"] = "模型缺少动画片段 " + String(definition.animation_clip)
	return result

func _capture_pose() -> Array[Transform3D]:
	var result: Array[Transform3D] = []
	for index: int in _rig.get_bone_count(): result.append(_rig.get_bone_pose(index))
	return result

static func _key_time(frame: int, keys: Array) -> float:
	var previous: Vector2 = keys[0]
	for i: int in range(1,keys.size()):
		var point: Vector2 = keys[i]
		if frame <= point.x:
			return remap(clampf(frame,previous.x,point.x),previous.x,point.x,previous.y,point.y)
		previous = point
	return previous.y

## Expose the actual sampled, blended skeleton for the package's movement
## diagnostics. All landmarks are in world space. Forward is a direction.
func motion_landmarks() -> Dictionary:
	var sword_socket := _rig.global_transform * _rig.get_bone_global_pose(_bones[&"handslot.r"])
	return {"hips":_bone_world(&"hips"),"sword_hand":sword_socket.origin,
			"sword_tip":sword_socket*_sword_tip,"shield_hand":_bone_world(&"handslot.l"),
			"left_ankle":_bone_world(&"foot.l"),"right_ankle":_bone_world(&"foot.r"),
			"forward":-global_basis.z.normalized()}

func _bone_world(bone: StringName) -> Vector3:
	return _rig.global_transform * _rig.get_bone_global_pose(_bones[bone]).origin

func animation_state() -> Dictionary:
	return {"clip":_clip,"time":_time,"action":_action,"logic_frame":_logic_frame,"blend_weight":_blend_weight}
