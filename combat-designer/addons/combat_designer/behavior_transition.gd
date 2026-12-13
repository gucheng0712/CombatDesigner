@tool
class_name CDBehaviorTransition
extends Resource
## A rule owns its destination and costs. An input is spent only on commit.

const ConditionGroup = preload("condition_group.gd")

@export var rule_id: StringName
@export var intent: StringName
@export var target: StringName
@export var window_id: StringName
@export var priority: int = 0
@export var cost: int = 0
@export var cooldown_steps: int = 0
@export var consume_same_batch: bool = true
@export var on_release: bool = false
@export var required_hit: StringName
## ANY confirms the segment only. ACTION commits one of its normal hits.
@export_enum("Any hit", "Action target") var target_scope: int = 0
@export var target_alive := false
@export var target_airborne := false
@export var target_distance := 0.0
@export var target_height := 0.0
@export var target_clear_path := false
@export var target_fallback := true
@export var required_direction: StringName
@export var direction_at_decision: bool = false
@export_enum("Any", "Ground", "Air") var footing: int = 0
## Smaller order wins a priority tie. Ambiguous overlaps are invalid.
@export var order: int = 0
@export var overrides_global: StringName
@export var replace_global: bool = false
@export var pair_with_entry: bool = false
@export var chord_intent: StringName
@export var chord_steps: int = 0
## While this chord window is open, let either key wait this many world steps
## before it can commit a competing single. Zero leaves singles immediate.
@export var wait_steps: int = 0
@export var extensions: Array[Resource] = []
@export var variable_conditions: ConditionGroup
@export var variable_operations: Array[Resource] = []


func revision_default_fields() -> Dictionary:
	return {"variable_conditions":null, "variable_operations":[], "target_scope":0, "target_alive":false,
			"target_airborne":false, "target_distance":0.0, "target_height":0.0,
			"target_clear_path":false, "target_fallback":true}
