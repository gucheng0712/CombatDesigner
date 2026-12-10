@tool
class_name CDCharacterConfig
extends Resource

const Graph = preload("behavior_graph.gd")

@export var graph: Graph
@export var initial_node: StringName
@export var hurt_node: StringName
@export var death_node: StringName

func validation_errors(known_extensions: Dictionary = {}) -> PackedStringArray:
	if graph == null:
		return PackedStringArray(["graph: missing"])
	var errors := graph.validation_errors(known_extensions)
	for field: String in ["initial_node", "hurt_node", "death_node"]:
		if graph.node_for(get(field)) == null:
			errors.append("%s: unknown node '%s'" % [field, get(field)])
	return errors
