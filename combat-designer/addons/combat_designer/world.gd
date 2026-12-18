extends RefCounted

## Fixed-step, scene-independent single-player combat world.
## Inputs and adapter results belong to one world step. Returned traces own
## their data and can be retained across later steps or a reset.
const Actor = preload("actor_state.gd")
const Batch = preload("contact_batch.gd")
const Definition = preload("behavior_def.gd")
const Library = preload("behavior_library.gd")
const Track = preload("behavior_track.gd")
const Transition = preload("behavior_transition.gd")
const ValueRules = preload("value_rules.gd")
const Config = preload("character_config.gd")
const Graph = preload("behavior_graph.gd")
const RuleTrace = preload("rule_trace.gd")
const ExtensionType = preload("extension_type.gd")
const ExtensionRef = preload("extension_ref.gd")
const VariableState = preload("variable_state.gd")
const VariableCondition = preload("variable_condition.gd")
const Selector = preload("target_selector.gd")
const Skills = preload("skill_sim.gd")
var skills: Skills
var manual_target: Callable
var occluded: Callable
var detailed_targets := false
var observe_detail: Callable
var _retired := {}

func segment_outcomes(id: StringName, segment: StringName) -> Dictionary:
	if not _actors.has(id): return {}
	return _actors[id].target_results.get(segment,{}).duplicate(true)

## A host can break a manual lock while the target is still alive, e.g.
## outside the camera leash. A queued action cannot inherit a new target.
func expire_lock(id: StringName, target: StringName) -> void:
	if target.is_empty() or not _actors.has(id): return
	for input: Dictionary in _actors[id].inputs:
		if input.get("locked_at_press", &"") == target:
			input.expired_lock = true


## Call between world steps. Display names can be reused, instance IDs cannot.
func remove_actor(id: StringName) -> void:
	if not _actors.has(id): return
	_release_effects(_actors[id])
	if skills:
		var before := skills.events.size()
		skills.remove(id)
		for index: int in range(before, skills.events.size()):
			_detail(_actors[id],"entity","leave",null,{},skills.events[index])
	_ids.erase(id)
	_actors.erase(id)
	_starts.erase(id)
	_retired[id] = true
	values.remove_actor(id)
	for other: Actor in _actors.values():
		if other.motion_target == id: other.motion_target = &""
		if other.execution_aim_target == id: other.execution_aim_target = &""

const NO_DETAIL: Dictionary = {}

var _trace := RuleTrace.new()
var trace_capacity: int:
	get:
		return _trace.capacity
	set(value):
		_trace.capacity = value
var _extensions: Dictionary = {}
var _graph_definitions: Dictionary = {}
var _graph_versions: Dictionary = {}
var _decision_stage := "initial"
const FREE_START_SETTING := "combat_designer/timing/free_start_at_step_end"
var free_start_at_step_end: bool

func register_extension(id: StringName, implementation: ExtensionType) -> bool:
	if id.is_empty() or implementation == null or _extensions.has(id):
		return false
	_extensions[id] = implementation
	return true

func trace_report() -> Dictionary:
	var rows := _trace.records()
	var revisions: Dictionary = {}
	for actor: Actor in _actors.values():
		revisions[actor.id] = actor.revision
	return {"records": rows, "revision_by_actor": revisions, "truncated": _trace.truncated,
			"first_step": rows.front().world_step if not rows.is_empty() else 0,
			"last_step": rows.back().world_step if not rows.is_empty() else 0}

func node_for(id: StringName) -> StringName:
	var actor := _actors.get(id) as Actor
	if actor == null:
		return &""
	return actor.node.node_id if actor.node != null else actor.behavior.behavior_id

## UI / external queries never execute an event, consume input or add trace rows.
func variable_value(id: StringName, key: StringName, fallback: Variant = null) -> Variant:
	var actor := _actors.get(id) as Actor
	if actor == null or actor.variables == null: return fallback
	return actor.variables.values.get(key, fallback)


func variable_history(id: StringName) -> Dictionary:
	var actor := _actors.get(id) as Actor
	return actor.variables.history.duplicate(true) if actor != null and actor.variables != null else {}


func can_enter(id: StringName, target: StringName) -> bool:
	var actor := _actors.get(id) as Actor
	if actor == null: return false
	if actor.graph == null: return _definitions.has(target)
	var node := actor.graph.node_for(target)
	return node != null and (node.entry_conditions == null or (actor.variables != null and
			node.entry_conditions.matches(actor.variables.values)))


func variable_check(id: StringName, rule: Transition) -> bool:
	var actor := _actors.get(id) as Actor
	if actor == null or rule == null or not can_enter(id, rule.target): return false
	return rule.variable_conditions == null or (actor.variables != null and rule.variable_conditions.matches(actor.variables.values))


func _report_condition(condition: VariableCondition, actual: Variant, passed: bool, actor: Actor,
		scope: String, target: StringName, rule: Transition, input: Dictionary) -> void:
	_detail(actor, "condition", "variable", rule, input, {"variable_id":condition.variable_id,
			"scope":scope, "actual":actual, "expected":condition.value, "comparator":condition.comparator,
			"passed":passed, "target":target, "last_change":actor.variables.latest_change(condition.variable_id, world_step, node_for(actor.id))})


func _variable_failure(actor: Actor, target: StringName, rule: Transition = null,
		input: Dictionary = {}, trace: bool = true) -> String:
	if actor.variables == null: return ""
	var values_now := actor.variables.current()
	var log_check := trace and trace_capacity > 0
	if rule != null and rule.variable_conditions != null:
		var edge_report := _report_condition.bind(actor, "rule", target, rule, input) if log_check else Callable()
		if not rule.variable_conditions.matches(values_now, edge_report): return "variable_condition"
	var entry := actor.graph.node_for(target).entry_conditions
	if entry != null:
		var entry_report := _report_condition.bind(actor, "entry", target, rule, input) if log_check else Callable()
		if not entry.matches(values_now, entry_report): return "entry_condition"
	return ""


func _report_change(change: Dictionary, actor: Actor, rule: Transition) -> void:
	_detail(actor, "variable", change.reason, rule, {}, change)


func _commit_variables(actor: Actor, rule: Transition = null) -> void:
	if actor.variables == null or not actor.variables.has_changes(): return
	var report := _report_change.bind(actor, rule) if trace_capacity > 0 else Callable()
	actor.variables.commit(world_step, node_for(actor.id), report)


func _node_event(actor: Actor, trigger: StringName, track: StringName = &"") -> void:
	if actor.variables == null or actor.node.variable_events.is_empty(): return
	actor.variables.event(actor.node.variable_events, trigger, track)
	_commit_variables(actor)


