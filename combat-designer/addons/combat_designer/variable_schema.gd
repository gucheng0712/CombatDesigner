@tool
extends RefCounted
## One traversal for validation, reference lookup and atomic variable renames.
const Definition = preload("variable_definition.gd")
const Condition = preload("variable_condition.gd")
const Operation = preload("variable_operation.gd")
const Group = preload("condition_group.gd")
const Event = preload("variable_event.gd")

var errors := PackedStringArray()
var references: Array[Dictionary] = []
var _bindings: Array[Resource] = []
var _ids: Dictionary = {}
var _search: StringName
var _node: StringName
var _rule: StringName


func scan(graph: Resource, search: StringName = &"") -> void:
	_search = search
	for item: Resource in graph.variables:
		var def := item as Definition
		if def == null:
			errors.append("variables: 缺少变量定义")
			continue
		var key := def.variable_id
		if not String(key).is_valid_identifier() or _ids.has(key):
			errors.append("variables/%s: 变量标识无效或重复" % key)
		_ids[key] = def
		if not def.accepts(def.default_value):
			errors.append("variables/%s: 默认值与类型不符" % key)
		elif def.kind == &"int":
			if (def.has_min and def.has_max and def.min_value > def.max_value) or def.bounded(def.default_value) != def.default_value:
				errors.append("variables/%s: 上下限或默认值越界" % key)
		elif def.has_min or def.has_max:
			errors.append("variables/%s: 布尔变量不能设置范围" % key)
	_events(graph.variable_events, null)
	_rules(graph.global_rules)
	var skills := {}
	for node: Resource in graph.nodes:
		if node == null or not "node_id" in node: continue
		_node = node.node_id
		if node.definition:
			for track: Resource in node.definition.tracks:
				if not track or not "skill" in track or not track.skill: continue
				var path := "%s/%s" % [track.track_id, track.skill.skill_id]
				if skills.get_or_add(track.skill.skill_id, track.skill) != track.skill:
					errors.append(_location(path + "/skill_id 重复"))
				if track.skill.notify_hit:
					_operations([track.skill.notify_hit], path + "/notify_hit")
		_group(node.entry_conditions, "entry_conditions", 1)
		_events(node.variable_events, node)
		_rules(node.rules)


func rename_bindings(new_id: StringName) -> void:
	for item: Resource in _bindings: item.variable_id = new_id


func _location(field: String) -> String:
	var owner := "global" if _node.is_empty() else String(_node)
	if not _rule.is_empty(): owner += "/" + String(_rule)
	return owner + "/" + field


func _reference(item: Resource, field: String, event: Event = null) -> Definition:
	var key: StringName = item.variable_id
	if not _ids.has(key):
		errors.append("%s: 未声明的变量 %s" % [_location(field), key])
	if not _search.is_empty() and _search == key:
		_bindings.append(item)
		references.append({"node":_node, "rule":_rule, "location":_location(field), "field":field,
				"trigger":event.trigger if event else &"", "track":event.track_id if event else &""})
	return _ids.get(key) as Definition


func _rules(rules: Array) -> void:
	for rule: Resource in rules:
		if rule == null or not "rule_id" in rule: continue
		_rule = rule.rule_id
		_group(rule.variable_conditions, "variable_conditions", 1)
		_operations(rule.variable_operations, "variable_operations")
	_rule = &""


func _group(group: Group, field: String, depth: int) -> void:
	if group == null: return
	if depth > 2 or group.conditions.is_empty() or group.mode not in [&"all", &"any"]:
		errors.append("%s: 条件组须有条件，支持全部或任一，最多两层" % _location(field))
		return
	for i: int in group.conditions.size():
		var child := field + "/" + str(i)
		var item := group.conditions[i]
		if item is Group:
			_group(item, child, depth + 1)
		elif item is Condition:
			var def := _reference(item, child)
			if def == null: continue
			if not def.accepts(item.value) or (item.comparator not in [&"==", &"!="] and (
					def.kind != &"int" or item.comparator not in [&"<", &"<=", &">", &">="])):
				errors.append("%s: %s 的比较符或值类型无效" % [_location(child), def.variable_id])
		else:
			errors.append("%s: 缺少变量条件" % _location(child))


func _events(events: Array, node: Resource) -> void:
	var seen := {}
	for item: Resource in events:
		var event := item as Event
		if event == null:
			errors.append("%s: 缺少变量事件" % _location("variable_events"))
			continue
		var field := "variable_events/" + String(event.trigger) + "/" + String(event.track_id)
		var valid := event.trigger in [&"land", &"interrupted"] if node == null else event.trigger in [&"enter", &"exit", &"event", &"hit"]
		if node != null and event.trigger in [&"event", &"hit"]:
			var kind := &"attack" if event.trigger == &"hit" else &"event"
			valid = false
			if node.definition != null:
				for track: Resource in node.definition.tracks:
					if track != null and track.track_id == event.track_id and track.kind == kind:
						valid = true
						break
		elif not event.track_id.is_empty():
			valid = false
		if not valid or seen.has(field) or event.operations.is_empty():
			errors.append("%s: 事件、关联轨道或操作列表无效，不能重复绑定" % _location(field))
		seen[field] = true
		_operations(event.operations, field, event)


static func valid_operation(def: Definition, op: Operation) -> bool:
	if def == null or op == null: return false
	match op.operation:
		&"reset": return true
		&"set": return def.accepts(op.value)
		&"add", &"subtract": return def.kind == &"int" and op.value is int and op.value >= 0
	return false


func _operations(ops: Array, field: String, event: Event = null) -> void:
	for i: int in ops.size():
		var op := ops[i] as Operation
		var child := field + "/" + str(i)
		if op == null or not valid_operation(_reference(op, child, event), op):
			errors.append("%s: 变量修改类型或操作数无效" % _location(child))
