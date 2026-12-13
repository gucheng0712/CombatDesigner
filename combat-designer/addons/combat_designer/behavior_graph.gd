@tool
class_name CDBehaviorGraph
extends Resource
## The graph owns transitions. Shared definitions own frames, tracks and windows.

const VariableDefinition = preload("variable_definition.gd")
const VariableSchema = preload("variable_schema.gd")
const BehaviorNode = preload("behavior_node.gd")
const Definition = preload("behavior_def.gd")
const Rule = preload("behavior_transition.gd")
const Track = preload("behavior_track.gd")
const Library = preload("behavior_library.gd")
const ExtensionRef = preload("extension_ref.gd")

@export var schema_version: int = 1
@export var graph_id: StringName
@export var nodes: Array[Resource] = []
@export var global_rules: Array[Resource] = []
@export var variables: Array[Resource] = []
@export var variable_events: Array[Resource] = []


func revision_default_fields() -> Dictionary:
	return {"variables":[], "variable_events":[]}


func variable_for(id: StringName) -> VariableDefinition:
	for item: Resource in variables:
		if item is VariableDefinition and item.variable_id == id: return item
	return null


func variable_references(id: StringName) -> Array[Dictionary]:
	var schema := VariableSchema.new()
	schema.scan(self, id)
	return schema.references


func rename_variable(old_id: StringName, new_id: StringName) -> bool:
	var def := variable_for(old_id)
	if def == null or not String(new_id).is_valid_identifier(): return false
	if old_id == new_id: return true
	if variable_for(new_id) != null: return false
	var schema := VariableSchema.new()
	schema.scan(self, old_id)
	schema.rename_bindings(new_id)
	def.variable_id = new_id
	return true


func node_for(id: StringName) -> BehaviorNode:
	for resource: Resource in nodes:
		var node := resource as BehaviorNode
		if node != null and node.node_id == id:
			return node
	return null


static func from_definitions(definitions: Array, id: StringName = &"legacy") -> CDBehaviorGraph:
	var graph: CDBehaviorGraph = load("res://addons/combat_designer/behavior_graph.gd").new()
	graph.graph_id = id
	for value: Resource in definitions:
		var definition := value as Definition
		var node := BehaviorNode.new()
		node.node_id = definition.behavior_id
		node.definition = definition
		node.end_target = definition.end_behavior
		node.landing_target = definition.landing_behavior
		for rule: Resource in definition.transitions:
			node.rules.append(rule.duplicate(true))
		graph.nodes.append(node)
	return graph


func validation_errors(known_extensions: Dictionary = {}) -> PackedStringArray:
	var schema := VariableSchema.new()
	schema.scan(self)
	var errors := schema.errors
	if schema_version != 1 or graph_id.is_empty() or nodes.is_empty():
		errors.append("graph: invalid schema_version, graph_id or empty nodes")
	var ids: Dictionary = {}
	var globals: Dictionary = {}
	for resource: Resource in global_rules:
		var rule := resource as Rule
		if rule == null or rule.rule_id.is_empty() or globals.has(rule.rule_id):
			errors.append("global_rules: invalid or duplicate rule")
			continue
		globals[rule.rule_id] = rule
	for resource: Resource in nodes:
		var node := resource as BehaviorNode
		if node == null or node.node_id.is_empty() or ids.has(node.node_id):
			errors.append("nodes: missing or duplicate identifier %s" % (node.node_id if node else &""))
			continue
		ids[node.node_id] = true
		if node.definition == null:
			errors.append("%s/definition: missing" % node.node_id)
			continue
		for issue: Dictionary in Library.diagnostics(node.definition, false):
			if issue.severity == "error":
				errors.append("%s/%s: %s" % [node.node_id, issue.field, issue.message])
		for resource_track: Resource in node.definition.tracks:
			var track := resource_track as Track
			if track != null and track.extension != null:
				_validate_extension(track.extension, known_extensions, "%s/%s" % [node.node_id, track.track_id], errors)
				if track.kind not in [&"event", &"effect"]:
					errors.append("%s/%s: extension requires event or effect" % [node.node_id,track.track_id])
		if not node.definition.loop and not node.end_target.is_empty() and node_for(node.end_target) == null:
			errors.append("%s/end_target: missing destination %s" % [node.node_id, node.end_target])
		if not node.landing_target.is_empty() and node_for(node.landing_target) == null:
			errors.append("%s/landing_target: missing destination %s" % [node.node_id, node.landing_target])
		if not node.grounded_end_target.is_empty() and node_for(node.grounded_end_target) == null:
			errors.append("%s/grounded_end_target: missing destination %s" % [node.node_id, node.grounded_end_target])
		_validate_rules(node, globals, known_extensions, errors)
	return errors