func add_graph_actor(id: StringName, config: Config, stamina: int = 10, health: int = 100) -> bool:
	if config == null or id.is_empty() or _starts.has(id) or _retired.has(id) or stamina < 0 or health <= 0:
		return false
	var errors := config.validation_errors(_extensions)
	if not skills and errors.is_empty():
		for node: Graph.BehaviorNode in config.graph.nodes:
			for row: Track in node.definition.tracks:
				if row.kind == &"spawn":
					skills = Skills.new()
					break
	for existing: Dictionary in _starts.values():
		if not existing.has("graph"): continue
		for pair: Array in [[existing.graph,config.normal_reaction,config.launch_reaction,config.heavy_reaction],[config.graph,existing.normal,existing.launch,existing.heavy]]:
			for node: Graph.BehaviorNode in pair[0].nodes:
				if not node or not node.definition: continue
				for track: Track in node.definition.tracks:
					if track == null: continue
					for region: Resource in (track.skill.regions if track.skill else track.regions):
						if region and region.reaction_type in [1,2,3] and pair[region.reaction_type] == &"":
							errors.append("%s/%s/%s: 缺少对方受击映射" % [node.node_id,track.track_id,region.region_id])
	if not errors.is_empty():
		push_error("\n".join(errors))
		return false
	var revision := config.graph.revision()
	if not _graph_versions.has(revision):
		_graph_versions[revision] = config.graph.duplicate_deep(Resource.DEEP_DUPLICATE_ALL)
	var graph: Graph = _graph_versions[revision]
	for node: Resource in graph.nodes:
		_graph_definitions[node.definition.behavior_id] = node.definition
	_starts[id] = {"initial":config.initial_node, "stamina":stamina, "health":health,
			"normal":config.normal_reaction, "launch":config.launch_reaction, "heavy":config.heavy_reaction, "reaction":config.hurt_node, "death":config.death_node, "graph":graph, "revision":revision, "graph_path":config.graph.resource_path}
	_ids.append(id)
	_spawn(id)
	_ids.sort_custom(_actor_precedes)
	return true

var values: ValueRules
var retain_on_interrupt: Array[StringName] = []
var world_step: int = 0
var paused: bool = false
## A host may request just the committed step number on gameplay-only ticks.
## snapshot() remains available on demand; gameplay ledgers stay active.
var record_steps: bool = true
## Invoked after every actor has produced its active frame, before any numerical trial.
var spatial_step: Callable
## Optional host policy after all spatial and independent attacks have been
## collected. Returns the contacts to arbitrate and any new reaction inputs.
var contact_step: Callable
## World-space reaction velocity selected by the same arbitration as the hurt action.
var impact_step: Callable

var _definitions: Dictionary[StringName, Definition] = {}
var _starts: Dictionary = {}
var _actors: Dictionary[StringName, Actor] = {}
var _ids: Array[StringName] = []
var _schedule_ranks: Dictionary[StringName, int] = {}
var _events: Array[Dictionary] = []
var _input_sequence: int = 0
var _graph_dirty: bool = true
var _graph_error: String = ""


func _init(project_values: ValueRules = null, actor_order: Array[StringName] = []) -> void:
	values = project_values if project_values != null else ValueRules.new()
	free_start_at_step_end = ProjectSettings.get_setting(FREE_START_SETTING, false)
	for index in actor_order.size():
		_schedule_ranks[actor_order[index]] = index


func _actor_precedes(left: StringName, right: StringName) -> bool:
	return _actors[left].precedes(_actors[right])

## Legacy catalog lookup. For a graph actor use its node in the pinned revision.
func definition_for(id: StringName) -> Definition:
	return _definitions.get(id, _graph_definitions.get(id))

## A frame may still describe a node that was interrupted later that step.
## Use the frame's node (or its behavior id if omitted), never the actor's new node.
func definition_for_node(actor_id: StringName, node_id: StringName) -> Definition:
	var actor := _actors.get(actor_id) as Actor
	if actor == null:
		return null
	if actor.graph == null:
		return _definitions.get(node_id)
	var node := actor.graph.node_for(node_id)
	return node.definition if node != null else null

func behavior_ids() -> Array[StringName]:
	var ids: Array[StringName] = _definitions.keys()
	for id: StringName in _graph_definitions:
		if not ids.has(id):
			ids.append(id)
	return ids


func add_behavior(definition: Definition) -> bool:
	if definition == null:
		push_error("Cannot register a null behavior")
		return false
	var error := Library.validation_error(definition)
	if not error.is_empty() or _definitions.has(definition.behavior_id):
		push_error("Cannot register %s: %s" % [definition.behavior_id,
				error if not error.is_empty() else "duplicate identifier"])
		return false
	_definitions[definition.behavior_id] = definition
	_graph_dirty = true
	return true


func add_actor(id: StringName, initial: StringName, stamina: int = 10, health: int = 100,
		reaction: StringName = &"hurt", death: StringName = &"dead") -> bool:
	if id.is_empty() or _starts.has(id) or _retired.has(id) or not _definitions.has(initial) or stamina < 0 or health <= 0:
		push_error("Invalid actor registration: %s / %s" % [id, initial])
		return false
	_starts[id] = {"initial": initial, "stamina": stamina, "health": health,
			"reaction": reaction, "death": death}
	_ids.append(id)
	_spawn(id)
	_ids.sort_custom(_actor_precedes)
	_graph_dirty = true
	return true


## Definitions may be registered in any order. Validate destinations once the
## caller has assembled the graph, before advancing the clock or consuming input.
func configuration_error() -> String:
	for definition: Definition in _definitions.values():
		if not definition.loop and not _definitions.has(definition.end_behavior):
			return "%s has unknown natural end %s" % [definition.behavior_id, definition.end_behavior]
		if not definition.landing_behavior.is_empty() and not _definitions.has(definition.landing_behavior):
			return "%s has unknown landing destination" % definition.behavior_id
		var prior: Array[Transition] = []
		for resource: Resource in definition.transitions:
			var rule := resource as Transition
			if not _definitions.has(rule.target):
				return "%s/%s has unknown target %s" % [definition.behavior_id, rule.rule_id, rule.target]
			var window: Track = definition.find_window(rule.window_id)
			if window == null:
				return "%s/%s has unknown window %s" % [definition.behavior_id, rule.rule_id, rule.window_id]
			for other: Transition in prior:
				var other_window: Track = definition.find_window(other.window_id)
				if rule.priority == other.priority and window.start_frame < other_window.end_frame and other_window.start_frame < window.end_frame:
					return "%s: overlapping rules %s and %s need distinct priorities" % [definition.behavior_id, other.rule_id, rule.rule_id]
			prior.append(rule)
	for id: StringName in _ids:
		var actor := _actors[id]
		if actor.graph != null:
			continue
		if not _definitions.has(actor.reaction) or not _definitions.has(actor.death):
			return "%s has an unknown reaction or death behavior" % id
	return ""


