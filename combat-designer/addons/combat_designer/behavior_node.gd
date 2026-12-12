@tool
class_name CDBehaviorNode
extends Resource

const ConditionGroup = preload("condition_group.gd")
const Definition = preload("behavior_def.gd")

@export var node_id: StringName
@export var display_name: String
@export var definition: Definition
@export var rules: Array[Resource] = []
@export var entry_conditions: ConditionGroup
@export var variable_events: Array[Resource] = []
@export var blocked_globals: Array[StringName] = []
@export var end_target: StringName
@export var landing_target: StringName
## After a landing that allowed this action to finish, the next node can differ
## from the airborne successor. Leave empty to use the ordinary natural end.
@export var grounded_end_target: StringName


func natural_end_target(default_node: StringName, grounded: bool = false) -> StringName:
	if grounded and not grounded_end_target.is_empty():
		return grounded_end_target
	return default_node if end_target.is_empty() else end_target


func revision_default_fields() -> Dictionary:
	return {"grounded_end_target": &"", "entry_conditions":null, "variable_events":[]}
