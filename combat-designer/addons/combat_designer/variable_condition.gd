@tool
class_name CDVariableCondition
extends Resource

@export var variable_id: StringName
@export var comparator: StringName = &"=="
@export_storage var value: Variant = false


func matches(actual: Variant) -> bool:
	if typeof(actual) != typeof(value): return false
	match comparator:
		&"==": return actual == value
		&"!=": return actual != value
		&">": return actual > value
		&">=": return actual >= value
		&"<": return actual < value
		&"<=": return actual <= value
	return false