func _spawn(id: StringName) -> void:
	var setup: Dictionary = _starts[id]
	var actor := Actor.new()
	actor.id = id
	actor.schedule_rank = _schedule_ranks.get(id, actor.schedule_rank)
	actor.graph = setup.get("graph")
	actor.revision = setup.get("revision", "legacy")
	actor.reaction = setup.reaction
	actor.death = setup.death
	_actors[id] = actor
	values.add_actor(id, setup.stamina, setup.health)
	if actor.graph != null and not actor.graph.variables.is_empty():
		actor.variables = VariableState.new()
		actor.variables.initialize(actor.graph.variables, world_step, setup.initial)
	_enter(actor, setup.initial, false)


func reset() -> void:
	if skills: skills.reset()
	for actor: Actor in _actors.values():
		_release_effects(actor)
	_trace.clear()
	world_step = 0
	_input_sequence = 0
	paused = false
	_events = []
	_actors.clear()
	values.reset()
	for id: StringName in _ids:
		_spawn(id)


func set_paused(enabled: bool) -> void:
	paused = enabled


func step(inputs: Array = [], contacts: Array = [], movement: Dictionary = {}) -> Dictionary:
	if paused:
		return {}
	return _advance(inputs, contacts, movement)


func single_step(inputs: Array = [], contacts: Array = [], movement: Dictionary = {}) -> Dictionary:
	return _advance(inputs, contacts, movement)


func snapshot() -> Dictionary:
	var actors: Dictionary = {}
	for id: StringName in _ids:
		actors[id] = _actors[id].snapshot(values.stamina(id), values.health(id))
	return {"step": world_step, "actors": actors}


func _advance(inputs: Array, contacts: Array, movement: Dictionary) -> Dictionary:
	if _graph_dirty:
		_graph_error = configuration_error()
		_graph_dirty = false
	if not _graph_error.is_empty():
		push_error(_graph_error)
		return {"error": _graph_error, "step": world_step}
	for contact: Dictionary in contacts:
		var victim := _actors.get(StringName(contact.get("target", &""))) as Actor
		if contact.has("reaction") and victim != null and not _has_target(victim, contact.reaction):
			var error := "Unknown contact reaction: %s" % contact.reaction
			push_error(error)
			return {"error": error, "step": world_step}
	world_step += 1
	_events = []
	for actor: Actor in _actors.values():
		actor.begin_step()
	_decision_stage = "sample_inputs"
	_sample_inputs(inputs)

	# A free start pays immediately and its frame zero runs in this world step.
	_decision_stage = "free_start"
	for id: StringName in _ids:
		var actor := _actors[id]
		if free_start_at_step_end or actor.frozen_this_step or actor.defeated or not actor.behavior.free_action:
			continue
		var candidate := _choose_rule(actor, values.stamina(id))
		if not candidate.is_empty():
			_commit_rule(actor, candidate, "free")
			actor.started_this_step = true

	_decision_stage = "run_frame"
	for id: StringName in _ids:
		var actor := _actors[id]
		if actor.frozen_this_step:
			_note(actor, "frozen", actor.behavior.behavior_id)
		elif not actor.terminal_finished:
			_run_frame(actor)
			if not spatial_step.is_valid() and movement.has(id):
				var displacement: Vector3 = movement[id]
				actor.position += displacement

	var spatial: Dictionary = {}
	if spatial_step.is_valid():
		spatial = spatial_step.call(world_step, _actors)
		contacts = spatial.get("contacts", [])
		# A host can confirm a catch or a timed follow-up only after moving both
		# bodies. These intents still compete with forced hits and ordinary rules.
		if spatial.has("inputs"):
			_sample_inputs(spatial.inputs)
		var poses: Dictionary = spatial.get("movement", {})
		for id: StringName in _ids:
			if poses.has(id):
				var pose: Dictionary = poses[id]
				var actor := _actors[id]
				actor.position = pose.position
				actor.velocity = pose.velocity
				actor.facing = pose.facing
				actor.just_landed = pose.landed
				actor.grounded = pose.grounded
	var batch := Batch.new()
	if skills:
		contacts = contacts.duplicate()
		skills.collect(world_step,_actors,contacts)
		batch.entities = skills.live
	if contact_step.is_valid():
		var reviewed: Dictionary = contact_step.call(_actors, contacts, spatial.get("movement", {}))
		contacts = reviewed.contacts
		spatial = spatial.duplicate()
		spatial["contacts"] = contacts
		if reviewed.has("inputs"):
			_sample_inputs(reviewed.inputs)
	batch.implicit_zero_impact = spatial.get("implicit_zero_impact", false)
	var explain := trace_capacity > 0 and (detailed_targets or _ids.size() > 2)
	batch.record_duplicates = explain
	batch.collect(contacts, _actors, values)
	_decision_stage = "contact_trial"
	for duplicate: Dictionary in batch.duplicates:
		if duplicate.has("entity"):
			skills._log(skills.live[duplicate.entity],"duplicate",{"contact":duplicate,"target_actor":duplicate.target})
			continue
		_detail(_actors[duplicate.source],"contact","duplicate",null,{},{"segment":duplicate.segment,
				"target_actor":duplicate.target,"outcome":"duplicate","contact":duplicate.duplicate(true)})
	for item: Dictionary in batch.results:
		if item.contact.has("entity"):
			skills.accept(item.contact,item.result,batch.reactions.get(item.contact.target,{}) == item.contact)
			continue
		var source := _actors[StringName(item.contact.source)]
		if item.result.kind == "hit" and item.result.settles:
			if source.variables != null:
				source.variables.event(source.node.variable_events, &"hit", item.contact.segment, item.contact.target)
			var targets: Dictionary = source.normal_hit_targets.get_or_add(item.contact.segment, {})
			targets[item.contact.target] = true
		var segment: StringName = item.contact.segment
		var hit_record := {"outcome":item.result.kind, "target_actor":item.contact.target, "world_step":world_step,
				"segment":segment, "source_execution":item.source_execution}
		var by_target: Dictionary = source.target_results.get_or_add(segment,{})
		by_target[item.contact.target] = hit_record
		var summary: Dictionary = source.segment_results.get(segment,{})
		if summary.is_empty() or (item.result.settles and summary.outcome != "hit"):
			source.segment_results[segment] = hit_record
		if trace_capacity > 0:
			var details := hit_record.duplicate()
			details.region = item.contact.get("region", &"")
			details.attacker_freeze = item.attacker_freeze
			details.target_freeze = item.target_freeze
			if explain:
				details.contact = item.contact.duplicate(true)
				details.settlement = item.result.duplicate()
				details.main_reaction = batch.reactions.get(item.contact.target,{}) == item.contact
			_detail(source,"contact",item.result.kind,null,{},details)
	# Landing is a physical edge even when a forced reaction wins or the
	# current action is allowed to continue past touchdown.
	for actor: Actor in _actors.values():
		if actor.variables != null and actor.just_landed:
			actor.variables.event(actor.graph.variable_events, &"land")
	var plans: Dictionary = {}
	_decision_stage = "end_arbitration"
	for id: StringName in _ids:
		plans[id] = _end_request(_actors[id], batch)
	_decision_stage = "commit"
	_commit_contacts(batch)
	for id: StringName in _ids:
		_commit_variables(_actors[id])
	for id: StringName in _ids:
		var actor := _actors[id]
		_finish_actor(actor, plans[id])
		var old_remaining := maxi(0, actor.freeze - 1) if actor.frozen_this_step else 0
		actor.freeze = maxi(old_remaining, batch.freezes.get(id, 0))
		if not actor.frozen_this_step:
			_age(actor)
	if skills:
		skills.finish(_actors,_commit_variables)
		for event: Dictionary in skills.events:
			_detail(_actors[event.actor],"entity",event.reason,null,{},event)
			if record_steps: _note(_actors[event.actor],"entity",event.skill,{"detail":event})
	if not record_steps:
		return {"step": world_step}
	var report := snapshot()
	report["events"] = _events
	if spatial_step.is_valid():
		# Adapter negotiation is not a measured fact. Keep the public step
		# record compatible without modifying a host's own result dictionary.
		var recorded := spatial.duplicate() if spatial.has("implicit_zero_impact") else spatial
		recorded.erase("implicit_zero_impact")
		report["spatial"] = recorded
	return report


