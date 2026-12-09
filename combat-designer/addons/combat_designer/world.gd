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
const NO_DETAIL: Dictionary = {}

var values: ValueRules
var retain_on_interrupt: Array[StringName] = []
var world_step: int = 0
var paused: bool = false
## A host may request just the committed step number on gameplay-only ticks.
## snapshot() remains available on demand; gameplay ledgers stay active.
var record_steps: bool = true
## Invoked after every actor has produced its active frame, before any numerical trial.
var spatial_step: Callable
## World-space reaction velocity selected by the same arbitration as the hurt action.
var impact_step: Callable

var _definitions: Dictionary[StringName, Definition] = {}
var _starts: Dictionary = {}
var _actors: Dictionary[StringName, Actor] = {}
var _ids: Array[StringName] = []
var _events: Array[Dictionary] = []
var _input_sequence: int = 0
var _graph_dirty: bool = true
var _graph_error: String = ""


func _init(project_values: ValueRules = null) -> void:
	values = project_values if project_values != null else ValueRules.new()

## Definitions registered with a running world are read-only for its lifetime.
func definition_for(id: StringName) -> Definition:
	return _definitions.get(id)

func behavior_ids() -> Array[StringName]:
	return _definitions.keys()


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
	if id.is_empty() or _starts.has(id) or not _definitions.has(initial) or stamina < 0 or health <= 0:
		push_error("Invalid actor registration: %s / %s" % [id, initial])
		return false
	_starts[id] = {"initial": initial, "stamina": stamina, "health": health,
			"reaction": reaction, "death": death}
	_ids.append(id)
	_ids.sort()
	_spawn(id)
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
		if not _definitions.has(actor.reaction) or not _definitions.has(actor.death):
			return "%s has an unknown reaction or death behavior" % id
	return ""


func _spawn(id: StringName) -> void:
	var setup: Dictionary = _starts[id]
	var actor := Actor.new()
	actor.id = id
	actor.reaction = setup.reaction
	actor.death = setup.death
	_actors[id] = actor
	values.add_actor(id, setup.stamina, setup.health)
	_enter(actor, setup.initial, false)


func reset() -> void:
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
		if contact.has("reaction") and not _definitions.has(contact.reaction):
			var error := "Unknown contact reaction: %s" % contact.reaction
			push_error(error)
			return {"error": error, "step": world_step}
	world_step += 1
	_events = []
	for actor: Actor in _actors.values():
		actor.begin_step()
	_sample_inputs(inputs)

	# A free start pays immediately and its frame zero runs in this world step.
	for id: StringName in _ids:
		var actor := _actors[id]
		if actor.frozen_this_step or actor.defeated or not actor.behavior.free_action:
			continue
		var candidate := _choose_rule(actor, values.stamina(id))
		if not candidate.is_empty():
			_commit_rule(actor, candidate, "free")
			actor.started_this_step = true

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
	batch.collect(contacts, _actors, values)
	var plans: Dictionary = {}
	for id: StringName in _ids:
		plans[id] = _end_request(_actors[id], batch)
	_commit_contacts(batch)
	for id: StringName in _ids:
		var actor := _actors[id]
		_finish_actor(actor, plans[id])
		var old_remaining := maxi(0, actor.freeze - 1) if actor.frozen_this_step else 0
		actor.freeze = maxi(old_remaining, batch.freezes.get(id, 0))
		if not actor.frozen_this_step:
			_age(actor)
	if not record_steps:
		return {"step": world_step}
	var report := snapshot()
	report["events"] = _events
	if spatial_step.is_valid():
		report["spatial"] = spatial
	return report


func _sample_inputs(inputs: Array) -> void:
	for order: int in inputs.size():
		var input: Dictionary = inputs[order]
		var actor := _actors.get(StringName(input.actor)) as Actor
		var ttl := int(input.get("ttl", 6))
		if actor == null or actor.defeated or ttl <= 0:
			continue
		_input_sequence += 1
		var entry := {"id": _input_sequence, "intent": StringName(input.intent),
				"pressed": bool(input.get("pressed", true)), "remaining": ttl,
				"sampled_step": world_step, "order": order, "source_execution": actor.execution}
		for field: String in ["world_direction", "strength", "target_id", "target_direction",
				"aim_direction", "aim_target", "device", "device_id"]:
			if input.has(field):
				entry[field] = input[field]
		actor.inputs.append(entry)
		if record_steps:
			_note(actor, "input", entry.intent, {"input_id": entry.id, "order": order,
					"pressed": entry.pressed})


