@tool
class_name CDPoseRig
extends Resource
const Sampler = preload("pose_sampler.gd")
const Trajectory = preload("hit_trajectory.gd")
@export var model: PackedScene
@export var skeleton_path: NodePath
@export var player_path: NodePath
@export var model_to_actor := Transform3D.IDENTITY
@export var sockets: Dictionary[StringName, StringName] = {}
## Optional animated root removed from descendant socket transforms.
@export var motion_root_bone: StringName
@export var default_clip: StringName
## Optional project script with static resolve(profile, frame) -> {clip, time}.
## Explicit animation_clip always takes precedence over project pose profiles.
@export var profile_resolver: Script
@export_range(0,30) var blend_frames: int = 0

func create_sampler() -> Sampler:
	return Sampler.new(self)

## Returns a detached proposal. The authoring UI owns confirmation and persistence.
func extract_trajectory(definition: Resource, socket: StringName) -> Dictionary:
	var errors := PackedStringArray()
	if definition == null or definition.frame_count < 1:
		errors.append("缺少有效的行为或帧范围")
		return {"errors":errors}
	var sampler := create_sampler()
	var result := Trajectory.new()
	result.source_socket = socket
	for frame in definition.frame_count:
		var sample := sampler.sample(definition, socket, frame)
		if sample.has("error"):
			errors.append("%s / %s / %s" % [definition.behavior_id, socket, sample.error])
			return {"errors":errors}
		var transform: Transform3D = sample.transform
		result.source_clip = sample.clip
		result.positions.append(transform.origin)
		result.rotations_degrees.append(transform.basis.orthonormalized().get_euler() * (180.0 / PI))
		result.scales.append(transform.basis.get_scale())
	var hash_context := HashingContext.new()
	hash_context.start(HashingContext.HASH_SHA256)
	hash_context.update(var_to_bytes([model.resource_path, skeleton_path, sockets.get(socket),
			result.source_clip, definition.animation_start, definition.animation_end,
			definition.animation_sampling, definition.loop, result.positions, result.rotations_degrees, result.scales]))
	result.source_revision = hash_context.finish().hex_encode()
	return {"errors":errors, "trajectory":result}