func _sample_inputs(inputs: Array) -> void:
	for order: int in inputs.size():
		var input: Dictionary = inputs[order]
		var actor := _actors.get(StringName(input.actor)) as Actor
		var ttl := int(input.get("ttl", 6))
		if actor == null or actor.defeated or ttl <= 0:
			continue
		var intent := StringName(input.intent)
		if input.get("pressed", true) and actor.entry_press > 0 and actor.held_by_intent.get(intent, -1) == actor.entry_press:
			var paired_release := false
			for rule: Transition in actor.node.rules:
				if rule.pair_with_entry and rule.intent == intent:
					paired_release = true
					break
			if paired_release:
				continue
		_input_sequence += 1
		var entry := {"id": _input_sequence, "intent": StringName(input.intent),
				"pressed": bool(input.get("pressed", true)), "remaining": ttl,
				"sampled_step": world_step, "order": order, "source_execution": actor.execution}
		for field: String in ["world_direction", "strength", "target_id", "target_direction",
				"aim_direction", "aim_target", "ground_point", "locked_at_press", "device", "device_id"]:
			if input.has(field):
				entry[field] = input[field]
		actor.inputs.append(entry)
		if actor.graph != null:
			if entry.pressed:
				actor.held_by_intent[intent] = entry.id
			else:
				actor.release_pairs[entry.id] = actor.held_by_intent.get(intent, 0)
				actor.held_by_intent.erase(intent)
		if trace_capacity > 0:
			_detail(actor, "input", "sampled", null, entry, {"paired_press":actor.release_pairs.get(entry.id, 0)})
		if record_steps:
			_note(actor, "input", entry.intent, {"input_id": entry.id, "order": order,
					"pressed": entry.pressed})


func _choose_rule(actor: Actor, available: int, batch: Batch = null) -> Dictionary:
	var best: Transition = null
	var matched: Dictionary = {}
	var motion_target: StringName
	var rows: Array[Resource] = actor.node.rules if actor.node != null else actor.behavior.transitions
	if actor.graph != null and not actor.graph.global_rules.is_empty():
		rows = rows + actor.graph.global_rules
	var suppressed: Dictionary = {}
	var chord_waits: Dictionary = {}
	if actor.node != null:
		for id: StringName in actor.node.blocked_globals:
			suppressed[id] = "masked_global"
		for rule: Transition in actor.node.rules:
			if rule.replace_global:
				suppressed[rule.overrides_global] = "replaced_global"
		for rule: Transition in rows:
			if rule.chord_intent.is_empty() or rule.wait_steps == 0 or suppressed.has(rule.rule_id):
				continue
			if not _variable_failure(actor, rule.target, rule, {}, false).is_empty(): continue
			var window := actor.behavior.find_window(rule.window_id)
			if window == null or (actor.frame >= window.start_frame and actor.frame < window.end_frame):
				for intent: StringName in [rule.intent,rule.chord_intent]:
					chord_waits[intent] = maxi(chord_waits.get(intent,0), rule.wait_steps)
	for resource: Resource in rows:
		var rule := resource as Transition
		if actor.graph != null and suppressed.has(rule.rule_id):
			if trace_capacity > 0:
				_detail(actor, "candidate", suppressed[rule.rule_id], rule)
			continue
		var window: Track = actor.behavior.find_window(rule.window_id)
		if window != null and (actor.frame < window.start_frame or actor.frame >= window.end_frame):
			if trace_capacity > 0:
				_trace_unchecked(actor, rule, "window_closed")
			continue
		var choice := _find_eligible_input(actor, rule, batch, chord_waits.get(rule.intent,0))
		if choice.is_empty():
			continue
		var input: Dictionary = choice.input
		var cooling := actor.cooldowns.has(rule.rule_id)
		var funded := not cooling and values.can_pay(actor.id, available, rule.cost)
		if trace_capacity > 0:
			_detail(actor, "condition", "budget", rule, input, {"available":available,"cost":rule.cost,"cooldown_remaining":actor.cooldowns.get(rule.rule_id,0),"passed":funded})
		if not funded:
			if record_steps or trace_capacity > 0:
				var reason := "cooldown" if actor.cooldowns.has(rule.rule_id) else "insufficient_stamina"
				_rejection(actor, rule, input, reason)
			continue
		if not rule.overrides_global.is_empty():
			suppressed[rule.overrides_global] = "local_qualified"
		if trace_capacity > 0:
			_detail(actor, "candidate", "qualified", rule, input)
		if best == null or rule.priority > best.priority or (rule.priority == best.priority and rule.order < best.order):
			if (record_steps or trace_capacity > 0) and best != null:
				_rejection(actor, best, matched, "lower_priority")
			best = rule
			matched = input
			motion_target = choice.get("motion_target", &"")
		elif record_steps or trace_capacity > 0:
			_rejection(actor, rule, input, "lower_priority")
	return {} if best == null else {"rule": best, "input": matched, "motion_target": motion_target}


func _rejection(actor: Actor, rule: Transition, input: Dictionary, reason: String) -> void:
	_note(actor, "request_rejected", rule.rule_id, {"reason": reason, "input_id": input.id})
	if trace_capacity > 0:
		var extra := {"segment":rule.required_hit, "input_state":"buffered"}
		if detailed_targets or _ids.size()>2:
			extra["outcomes"]=actor.target_results.get(rule.required_hit,{}).duplicate(true)
		if reason == "required_hit":
			extra["outcome"] = actor.segment_results.get(rule.required_hit, {"outcome":"whiff" if actor.observed_segments.has(rule.required_hit) else "unexecuted"})
		_detail(actor, "candidate", reason, rule, input, extra)


