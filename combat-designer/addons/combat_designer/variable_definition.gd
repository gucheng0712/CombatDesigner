@tool
class_name CDVariableDefinition
extends Resource
## Graph-local declaration. A running actor never writes to this resource.

@export var variable_id: StringName
@export var display_name: String
@export var group: String
@export_multiline var description: String
@export var kind: StringName = &"bool"
@export_storage var default_value: Variant = false
@export var has_min: bool = false
@export var min_value: int = 0
@export var has_max: bool = false
@export var max_value: int = 0
@export var reset_on_land: bool = false


func accepts(value: Variant) -> bool:
	return (kind == &"bool" and value is bool) or (kind == &"int" and value is int)


func bounded(value: int) -> int:
	if has_min: value = maxi(value, min_value)
	if has_max: value = mini(value, max_value)
	return value
