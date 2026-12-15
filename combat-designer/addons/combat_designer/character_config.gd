@tool
class_name CDCharacterConfig
extends Resource

const Graph = preload("behavior_graph.gd")
const Rig = preload("spatial/pose_rig.gd")
const Attack = preload("spatial/attack_region.gd")

@export var graph: Graph
@export var initial_node: StringName
@export var hurt_node: StringName
@export var normal_reaction: StringName
@export var launch_reaction: StringName
@export var heavy_reaction: StringName
@export var death_node: StringName
@export var pose_rig: Rig

## Projects can register one default character per additional graph for direct graph editing.
static func configured_characters() -> Array[CDCharacterConfig]:
	var paths := PackedStringArray([str(ProjectSettings.get_setting("combat_designer/authoring/character", ""))])
	paths.append_array(ProjectSettings.get_setting("combat_designer/authoring/characters", PackedStringArray()))
	var roles: Array[CDCharacterConfig] = []
	for path in paths:
		if path.is_empty() or not ResourceLoader.exists(path):
			continue
		var role := ResourceLoader.load(path) as CDCharacterConfig
		if role != null and role.graph != null:
			roles.append(role)
	return roles


static func for_graph(path: String) -> CDCharacterConfig:
	for role in configured_characters():
		if role.graph.resource_path == path:
			return role
	return null


static func for_action(path: String) -> CDCharacterConfig:
	if path.is_empty():
		return null
	for role in configured_characters():
		for node: Graph.BehaviorNode in role.graph.nodes:
			if node != null and node.definition != null and node.definition.resource_path == path:
				return role
	return null


func validation_errors(known_extensions: Dictionary = {}, candidate: Graph = null) -> PackedStringArray:
	var selected := candidate if candidate != null else graph
	if selected == null:
		return PackedStringArray(["graph: missing"])
	var errors := selected.validation_errors(known_extensions)
	for field: String in ["initial_node", "hurt_node", "death_node"]:
		if selected.node_for(get(field)) == null:
			errors.append("%s: unknown node '%s'" % [field, get(field)])
	for field: String in ["normal_reaction","launch_reaction","heavy_reaction"]:
		if get(field) != &"" and selected.node_for(get(field)) == null:
			errors.append("%s: unknown reaction '%s'" % [field,get(field)])
	var sampler: Rig.Sampler
	for resource: Resource in selected.nodes:
		var node := resource as Graph.BehaviorNode
		if node == null or node.definition == null:
			continue
		for item: Resource in node.definition.tracks:
			var track := item as Graph.Track
			if track == null:
				continue
			if track.kind == &"spawn" and not track.socket.is_empty():
				if pose_rig != null and sampler == null: sampler = pose_rig.create_sampler()
				if not sampler or sampler.sample(node.definition,track.socket,track.start_frame).has("error"):
					errors.append("%s/%s/socket: %s 无效" % [node.node_id,track.track_id,track.socket])
			for entry: Resource in (track.skill.regions if track.skill else track.regions):
				var region := entry as Attack
				if region == null: continue
				var mapping := [hurt_node, normal_reaction, launch_reaction, heavy_reaction]
				if region.reaction_type < 0 or region.reaction_type >= mapping.size() or mapping[region.reaction_type] == &"":
					errors.append("%s/%s/%s/reaction_type: 缺少受击映射 %d" % [node.node_id,track.track_id,region.region_id,region.reaction_type])
				if region.reference_mode != 1:
					continue
				if pose_rig != null and sampler == null:
					sampler = pose_rig.create_sampler()
				var result: Dictionary = sampler.sample(node.definition, region.socket_id, track.start_frame) if sampler else {"error":"缺少角色骨架配置"}
				if result.has("error"):
					errors.append("%s/%s/%s/%s: %s" % [node.node_id, track.track_id, region.region_id, region.socket_id, result.error])
	return errors