func _condition_failure(actor: Actor, rule: Transition, input: Dictionary, batch: Batch, chord_wait: int, choice: Dictionary) -> String:
	if skills:
		var problem := skills.validate(actor,definition_for_node(actor.id,rule.target),input,_actors)
		if not problem.is_empty(): return problem
	if trace_capacity > 0 and rule.footing != 0:
		_detail(actor,"condition","footing",rule,input,{"grounded":actor.grounded,"required":rule.footing})
	if (rule.footing == 1 and not actor.grounded) or (rule.footing == 2 and actor.grounded):
		return "footing"
	if not rule.required_hit.is_empty():
		var facts: Dictionary = actor.target_results.get(rule.required_hit,{})
		var landed := actor.normal_hit_targets.has(rule.required_hit)
		var outcome: Dictionary = actor.segment_results.get(rule.required_hit,{})
		var choice_result := {}
		if rule.target_scope == 1 or rule.target_alive:
			var ctx := _target_context(actor,batch)
			ctx.input = input
			if rule.target_scope == 0: ctx.input = {}
			if rule.target_scope == 1:
				ctx.manual_target = manual_target.call(actor.id) if manual_target.is_valid() else &""
				if rule.target_clear_path:
					if not occluded.is_valid(): return "missing_visibility_query"
					ctx.occluded = {}
					for id: StringName in facts:
						if _actors.has(id) and occluded.call(actor.id,id): ctx.occluded[id]=true
			choice_result = Selector.choose(ctx,{"segment":rule.required_hit,"airborne":rule.target_airborne,
					"distance":rule.target_distance,"height":rule.target_height,"clear_path":rule.target_clear_path,"fallback":rule.target_fallback})
			landed = choice_result.passed
			outcome = facts.get(choice_result.target_actor,{})
			if landed and rule.target_scope == 1: choice.motion_target = choice_result.motion_target
		if trace_capacity > 0:
			var check := {"passed":landed,"outcome":outcome}
			if detailed_targets or _ids.size() > 2 or not choice_result.is_empty():
				check["outcomes"] = facts.duplicate(true)
				check["contributors"] = actor.normal_hit_targets.get(rule.required_hit,{}).keys()
				if not choice_result.is_empty():
					check["selection"] = choice_result
					for row: Dictionary in choice_result.candidates:
						_detail(actor,"selection",row.outcome,rule,input,row)
			_detail(actor,"condition","hit_check",rule,input,check)
		if not landed:
			return "required_hit" if choice_result.is_empty() else String(choice_result.reason)
	if not rule.required_direction.is_empty():
		var direction: Vector3 = input.get("world_direction", Vector3.ZERO)
		var bearing: Vector3 = input.get("target_direction", Vector3.ZERO)
		if rule.direction_at_decision:
			var target := _actors.get(input.get("target_id", &"")) as Actor
			bearing = (target.position - actor.position) if target != null and not target.defeated else Vector3.ZERO
		direction.y = 0
		bearing.y = 0
		var dot := direction.normalized().dot(bearing.normalized())
		if trace_capacity > 0:
			_detail(actor,"condition","direction_check",rule,input,{"dot":dot,"required":rule.required_direction,"at_decision":rule.direction_at_decision})
		if (rule.required_direction == &"back" and dot > -0.5) or (rule.required_direction == &"forward" and dot < 0.5):
			return "direction"
	if rule.pair_with_entry and (actor.entry_press == 0 or actor.release_pairs.get(input.id, 0) != actor.entry_press):
		return "different_press"
	if not rule.chord_intent.is_empty() and _chord_input(actor, rule, input).is_empty():
		return "chord_missing"
	if rule.chord_intent.is_empty() and input.pressed and world_step - int(input.sampled_step) < maxi(chord_wait,rule.wait_steps):
		return "chord_wait"
	var denied := _variable_failure(actor, rule.target, rule, input)
	if not denied.is_empty(): return denied
	for descriptor: ExtensionRef in rule.extensions:
		var context := _target_context(actor, batch)
		context["target"] = rule.target
		context["input"] = input.duplicate(true)
		var result: Dictionary = _extensions[descriptor.type_id].evaluate(context, descriptor.parameters.duplicate(true))
		if trace_capacity > 0:
			_detail(actor, "condition", String(descriptor.type_id), rule, input, {"result":result.duplicate(true)})
		if not result.get("passed", false):
			return "extension_condition"
		if result.has("motion_target"):
			if rule.target_scope == 1 and choice.motion_target != result.motion_target:
				return "target_conflict"
			choice.motion_target = StringName(result.motion_target)
	return ""


func _find_eligible_input(actor: Actor, rule: Transition, batch: Batch, chord_wait: int) -> Dictionary:
	var found := false
	for input: Dictionary in actor.inputs:
		if input.pressed == rule.on_release or input.intent != rule.intent:
			continue
		found = true
		if trace_capacity > 0:
			_detail(actor, "window", "open", rule, input)
		var choice := {"input":input}
		var unmet := _condition_failure(actor, rule, input, batch, chord_wait, choice)
		if unmet.is_empty():
			return choice
		if record_steps or trace_capacity > 0:
			_rejection(actor, rule, input, unmet)
	if not found and trace_capacity > 0:
		_detail(actor, "candidate", "input_missing", rule, {}, {"conditions":"not_evaluated"})
	return {}

func _chord_input(actor: Actor, rule: Transition, input: Dictionary) -> Dictionary:
	for other: Dictionary in actor.inputs:
		if other.pressed and other.intent == rule.chord_intent and absi(int(other.sampled_step) - int(input.sampled_step)) <= rule.chord_steps:
			return other
	return {}


func _run_frame(actor: Actor) -> void:
	var desired_effects: Dictionary[StringName, bool] = {}
	for row: Resource in actor.behavior.tracks:
		var effect := row as Track
		if effect.kind == &"effect" and actor.frame >= effect.start_frame and actor.frame < effect.end_frame:
			desired_effects[effect.signal_key()] = true
	if record_steps and actor.node != null and actor.node.node_id != actor.behavior.behavior_id:
		_note(actor, "frame", actor.behavior.behavior_id, {"node":actor.node.node_id})
	else:
		_note(actor, "frame", actor.behavior.behavior_id)
	for resource: Resource in actor.behavior.tracks:
		var track := resource as Track
		var active := actor.frame >= track.start_frame and actor.frame < track.end_frame
		match track.kind:
			&"spawn":
				if actor.frame == track.start_frame:
					if not skills: skills = Skills.new()
					skills.request(actor,track,node_for(actor.id),_starts[actor.id].get("graph_path",""))
			&"event":
				if actor.frame == track.start_frame:
					_note(actor, "event", track.signal_key())
					_node_event(actor, &"event", track.track_id)
					if track.extension != null:
						_script_event(actor, track)
			&"attack":
				if active:
					actor.attack_segments[track.track_id] = true
					actor.observed_segments[track.track_id] = true
					_note(actor, "attack", track.track_id)
			&"effect":
				if track.extension != null:
					if active:
						_begin_extension(actor, track)
					else:
						_end_extension(actor, track)
				var key := track.signal_key()
				if active and not actor.effects.has(key):
					actor.effects[key] = true
					_note(actor, "effect_enter", key)
				elif not desired_effects.has(key) and actor.effects.erase(key):
					_note(actor, "effect_exit", key)


