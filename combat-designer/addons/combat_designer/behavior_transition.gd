@tool
class_name CDBehaviorTransition
extends Resource
## A rule owns its destination and costs. An input is spent only on commit.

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
@export var required_direction: StringName
@export var direction_at_decision: bool = false
@export_enum("Any", "Ground", "Air") var footing: int = 0
