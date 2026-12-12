extends RefCounted
## Logical snapshots are per actor. Teleport drops both endpoints of every sweep.
const Rig = preload("pose_rig.gd")
const Reference = preload("region_reference.gd")
const Hurt = preload("hurt_region.gd")
var bindings: Dictionary = {}
var frames: Dictionary = {}

func bind(id: StringName, rig: Rig) -> void:
	frames.erase(id)
	if rig == null:
		bindings.erase(id)
	else:
		bindings[id] = {"rig":rig, "sampler":rig.create_sampler()}

func update(id: StringName, actor: RefCounted) -> void:
	var previous: Dictionary = frames.get(id, {})
	if actor.frozen_this_step and not previous.is_empty():
		previous["previous_frame"] = previous.frame
		previous["from"] = previous.to
		return
	var same: bool = previous.get("execution", -1) == actor.execution
	var previous_frame: int = previous.frame if same else actor.frame
	var from: Dictionary = previous.get("to", {})
	var to: Dictionary = {}
	var blend_from: Dictionary = previous.get("blend_from", {}) if same else from
	var age: int = int(previous.get("age", 0)) + 1 if same else 1
	if bindings.has(id):
		var binding: Dictionary = bindings[id]
		var rig: Rig = binding.rig
		for socket: StringName in rig.sockets:
			var value: Dictionary = binding.sampler.sample(actor.behavior, socket, actor.frame)
			if value.has("transform") and blend_from.get(socket, {}).has("transform") and age < rig.blend_frames:
				var old: Transform3D = blend_from[socket].transform
				value.transform = old.interpolate_with(value.transform, smoothstep(0.0, 1.0, float(age) / rig.blend_frames))
			to[socket] = value
	frames[id] = {"execution":actor.execution, "frame":actor.frame, "previous_frame":previous_frame,
			"from":from if not from.is_empty() else to, "to":to, "age":age, "blend_from":blend_from,
			"definition":actor.behavior}

func endpoints(id: StringName, ref: Reference, opening: bool) -> Dictionary:
	if ref == null or ref.reference_mode == Reference.Mode.LOCAL:
		return {}
	var record: Dictionary = frames[id]
	var hurt := ref as Hurt
	var mapped_hurt := hurt != null and ref.reference_mode == Reference.Mode.TRAJECTORY
	var error := hurt.binding_error(record.definition) if mapped_hurt else ref.reference_error(record.definition.frame_count)
	if not error.is_empty():
		return {"error":error}
	var first: Transform3D
	var last: Transform3D
	if ref.reference_mode == Reference.Mode.TRAJECTORY:
		var trajectory := hurt.trajectory_for(record.definition) if mapped_hurt else ref.trajectory
		last = trajectory.pose_at(record.frame)
		first = trajectory.pose_at(record.previous_frame)
	else:
		var value: Dictionary = record.to.get(ref.socket_id, {"error":"缺少角色挂点 %s" % ref.socket_id})
		if value.has("error"):
			return value
		last = value.transform
		first = record.from.get(ref.socket_id, {}).get("transform", last)
	return {"first":last if opening else first, "last":last}