func _end_request(actor: Actor, batch: Batch) -> Dictionary:
	if actor.defeated:
		return {}
	var forced: Dictionary = {}
	if values.health(actor.id) - batch.damage.get(actor.id, 0) <= 0:
		forced = {"reason": "death", "target": actor.death}
	elif batch.reactions.has(actor.id):
		var contact: Dictionary = batch.reactions[actor.id]
		var response: StringName = contact.get("reaction",actor.reaction)
		var kind := int(contact.get("reaction_type",0))
		if kind in [1, 2, 3]:
			response = _starts[actor.id].get(["", "normal", "launch", "heavy"][kind], &"")
			if response.is_empty(): response=actor.reaction
		forced = {"reason": "forced_hit", "target": response}
		if batch.has_replacement_velocity(contact):
			forced["impact"] = contact.impact_velocity
			if not contact.has("entity") and Vector3(contact.impact_velocity).y > 0.0 and _actors[contact.source].normal_hit_targets.get(contact.segment, {}).has(actor.id):
				forced["apex_steps"] = int(contact.get("target_float_frames",_actors[contact.source].behavior.target_float_frames))
		elif not contact.has("impact_velocity"):
			forced["keep_velocity"] = true
	if actor.frozen_this_step:
		return forced
	var landing: StringName = actor.node.landing_target if actor.node != null else actor.behavior.landing_behavior
	if forced.is_empty() and actor.just_landed and not landing.is_empty():
		forced = {"reason": "landing", "target": landing}
	var candidate: Dictionary = {}
	if not actor.started_this_step and (free_start_at_step_end or not actor.behavior.free_action):
		var available: int = values.stamina(actor.id) - batch.spent.get(actor.id, 0)
		candidate = _choose_rule(actor, available, batch)
	var script_winner: Dictionary = {}
	for request: Dictionary in actor.script_requests:
		if not forced.is_empty():
			_detail(actor, "script", forced.reason, null, {}, request)
			continue
		if not _variable_failure(actor, request.target).is_empty():
			_detail(actor, "script", "entry_condition", null, {}, request)
			continue
		if not candidate.is_empty():
			var rule: Transition = candidate.rule
			if not _request_before(request.priority, request.order, rule.priority, rule.order):
				_detail(actor, "script", "lower_priority", null, {}, request)
				continue
		if script_winner.is_empty() or _request_before(request.priority, request.order, script_winner.priority, script_winner.order):
			if not script_winner.is_empty():
				_detail(actor, "script", "lower_priority", null, {}, script_winner)
			script_winner = request
		else:
			_detail(actor, "script", "lower_priority", null, {}, request)
	if not candidate.is_empty():
		if forced.is_empty() and script_winner.is_empty():
			return {"reason":"active", "candidate":candidate}
		if record_steps or trace_capacity > 0:
			_rejection(actor, candidate.rule, candidate.input, forced.get("reason","lower_priority"))
	if not forced.is_empty():
		return forced
	if not script_winner.is_empty():
		return {"reason":"script", "target":script_winner.target, "source_track":script_winner.track}
	if actor.frame + 1 >= actor.behavior.frame_count and not actor.behavior.loop:
		var target := actor.behavior.end_behavior
		if actor.node != null:
			target = actor.node.natural_end_target(_starts[actor.id].initial, actor.grounded)
		return {"reason": "natural_end", "target": target}
	return {}


func _commit_contacts(batch: Batch) -> void:
	for entry: Dictionary in batch.results:
		var contact: Dictionary = entry.contact
		var result: Dictionary = entry.result
		var actor := _actors[StringName(contact.target)]
		if record_steps:
			var detail := {"source": contact.source,
					"source_execution": entry.source_execution, "part": contact.get("part", ""),
					"damage": result.get("damage", 0), "block_cost": result.get("stamina_cost", 0)}
			if contact.has("region"):
				detail["region"] = contact.region
			if contact.has("surface_point"):
				detail["surface_point"] = contact.surface_point
			if contact.has("time") and spatial_step.is_valid():
				detail["time"] = contact.time
			if contact.has("entity"):
				detail["entity"] = contact.entity
				detail["pulse"] = contact.pulse
			_note(actor, result.kind, contact.segment, detail)
		if result.settles and not contact.has("entity"):
			var source := _actors[StringName(contact.source)]
			if result.kind == "hit":
				source.hit_segments[contact.segment] = true
			var targets: Dictionary = source.settled.get(contact.segment, {})
			targets[contact.target] = true
			source.settled[contact.segment] = targets
	for id: StringName in _ids:
		var stamina_delta := -int(batch.spent.get(id, 0))
		var health_delta := -int(batch.damage.get(id, 0))
		if stamina_delta != 0 or health_delta != 0:
			values.commit(id, stamina_delta, health_delta)


func _finish_actor(actor: Actor, request: Dictionary) -> void:
	if record_steps and spatial_step.is_valid() and not actor.frozen_this_step:
		_finish_segments(actor, not request.is_empty())
	if request.is_empty():
		if not actor.frozen_this_step and not actor.terminal_finished:
			if actor.defeated and not actor.behavior.loop and actor.frame + 1 >= actor.behavior.frame_count:
				actor.terminal_finished = true
			else:
				actor.frame = (actor.frame + 1) % actor.behavior.frame_count
		return
	var reason: String = request.reason
	if reason == "active":
		_commit_rule(actor, request.candidate, reason)
		return
	if reason == "forced_hit" or reason == "death":
		_discard_interrupted(actor)
	# Omission retains the previous velocity. An explicit zero must replace even
	# an impulse from an earlier hit whose first movement step is still frozen.
	if reason == "forced_hit" and request.has("impact") and impact_step.is_valid():
		impact_step.call(actor.id, request.impact)
	if reason in ["forced_hit", "death", "landing"]:
		actor.apex_remaining = request.get("apex_steps", 0)
	actor.defeated = reason == "death"
	if trace_capacity > 0:
		_detail(actor, "commit", reason, null, {}, {"target":request.target, "track":request.get("source_track",&"")})
	_switch(actor, request.target, reason, reason)
	actor.keep_impact_velocity = request.get("keep_velocity", false)


