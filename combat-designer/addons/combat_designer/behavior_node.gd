@tool
class_name CDBehaviorNode
extends Resource

const Definition = preload("behavior_def.gd")

@export var node_id: StringName
@export var display_name: String
@export var definition: Definition
@export var rules: Array[Resource] = []
@export var blocked_globals: Array[StringName] = []
@export var end_target: StringName
@export var landing_target: StringName


func natural_end_target(default_node: StringName) -> StringName:
	return default_node if end_target.is_empty() else end_target
