@tool
extends RefCounted
## Sample local bone tracks without advancing a scene clock or executing animation events.
var error := ""
var _clips: Dictionary = {}
var _chains: Dictionary = {}
var _rest: Dictionary = {}
var _root_bone: StringName
var _root_rest := Transform3D.IDENTITY
var _rig_to_actor := Transform3D.IDENTITY
var _sockets: Dictionary
var _default_clip: StringName
var _profile_resolver: Script
var _motion_scale: float = 1.0

func _init(profile: Resource) -> void:
	_sockets = profile.sockets.duplicate()
	_root_bone = profile.motion_root_bone
	_default_clip = profile.default_clip
	_profile_resolver = profile.profile_resolver
	if _profile_resolver != null and not _profile_resolver.has_method("resolve"):
		error = "姿态映射脚本缺少静态方法 resolve(profile, frame)"
		return
	if profile.model == null:
		error = "缺少骨架场景"
		return
	var model: Node = profile.model.instantiate()
	var skeleton := model.get_node_or_null(profile.skeleton_path) as Skeleton3D
	var player := model.get_node_or_null(profile.player_path) as AnimationPlayer
	if skeleton == null or player == null:
		error = "无法解析骨架或动画播放器路径"
	else:
		_compile(profile, model, skeleton, player)
	model.free()

func _compile(profile: Resource, model: Node, skeleton: Skeleton3D, player: AnimationPlayer) -> void:
	_motion_scale = skeleton.motion_scale
	var transform := Transform3D.IDENTITY
	var current: Node = skeleton
	while current != model.get_parent():
		if current is Node3D:
			transform = (current as Node3D).transform * transform
		current = current.get_parent()
	_rig_to_actor = profile.model_to_actor * transform
	for i in skeleton.get_bone_count():
		var bone := skeleton.get_bone_name(i)
		_rest[bone] = skeleton.get_bone_rest(i)
		var chain: Array[StringName] = []
		var parent := i
		while parent >= 0:
			chain.push_front(skeleton.get_bone_name(parent))
			parent = skeleton.get_bone_parent(parent)
		_chains[bone] = chain
	if not _root_bone.is_empty():
		var index := skeleton.find_bone(_root_bone)
		if index < 0:
			error = "找不到整体运动根骨骼 %s" % _root_bone
			return
		_root_rest = skeleton.get_bone_global_rest(index)
	var playback_root := player.get_node_or_null(player.root_node)
	if playback_root == null:
		error = "动画播放根路径无效"
		return
	var skel_path := String(playback_root.get_path_to(skeleton))
	for name in player.get_animation_list():
		var anim := player.get_animation(name)
		var tracks: Dictionary = {}
		for i in anim.get_track_count():
			var path := anim.track_get_path(i)
			if not anim.track_is_enabled(i) or anim.track_get_key_count(i) == 0 or String(path.get_concatenated_names()) != skel_path or path.get_subname_count() != 1:
				continue
			var bone := path.get_subname(0)
			if not tracks.has(bone):
				tracks[bone] = {}
			tracks[bone][anim.track_get_type(i)] = i
		_clips[StringName(name)] = {"animation":anim, "tracks":tracks}

func _global_pose(bone: StringName, clip: Dictionary, time: float) -> Transform3D:
	var pose := Transform3D.IDENTITY
	var animation: Animation = clip.animation
	for ancestor: StringName in _chains[bone]:
		var rest: Transform3D = _rest[ancestor]
		var tracks: Dictionary = clip.tracks.get(ancestor, {})
		var position := rest.origin
		var rotation := rest.basis.get_rotation_quaternion()
		var scale := rest.basis.get_scale()
		if tracks.has(Animation.TYPE_POSITION_3D):
			# AnimationMixer post-processes animated position keys, not the rest transform.
			position = animation.position_track_interpolate(tracks[Animation.TYPE_POSITION_3D], time) * _motion_scale
		if tracks.has(Animation.TYPE_ROTATION_3D):
			rotation = animation.rotation_track_interpolate(tracks[Animation.TYPE_ROTATION_3D], time)
		if tracks.has(Animation.TYPE_SCALE_3D):
			scale = animation.scale_track_interpolate(tracks[Animation.TYPE_SCALE_3D], time)
		pose *= Transform3D(Basis(rotation).scaled_local(scale), position)
	return pose

func sample(definition: Resource, socket: StringName, frame: int) -> Dictionary:
	if not error.is_empty():
		return {"error":error}
	var bone: StringName = _sockets.get(socket, &"")
	if not _chains.has(bone):
		return {"error":"缺少挂点映射 %s → %s" % [socket, bone]}
	var name: StringName = definition.animation_clip
	var mapped: Dictionary = {}
	if name.is_empty() and _profile_resolver != null:
		var profile: StringName = definition.pose_profile
		if profile.is_empty():
			profile = definition.behavior_id
		mapped = _profile_resolver.call("resolve", profile, frame)
		if not mapped.has("clip") or not mapped.has("time") or not is_finite(mapped.time):
			return {"error":"姿态 %s 无固定采样映射，请为行为指定动画片段" % profile}
		name = mapped.clip
	elif name.is_empty():
		name = _default_clip
	if not _clips.has(name):
		return {"error":"找不到动画片段 %s" % name}
	var clip: Dictionary = _clips[name]
	var animation: Animation = clip.animation
	var time: float = definition.animation_time_at(frame, animation.length) if mapped.is_empty() else clampf(mapped.time, 0.0, animation.length)
	var pose := _global_pose(bone, clip, time)
	if not _root_bone.is_empty() and _root_bone in _chains[bone]:
		pose = _root_rest * _global_pose(_root_bone, clip, time).affine_inverse() * pose
	return {"transform":_rig_to_actor * pose, "bone":bone, "clip":name, "time":time}