func _commit_rule(actor: Actor, candidate: Dictionary, reason: String) -> void:
	var rule: Transition = candidate.rule
	var input: Dictionary = candidate.input
	if rule.cost > 0:
		values.commit(actor.id, -rule.cost, 0)
		if record_steps:
			_note(actor, "cost", rule.rule_id, {"amount": rule.cost, "input_id": input.id})
	if rule.cooldown_steps > 0:
		actor.cooldowns[rule.rule_id] = rule.cooldown_steps
		actor.new_cooldowns[rule.rule_id] = true
	if trace_capacity > 0:
		var paid := {"cost":rule.cost, "cooldown":rule.cooldown_steps,"stamina_after":values.stamina(actor.id)}
		if detailed_targets or _ids.size()>2 or rule.target_scope == 1:
			paid["motion_target"] = candidate.get("motion_target",&"")
			if paid.motion_target==&"" and definition_for_node(actor.id,rule.target).assist_frames>0:
				paid.motion_target=actor.motion_target
			paid["contributors"] = actor.normal_hit_targets.get(rule.required_hit,{}).keys()
		_detail(actor, "commit", reason, rule, input, paid)
	actor.inputs.erase(input)
	actor.release_pairs.erase(input.id)
	if trace_capacity > 0:
		_detail(actor, "input", "consumed", rule, input)
	if not rule.chord_intent.is_empty():
		var second := _chord_input(actor, rule, input)
		actor.inputs.erase(second)
		_note(actor, "input_consume", second.intent, {"input_id":second.id,"rule":rule.rule_id})
		if trace_capacity > 0:
			_detail(actor, "input", "consumed", rule, second, {"partner":input.id})
		if rule.consume_same_batch:
			_clear_same_batch(actor, second)
	if record_steps:
		_note(actor, "input_consume", input.intent, {"input_id": input.id, "rule": rule.rule_id})
	# A committed transition clears redundant same-intent presses sampled during
	# its source execution. Other intents and subsequently collected presses stay.
	if rule.consume_same_batch:
		_clear_same_batch(actor, input)
	# Only the winning transition can acquire a target. Continuing assisted
	# actions keep that exact actor, never the current mouse position.
	var ground_aim := StringName(input.get("aim_target", &""))
	# A confirmed follow-up can retain the previous victim when no new aim
	# was supplied. Eligibility and manual aim remain independent.
	if ground_aim.is_empty() and rule.required_hit != &"" and definition_for_node(actor.id,rule.target).ground_warp_extra > 0.0:
		var confirmed: Dictionary = actor.normal_hit_targets.get(rule.required_hit, {})
		if confirmed.has(actor.execution_aim_target):
			ground_aim = actor.execution_aim_target
		elif confirmed.size() == 1:
			ground_aim = confirmed.keys()[0]
	var follow: StringName = candidate.get("motion_target", &"")
	if follow.is_empty():
		follow = actor.motion_target
	_switch(actor, rule.target, rule.rule_id, reason, rule)
	if actor.behavior.assist_frames > 0:
		actor.motion_target = follow
	if actor.node != null and input.pressed:
		actor.entry_press = int(input.id)
	if actor.behavior.motion_uses_input:
		var direction: Vector3 = input.get("world_direction", Vector3.ZERO)
		actor.execution_move_direction = Vector3(direction.x, 0.0, direction.z).normalized()
	var aim: Vector3 = input.get("aim_direction", Vector3.ZERO)
	actor.execution_aim_direction = Vector3(aim.x, 0.0, aim.z).normalized()
	actor.execution_aim_target = ground_aim
	if skills: skills.remember(actor,input)


func _clear_same_batch(actor: Actor, input: Dictionary) -> void:
	for index: int in range(actor.inputs.size() - 1, -1, -1):
		var other: Dictionary = actor.inputs[index]
		if other.pressed and other.intent == input.intent and other.source_execution == actor.execution:
			actor.inputs.remove_at(index)
			if trace_capacity > 0:
				_detail(actor, "input", "same_batch", null, other)
			if record_steps:
				_note(actor, "input_invalid", other.intent, {"input_id": other.id, "reason": "same_batch"})


## Release unconsumed commands on controller handoff without interrupting
## the current execution or discarding another actor's input.
func clear_buffered_inputs(actor_id: StringName) -> void:
	var actor := _actors.get(actor_id) as Actor
	if not actor:return
	if trace_capacity > 0:
		for input: Dictionary in actor.inputs:
			_detail(actor, "input", "handoff", null, input)
	actor.inputs.clear()
	actor.release_pairs.clear()


func _discard_interrupted(actor: Actor) -> void:
	for index: int in range(actor.inputs.size() - 1, -1, -1):
		var input: Dictionary = actor.inputs[index]
		if retain_on_interrupt.has(input.intent):
			continue
		actor.inputs.remove_at(index)
		actor.release_pairs.erase(input.id)
		if trace_capacity > 0:
			_detail(actor, "input", "interrupted", null, input)
		if record_steps:
			_note(actor, "input_invalid", input.intent, {"input_id": input.id, "reason": "interrupted"})


func _switch(actor: Actor, target: StringName, id: StringName, reason: String, rule: Transition = null) -> void:
	if record_steps:
		_note(actor, "transition", id, {"target": target, "reason": reason})
	_release_effects(actor)
	_node_event(actor, &"exit")
	if actor.variables != null:
		if reason == "forced_hit":
			actor.variables.event(actor.graph.variable_events, &"interrupted")
		elif rule != null:
			actor.variables.stage(rule.variable_operations, &"commit")
		_commit_variables(actor, rule)
	if record_steps:
		_note(actor, "exit", actor.behavior.behavior_id, {"reason": reason})
	_enter(actor, target)
	actor.entered_from_impact = reason == "forced_hit" or reason == "death"


func _finish_segments(actor: Actor, exiting: bool) -> void:
	for resource: Resource in actor.behavior.tracks:
		var track := resource as Track
		if track.kind != &"attack" or actor.finished_segments.has(track.track_id):
			continue
		if not exiting and actor.frame < track.end_frame - 1:
			continue
		var outcome := "unexecuted"
		if actor.observed_segments.has(track.track_id):
			outcome = "whiff"
		if actor.settled.has(track.track_id):
			outcome = "hit" if actor.hit_segments.has(track.track_id) else "blocked"
		_note(actor, "segment_end", track.track_id, {"outcome":outcome})
		actor.finished_segments[track.track_id] = true


func _release_effects(actor: Actor) -> void:
	for track: Track in actor.extension_tokens.keys():
		_end_extension(actor, track)
	if record_steps:
		for effect: StringName in actor.effects:
			_note(actor, "effect_exit", effect)
	actor.effects.clear()


func _enter(actor: Actor, target: StringName, record_entry: bool = true) -> void:
	if actor.graph != null:
		actor.node = actor.graph.node_for(target)
		actor.begin_behavior(actor.node.definition)
	else:
		actor.begin_behavior(_definitions[target])
	if record_entry:
		_note(actor, "enter", target)
	_node_event(actor, &"enter")
	for resource: Resource in actor.behavior.tracks:
		var track := resource as Track
		if track.kind == &"effect" and track.on_enter:
			actor.effects[track.signal_key()] = true
			if track.extension != null:
				_begin_extension(actor, track)
			if record_entry:
				_note(actor, "effect_enter", track.signal_key())


