@tool
extends Node3D
## Sample the same poses as the playable swordsman. Seeking must not blend
## from the previous frame selected in the editor.

const FlowCamera = preload("flow_camera.gd")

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
		var air := action in [&"chase", &"air1", &"air2", &"air3", &"step", &"fall", &"double_jump", &"plunge"]
		pose(action, frame, duration, Vector3.FORWARD, air)
		return _state

var _actor := ScrubView.new()
var _elite := preload("training_golem.gd").new()


func build(_is_player: bool) -> void:
	add_child(_actor)
	_actor.build(true, 0)
	add_child(_elite)
	_elite.build(0)
	_elite.make_elite()
	_elite.visible = false


func reset_pose(_at: Vector3) -> void:
	_elite.visible = false
	_actor.visible = true
	_actor.sample(&"idle", 0, 1)


func preview_pose(definition: CDBehaviorDef, frame: int) -> Dictionary:
	_elite.visible = preload("elite_duel.gd").LOCK_LEAD.has(definition.behavior_id)
	_actor.visible = not _elite.visible
	if _elite.visible:
		return _elite.sample(definition, clampi(frame, 0, definition.frame_count - 1))
	var action := definition.pose_profile if not definition.pose_profile.is_empty() else definition.behavior_id
	return _actor.sample(action, clampi(frame, 0, definition.frame_count - 1), definition.frame_count)


func preview_camera_impulse(action: StringName, segment: StringName, outcome: StringName, custom: CDCameraImpulse) -> CDCameraImpulse:
	return FlowCamera.profile(action, segment, outcome, custom)
