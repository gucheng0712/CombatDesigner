class_name CDVariableState
extends RefCounted
## Actor-local values. Contact and landing proposals are visible to arbitration,
## but remain absent from committed snapshots until every actor has decided.
const Definition = preload("variable_definition.gd")
const Operation = preload("variable_operation.gd")
const Event = preload("variable_event.gd")
const Schema = preload("variable_schema.gd")
const INT_MAX := 9223372036854775807
const INT_MIN := -INT_MAX - 1

var values: Dictionary = {}
var history: Dictionary = {}
var _definitions: Dictionary = {}
var _land_resets: Array[Resource] = []
var _pending: Array[Dictionary] = []
var _trial: Dictionary = {}


func initialize(declarations: Array, step: int, initial: StringName) -> void:
	for def: Definition in declarations:
		_definitions[def.variable_id] = def
		values[def.variable_id] = def.default_value
		history[def.variable_id] = {"variable_id":def.variable_id, "before":null, "after":def.default_value,
				"world_step":step, "reason":"initial", "source":initial, "track":&"", "operation":&"reset"}
		if def.reset_on_land:
			var reset := Operation.new()
			reset.variable_id = def.variable_id
			reset.operation = &"reset"
			_land_resets.append(reset)


func current() -> Dictionary:
	return values if _pending.is_empty() else _trial


## During arbitration the committed history can be one or more hits behind.
## Report the same proposal as the condition, without publishing it early.
func latest_change(key: StringName, step: int, source: StringName) -> Dictionary:
	for i: int in range(_pending.size() - 1, -1, -1):
		if _pending[i].variable_id == key:
			var item := _pending[i].duplicate()
			item.merge({"world_step":step, "source":source, "pending":true})
			return item
	return history.get(key, {})


func valid_request(operations: Variant) -> bool:
	if not operations is Array: return false
	for item: Variant in operations:
		if not item is Operation or not Schema.valid_operation(_definitions.get(item.variable_id), item):
			return false
	return true


func event(bindings: Array, reason: StringName, track: StringName = &"", target: StringName = &"") -> void:
	if reason == &"land": stage(_land_resets, reason)
	for binding: Event in bindings:
		if binding.trigger == reason and binding.track_id == track:
			stage(binding.operations, reason, track, target)
			break


func stage(operations: Array, reason: StringName, track: StringName = &"", target: StringName = &"") -> void:
	if operations.is_empty(): return
	if _pending.is_empty(): _trial = values.duplicate()
	for op: Operation in operations:
		var key := op.variable_id
		var def: Definition = _definitions[key]
		var before: Variant = _trial[key]
		var after: Variant = _result(def, op, before)
		_trial[key] = after
		var row := {"variable_id":key, "reason":String(reason), "operation":op.operation,
				"before":before, "after":after, "track":track}
		if not target.is_empty(): row["target_actor"] = target
		_pending.append(row)


static func _result(def: Definition, op: Operation, before: Variant) -> Variant:
	if op.operation == &"reset": return def.default_value
	if def.kind == &"bool": return op.value
	var n: int = op.value
	# Validate operands before staging. Saturate before integer overflow.
	match op.operation:
		&"add": n = INT_MAX if before > INT_MAX - n else before + n
		&"subtract": n = INT_MIN if before < INT_MIN + n else before - n
	return def.bounded(n)


func has_changes() -> bool:
	return not _pending.is_empty()


func commit(step: int, source: StringName, report: Callable) -> void:
	for change: Dictionary in _pending:
		change.world_step = step
		change.source = source
		values[change.variable_id] = change.after
		history[change.variable_id] = change
		if report.is_valid(): report.call(change)
	_pending.clear()
	_trial.clear()