func _age(actor: Actor) -> void:
	for index: int in range(actor.inputs.size() - 1, -1, -1):
		var input: Dictionary = actor.inputs[index]
		input.remaining -= 1
		if input.remaining == 0:
			actor.inputs.remove_at(index)
			actor.release_pairs.erase(input.id)
			if trace_capacity > 0:
				_detail(actor, "input", "expired", null, input)
			if record_steps:
				_note(actor, "input_expire", input.intent, {"input_id": input.id})
	for rule_id: StringName in actor.cooldowns.keys():
		if actor.new_cooldowns.has(rule_id):
			continue
		actor.cooldowns[rule_id] -= 1
		if actor.cooldowns[rule_id] == 0:
			actor.cooldowns.erase(rule_id)


func _note(actor: Actor, kind: String, id: StringName, extra: Dictionary = NO_DETAIL) -> void:
	if not record_steps:
		return
	var entry := {"actor": actor.id, "kind": kind, "id": id, "behavior": actor.behavior.behavior_id,
			"execution": actor.execution, "frame": actor.frame}
	entry.merge(extra)
	_events.append(entry)


func _has_target(actor: Actor, target: StringName) -> bool:
	return actor.graph.node_for(target) != null if actor.graph != null else _definitions.has(target)


static func _request_before(priority: int, order: int, other_priority: int, other_order: int) -> bool:
	return priority > other_priority or (priority == other_priority and order < other_order)


## Read-only copy of committed target and hit data for presentation. Does not
## enqueue a request, run an extension or append a decision to the trace.
func condition_snapshot(id: StringName) -> Dictionary:
	if not _actors.has(id):
		return {}
	var actor := _actors[id]
	var context := _target_context(actor, null)
	context["segment_results"] = actor.segment_results.duplicate(true)
	context["finished_segments"] = actor.finished_segments.duplicate()
	context["cooldowns"] = actor.cooldowns.duplicate()
	return context


func _target_context(actor: Actor, batch: Batch) -> Dictionary:
	var context := _context(actor)
	var target_states: Dictionary = {}
	for id: StringName in _ids:
		var other := _actors[id]
		var damage := 0 if batch == null else int(batch.damage.get(id, 0))
		target_states[id] = {"grounded":other.grounded, "defeated":other.defeated or values.health(id) <= damage}
	context["target_states"] = target_states
	context["motion_target"] = actor.motion_target
	context["aim_target"] = actor.execution_aim_target
	context["normal_hit_targets"] = actor.normal_hit_targets.duplicate(true)
	return context


func _context(actor: Actor) -> Dictionary:
	var positions: Dictionary = {}
	for id: StringName in _actors:
		positions[id] = _actors[id].position
	var context := {"actor":actor.id, "position":actor.position, "positions":positions, "world_step":world_step,
			"execution":actor.execution, "frame":actor.frame, "source":node_for(actor.id), "target":&""}
	if actor.variables != null: context["variables"] = actor.variables.current().duplicate()
	return context


func _script_event(actor: Actor, track: Track) -> void:
	var descriptor := track.extension as ExtensionRef
	var context := _context(actor)
	context["track"] = track.track_id
	var request: Dictionary = _extensions[descriptor.type_id].on_event(context, descriptor.parameters.duplicate(true))
	if request.is_empty():
		return
	var target := StringName(request.get("target", &""))
	if request.has("variable_operations"):
		if actor.variables == null or not actor.variables.valid_request(request.variable_operations):
			_detail(actor, "script", "invalid_variable_operations", null, {}, {"target":target, "track":track.track_id})
			return
		if target.is_empty() or _has_target(actor, target):
			actor.variables.stage(request.variable_operations, &"event", track.track_id)
			_commit_variables(actor)
		if target.is_empty(): return
	if not _has_target(actor, target):
		_detail(actor, "script", "invalid_target", null, {}, {"target":target, "track":track.track_id})
		return
	var candidate := {"target":target, "priority":int(request.get("priority",0)), "order":int(request.get("order",0)), "track":track.track_id}
	actor.script_requests.append(candidate)
	_detail(actor, "script", "requested", null, {}, candidate)


func _begin_extension(actor: Actor, track: Track) -> void:
	if actor.extension_tokens.has(track):
		return
	var descriptor := track.extension as ExtensionRef
	var context := _context(actor)
	context["track"] = track.track_id
	actor.extension_tokens[track] = _extensions[descriptor.type_id].on_begin(context, descriptor.parameters.duplicate(true))
	_detail(actor, "effect", "begin", null, {}, {"track":track.track_id, "extension":descriptor.type_id})


func _end_extension(actor: Actor, track: Track) -> void:
	if not actor.extension_tokens.has(track):
		return
	var descriptor := track.extension as ExtensionRef
	var context := _context(actor)
	context["track"] = track.track_id
	var token: Variant = actor.extension_tokens[track]
	actor.extension_tokens.erase(track)
	_extensions[descriptor.type_id].on_end(context, descriptor.parameters.duplicate(true), token)
	_detail(actor, "effect", "end", null, {}, {"track":track.track_id, "extension":descriptor.type_id})


func _trace_unchecked(actor: Actor, rule: Transition, reason: String) -> void:
	var found := false
	for input: Dictionary in actor.inputs:
		if input.intent == rule.intent and input.pressed != rule.on_release:
			_detail(actor, "window", reason, rule, input, {"conditions":"not_evaluated", "input_state":"buffered"})
			found = true
	if not found:
		_detail(actor, "window", reason, rule, {}, {"conditions":"not_evaluated"})


func _detail(actor: Actor, phase: String, reason: String, rule: Transition = null, input: Dictionary = {}, extra: Dictionary = {}) -> void:
	if trace_capacity <= 0:
		return
	var row := {"world_step":world_step, "actor":actor.id, "phase":phase, "reason":reason,
			"execution":actor.execution, "frame":actor.frame, "source":node_for(actor.id), "revision":actor.revision, "stage":_decision_stage,
			"target":rule.target if rule else &"", "rule":rule.rule_id if rule else &"", "window":rule.window_id if rule else &"",
			"input_sequence":input.get("id", 0), "sampled_step":input.get("sampled_step", 0), "input_order":input.get("order",-1),
			"intent":input.get("intent", rule.intent if rule else &""), "segment":rule.required_hit if rule else &""}
	if actor.variables != null:
		var visible := actor.variables.values if phase == "variable" else actor.variables.current()
		row["variables"] = visible.duplicate()
	if detailed_targets or _ids.size() > 2:
		row["attack_instance"] = "%s/%d" % [actor.id,actor.execution]
		row["reference_target"] = input.get("target_id",&"")
		row["manual_target"] = manual_target.call(actor.id) if manual_target.is_valid() else &""
		row["aim_target"] = actor.execution_aim_target
		if phase == "input": row["input"] = input.duplicate(true)
	row.merge(extra, true)
	_trace.append(row)
	if observe_detail.is_valid(): observe_detail.call(row.duplicate(true))