func _choose_rule(actor: Actor, available: int, batch: Batch = null) -> Dictionary:
	var best: Transition = null
	var matched: Dictionary = {}
	for resource: Resource in actor.behavior.transitions:
		var rule := resource as Transition
		var window: Track = actor.behavior.find_window(rule.window_id)
		if actor.frame < window.start_frame or actor.frame >= window.end_frame:
			continue
		var input := _find_eligible_input(actor, rule, batch)
		if input.is_empty():
			continue
		if actor.cooldowns.has(rule.rule_id) or not values.can_pay(actor.id, available, rule.cost):
			if record_steps:
				var reason := "cooldown" if actor.cooldowns.has(rule.rule_id) else "insufficient_stamina"
				_rejection(actor, rule, input, reason)
			continue
		if best == null or rule.priority > best.priority:
			if record_steps and best != null:
				_rejection(actor, best, matched, "lower_priority")
			best = rule
			matched = input
		elif record_steps:
			_rejection(actor, rule, input, "lower_priority")
	return {} if best == null else {"rule": best, "input": matched}


func _rejection(actor: Actor, rule: Transition, input: Dictionary, reason: String) -> void:
	_note(actor, "request_rejected", rule.rule_id, {"reason": reason, "input_id": input.id})


func _condition_failure(actor: Actor, rule: Transition, input: Dictionary, batch: Batch) -> String:
	if (rule.footing == 1 and not actor.grounded) or (rule.footing == 2 and actor.grounded):
		return "footing"
	if not rule.required_hit.is_empty() and not actor.hit_segments.has(rule.required_hit):
		var landed := false
		if batch != null:
			for item: Dictionary in batch.results:
				if item.contact.source == actor.id and item.contact.segment == rule.required_hit and item.result.kind == "hit":
					landed = true
					break
		if not landed:
			return "required_hit"
	if not rule.required_direction.is_empty():
		var direction: Vector3 = input.get("world_direction", Vector3.ZERO)
		var bearing: Vector3 = input.get("target_direction", Vector3.ZERO)
		if rule.direction_at_decision:
			var target := _actors.get(input.get("target_id", &"")) as Actor
			bearing = (target.position - actor.position) if target != null and not target.defeated else Vector3.ZERO
		direction.y = 0
		bearing.y = 0
		var dot := direction.normalized().dot(bearing.normalized())
		if (rule.required_direction == &"back" and dot > -0.5) or (rule.required_direction == &"forward" and dot < 0.5):
			return "direction"
	return ""


func _find_eligible_input(actor: Actor, rule: Transition, batch: Batch) -> Dictionary:
	for input: Dictionary in actor.inputs:
		if input.pressed == rule.on_release or input.intent != rule.intent:
			continue
		var unmet := _condition_failure(actor, rule, input, batch)
		if unmet.is_empty():
			return input
		if record_steps:
			_rejection(actor, rule, input, unmet)
	return {}


