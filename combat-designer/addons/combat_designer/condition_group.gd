@tool
class_name CDConditionGroup
extends Resource
## A null group is unrestricted. Empty groups are invalid, never implicitly true.
const Condition = preload("variable_condition.gd")

@export var mode: StringName = &"all"
@export var conditions: Array[Resource] = []


func matches(values: Dictionary, inspect: Callable = Callable()) -> bool:
	var all_required := mode == &"all"
	for row: Resource in conditions:
		var passed := false
		if row is Condition:
			var actual: Variant = values.get(row.variable_id)
			passed = row.matches(actual)
			if inspect.is_valid(): inspect.call(row, actual, passed)
		elif row is CDConditionGroup:
			passed = row.matches(values, inspect)
		if passed != all_required: return passed
	return all_required and not conditions.is_empty()
