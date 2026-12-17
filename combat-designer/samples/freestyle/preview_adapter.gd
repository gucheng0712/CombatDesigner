@tool
extends Node3D
## Sample the same poses as the playable cast. Seeking must not blend
## from the previous frame selected in the editor.

const FlowCamera = preload("flow_camera.gd")
const Assassin = preload("assassin_view.gd")

class ScrubView extends "flow_view.gd":
	var _state: Dictionary

	func _sample_hero(_action: StringName, clip: StringName, time: float, tilt: float, yaw: float, bank: float) -> void:
		_body.rotation = Vector3(tilt, yaw, bank)
		var seconds := clampf(time, 0., 1.) * _player.get_animation(clip).length
		_player.play(clip, 0.0)
		_player.seek(seconds, true, true)
		# AnimationPlayer clears current_animation when seeking to the last key.
		_state = {"clip": clip, "time": seconds}

	func sample(action: StringName, frame: int, duration: int) -> Dictionary:
		_clock = frame
		_stride = fposmod(.08 + frame * .035, 1.)
		_old_action = action
		var air := action in [&"chase", &"air1", &"air2", &"air3", &"step", &"fall", &"double_jump", &"plunge",
			&"kick1", &"kick2", &"kick3", &"grab"] or (action==&"slam" and frame<Assassin.Lotus.IMPACT) or (assassin and action==&"jump")
		pose(action, frame, duration, Vector3.FORWARD, air)
		if assassin: return {"clip":action, "time":frame/60.}
		return _state

var _actor := ScrubView.new()
var _assassin: ScrubView
var _elite := preload("training_golem.gd").new()


func build(_is_player: bool) -> void:
	add_child(_actor)
	_actor.build(true, 0)
	add_child(_elite)
	_elite.build(0)
	_elite.make_elite()
	_elite.visible = false


func reset_pose(_at: Vector3) -> void:
	if _assassin: _assassin.visible = false
	_elite.visible = false
	_actor.visible = true
	_actor.sample(&"idle", 0, 1)


func preview_pose(definition: CDBehaviorDef, frame: int) -> Dictionary:
	frame = clampi(frame, 0, definition.frame_count - 1)
	var action := definition.pose_profile if not definition.pose_profile.is_empty() else definition.behavior_id
	if _assassin: _assassin.visible = false
	_elite.transform = Transform3D.IDENTITY
	_elite.visible = preload("elite_duel.gd").LOCK_LEAD.has(definition.behavior_id)
	_actor.visible = not _elite.visible
	if _elite.visible:
		return _elite.sample(definition, frame)
	# A Timeline draft is a deep copy. Shared action names retain their
	# character through pose_profile even if resource_path is empty.
	if action in Assassin.ACTIONS or String(action).begins_with("assassin/"):
		action = StringName(String(action).trim_prefix("assassin/"))
		if not _assassin:
			_assassin = ScrubView.new()
			add_child(_assassin)
			_assassin.build(true,0,true)
			_assassin.assassin.scrub = true
		_actor.visible = false
		_assassin.visible = true
		if action in [&"grab", &"slam"]:
			_elite.visible = true
			_elite.sample_throw(frame if action==&"slam" else 0)
		return _assassin.sample(action,frame,definition.frame_count)
	return _actor.sample(action,frame,definition.frame_count)


func preview_camera_impulse(action: StringName, segment: StringName, outcome: StringName, custom: CDCameraImpulse) -> CDCameraImpulse:
	return FlowCamera.profile(action, segment, outcome, custom)