func _run_frame(actor: Actor) -> void:
	var desired_effects: Dictionary[StringName, bool] = {}
	for row: Resource in actor.behavior.tracks:
		var effect := row as Track
		if effect.kind == &"effect" and actor.frame >= effect.start_frame and actor.frame < effect.end_frame:
			desired_effects[effect.signal_key()] = true
	_note(actor, "frame", actor.behavior.behavior_id)
	for resource: Resource in actor.behavior.tracks:
		var track := resource as Track
		var active := actor.frame >= track.start_frame and actor.frame < track.end_frame
		match track.kind:
			&"event":
				if actor.frame == track.start_frame:
					_note(actor, "event", track.signal_key())
			&"attack":
				if active:
					actor.attack_segments[track.track_id] = true
					actor.observed_segments[track.track_id] = true
					_note(actor, "attack", track.track_id)
			&"effect":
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
		forced = {"reason": "forced_hit", "target": contact.get("reaction", actor.reaction),
				"impact":contact.get("impact_velocity",Vector3.ZERO)}
	if actor.frozen_this_step:
		return forced
	if forced.is_empty() and actor.just_landed and not actor.behavior.landing_behavior.is_empty():
		forced = {"reason": "landing", "target": actor.behavior.landing_behavior}
	if not actor.started_this_step and not actor.behavior.free_action:
		var available: int = values.stamina(actor.id) - batch.spent.get(actor.id, 0)
		var candidate := _choose_rule(actor, available, batch)
		if not candidate.is_empty():
			if forced.is_empty():
				return {"reason": "active", "candidate": candidate}
			if record_steps:
				_rejection(actor, candidate.rule, candidate.input, forced.reason)
	if not forced.is_empty():
		return forced
	if actor.frame + 1 >= actor.behavior.frame_count and not actor.behavior.loop:
		return {"reason": "natural_end", "target": actor.behavior.end_behavior}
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
			if contact.has("time") and spatial_step.is_valid():
				detail["time"] = contact.time
			_note(actor, result.kind, contact.segment, detail)
		if result.settles:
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
	if reason == "forced_hit" and impact_step.is_valid():
		var impulse: Vector3 = request.get("impact",Vector3.ZERO)
		if not impulse.is_zero_approx():
			impact_step.call(actor.id,impulse)
	actor.defeated = reason == "death"
	_switch(actor, request.target, reason, reason)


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
	actor.inputs.erase(input)
	if record_steps:
		_note(actor, "input_consume", input.intent, {"input_id": input.id, "rule": rule.rule_id})
	# A committed transition clears redundant same-intent presses sampled during
	# its source execution. Other intents and subsequently collected presses stay.
	if rule.consume_same_batch:
		_clear_same_batch(actor, input)
	_switch(actor, rule.target, rule.rule_id, reason)
	if actor.behavior.motion_uses_input:
		var direction: Vector3 = input.get("world_direction", Vector3.ZERO)
		actor.execution_move_direction = Vector3(direction.x, 0.0, direction.z).normalized()
	var aim: Vector3 = input.get("aim_direction", Vector3.ZERO)
	actor.execution_aim_direction = Vector3(aim.x, 0.0, aim.z).normalized()
	actor.execution_aim_target = input.get("aim_target", &"")


func _clear_same_batch(actor: Actor, input: Dictionary) -> void:
	for index: int in range(actor.inputs.size() - 1, -1, -1):
		var other: Dictionary = actor.inputs[index]
		if other.pressed and other.intent == input.intent and other.source_execution == actor.execution:
			actor.inputs.remove_at(index)
			if record_steps:
				_note(actor, "input_invalid", other.intent, {"input_id": other.id, "reason": "same_batch"})


func _discard_interrupted(actor: Actor) -> void:
	for index: int in range(actor.inputs.size() - 1, -1, -1):
		var input: Dictionary = actor.inputs[index]
		if retain_on_interrupt.has(input.intent):
			continue
		actor.inputs.remove_at(index)
		if record_steps:
			_note(actor, "input_invalid", input.intent, {"input_id": input.id, "reason": "interrupted"})


func _switch(actor: Actor, target: StringName, id: StringName, reason: String) -> void:
	if record_steps:
		_note(actor, "transition", id, {"target": target, "reason": reason})
	_release_effects(actor)
	if record_steps:
		_note(actor, "exit", actor.behavior.behavior_id, {"reason": reason})
	_enter(actor, target)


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
	if record_steps:
		for effect: StringName in actor.effects:
			_note(actor, "effect_exit", effect)
	actor.effects.clear()


func _enter(actor: Actor, target: StringName, record_entry: bool = true) -> void:
	actor.begin_behavior(_definitions[target])
	if record_entry:
		_note(actor, "enter", target)
	for resource: Resource in actor.behavior.tracks:
		var track := resource as Track
		if track.kind == &"effect" and track.on_enter:
			actor.effects[track.signal_key()] = true
			if record_entry:
				_note(actor, "effect_enter", track.signal_key())


func _age(actor: Actor) -> void:
	for index: int in range(actor.inputs.size() - 1, -1, -1):
		var input: Dictionary = actor.inputs[index]
		input.remaining -= 1
		if input.remaining == 0:
			actor.inputs.remove_at(index)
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
