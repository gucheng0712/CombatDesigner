@tool
class_name CDVariableEvent
extends Resource
## Bound in the graph, so a shared behavior never depends on a graph's variables.
@export var trigger: StringName = &"enter"
@export var track_id: StringName
@export var operations: Array[Resource] = []