func _validate_rules(node: BehaviorNode, globals: Dictionary, extensions: Dictionary, errors: PackedStringArray) -> void:
	var suppressed: Array[StringName] = node.blocked_globals.duplicate()
	for id: StringName in suppressed:
		if not globals.has(id):
			errors.append("%s/blocked_globals: unknown %s" % [node.node_id, id])
	var names: Dictionary = globals.duplicate()
	var effective: Array[Resource] = []
	for resource: Resource in node.rules:
		var local := resource as Rule
		if local == null:
			errors.append("%s/rules: missing rule" % node.node_id)
			continue
		if names.has(local.rule_id):
			errors.append("%s/%s: duplicate rule identifier" % [node.node_id,local.rule_id])
		names[local.rule_id] = local
		if not local.overrides_global.is_empty():
			if not globals.has(local.overrides_global):
				errors.append("%s/%s: unknown global override" % [node.node_id,local.rule_id])
			if local.replace_global:
				suppressed.append(local.overrides_global)
		elif local.replace_global:
			errors.append("%s/%s: replacement needs a named global" % [node.node_id,local.rule_id])
		effective.append(local)
	for global: Rule in globals.values():
		if not suppressed.has(global.rule_id):
			effective.append(global)
	var checked: Array[Rule] = []
	for rule: Rule in effective:
		var location := "%s/%s" % [node.node_id,rule.rule_id]
		if rule.rule_id.is_empty() or rule.intent.is_empty() or node_for(rule.target) == null:
			errors.append("%s/target: missing identifier, intent or destination '%s'" % [location,rule.target])
		if rule.cost < 0 or rule.cooldown_steps < 0 or rule.chord_steps < 0 or rule.wait_steps < 0:
			errors.append("%s/cost: negative cost or duration" % location)
		if rule.pair_with_entry and not rule.on_release or not rule.chord_intent.is_empty() and (rule.on_release or rule.chord_intent == rule.intent):
			errors.append("%s/intent: invalid release/chord configuration" % location)
		if rule.required_direction not in [&"", &"forward", &"back"] or rule.footing not in [0,1,2]:
			errors.append("%s/direction: unknown condition" % location)
		if rule.target_scope not in [0,1] or (rule.required_hit.is_empty() and (rule.target_scope == 1 or rule.target_alive)):
			errors.append("%s/target_scope: 需要有效的命中范围和攻击段" % location)
		if rule.target_scope == 0 and (rule.target_airborne or rule.target_distance != 0 or rule.target_height != 0 or rule.target_clear_path or not rule.target_fallback):
			errors.append("%s/target_scope: 距离、浮空、遮挡与回退需选择行动对象" % location)
		if rule.target_distance < 0 or rule.target_height < 0 or not is_finite(rule.target_distance) or not is_finite(rule.target_height):
			errors.append("%s/target_distance: 距离和高差应为有限非负数" % location)
		if not rule.required_hit.is_empty():
			var found := false
			for resource_track: Resource in node.definition.tracks:
				var track := resource_track as Track
				if track != null and track.kind == &"attack" and track.track_id == rule.required_hit:
					found = true
			if not found:
				errors.append("%s/required_hit: unknown segment %s" % [location,rule.required_hit])
		for descriptor: Resource in rule.extensions:
			_validate_extension(descriptor, extensions, location, errors)
		var window := node.definition.find_window(rule.window_id)
		if window == null and (not rule.window_id.is_empty() or not globals.has(rule.rule_id)):
			errors.append("%s/window_id: missing window %s" % [location,rule.window_id])
			continue
		for other: Rule in checked:
			if other.priority != rule.priority or other.order != rule.order:
				continue
			if rule.overrides_global == other.rule_id or other.overrides_global == rule.rule_id:
				continue
			var prior_window := node.definition.find_window(other.window_id)
			if window == null or prior_window == null or (window.start_frame < prior_window.end_frame and prior_window.start_frame < window.end_frame):
				errors.append("%s/order: unresolved priority and order with %s" % [location,other.rule_id])
		checked.append(rule)


