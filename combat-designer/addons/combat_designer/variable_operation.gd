@tool
class_name CDVariableOperation
extends Resource
## Constant operand. Reset uses the declaration's default.
@export var variable_id: StringName
@export var operation: StringName = &"set"
@export_storage var value: Variant = false