static func _validate_extension(value: Resource, registry: Dictionary, location: String, errors: PackedStringArray) -> void:
	var descriptor := value as ExtensionRef
	if descriptor == null or not registry.has(descriptor.type_id):
		errors.append("%s/extension: missing type %s" % [location,descriptor.type_id if descriptor else &""])
		return
	var problem: String = registry[descriptor.type_id].validate(descriptor.parameters.duplicate(true))
	if not problem.is_empty():
		errors.append("%s/%s: %s" % [location,descriptor.type_id,problem])


## Hosts can also enter nodes from scripts. Unreachable nodes are advisory.
func reachability_warnings(entry_and_reaction_ids: Array) -> PackedStringArray:
	var warnings := PackedStringArray()
	var visited: Dictionary = {}
	var queue: Array = entry_and_reaction_ids.duplicate()
	while not queue.is_empty():
		var id := StringName(queue.pop_back())
		if id.is_empty() or visited.has(id):
			continue
		visited[id] = true
		var node := node_for(id)
		if node == null:
			continue
		queue.append(node.end_target)
		queue.append(node.landing_target)
		if node.definition != null and not node.definition.loop:
			queue.append(node.grounded_end_target)
		var masked: Array[StringName] = node.blocked_globals.duplicate()
		for resource: Resource in node.rules:
			var rule := resource as Rule
			if rule != null:
				queue.append(rule.target)
				if rule.replace_global:
					masked.append(rule.overrides_global)
		for resource: Resource in global_rules:
			var rule := resource as Rule
			if rule != null and not masked.has(rule.rule_id):
				queue.append(rule.target)
	for resource: Resource in nodes:
		var node := resource as BehaviorNode
		if node != null and not visited.has(node.node_id):
			warnings.append("%s: no declared path from configured entries; may be entered by script" % node.node_id)
		if node == null or node.definition == null or node.definition.loop: continue
		for item: Resource in node.rules + global_rules:
			var rule := item as Rule
			if rule == null or rule.required_hit.is_empty() or not rule.extensions.is_empty(): continue
			if item in global_rules and (rule.rule_id in node.blocked_globals or node.rules.any(func(r: Resource)->bool: return r != null and r.replace_global and r.overrides_global == rule.rule_id)): continue
			var window := node.definition.find_window(rule.window_id)
			if window == null: continue
			var earliest := 2147483647
			for track: Track in node.definition.tracks:
				if track and track.kind == &"attack" and track.track_id == rule.required_hit:
					earliest = mini(earliest,track.start_frame)
			if earliest != 2147483647 and earliest >= window.end_frame:
				warnings.append("%s/%s/%s: 窗口 [%d,%d) 早于必需段 %s 的首帧 %d" % [node.node_id,rule.rule_id,rule.window_id,window.start_frame,window.end_frame,rule.required_hit,earliest])
	return warnings


## Content-based revision includes shared definitions and their authored subresources.
func revision() -> String:
	return JSON.stringify(_content(self)).sha256_text()


static func _content(value: Variant) -> Variant:
	if value is Resource:
		var resource := value as Resource
		var result: Dictionary = {"class":resource.get_class()}
		if resource.get_script() != null:
			result["script"] = resource.get_script().resource_path
		# Older saved graphs predate these optional fields. Include them in
		# the revision only when their effective value differs from that baseline.
		var defaults: Dictionary = resource.call("revision_default_fields") if resource.has_method("revision_default_fields") else {}
		for property: Dictionary in resource.get_property_list():
			var key: String = property.name
			if defaults.has(key) and resource.get(key) == defaults[key]:
				continue
			if int(property.usage) & PROPERTY_USAGE_STORAGE and key not in ["resource_local_to_scene","resource_name","resource_path","resource_scene_unique_id","script"]:
				result[key] = _content(resource.get(key))
		return result
	if value is Array:
		var list: Array = []
		for item: Variant in value:
			list.append(_content(item))
		return list
	if value is Dictionary:
		var mapping: Dictionary = {}
		for key: Variant in value:
			mapping[key] = _content(value[key])
		return mapping
	return var_to_str(value)
