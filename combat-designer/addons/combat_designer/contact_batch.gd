extends RefCounted

const Actor = preload("actor_state.gd")
const ValueRules = preload("value_rules.gd")

# All actors see the same post-movement contact state. No balance or ledger is
# mutated while trials are collected, including when a trade will be lethal.
var record_duplicates := false
var duplicates: Array[Dictionary] = []
var results: Array[Dictionary] = []
var reactions: Dictionary = {}
var freezes: Dictionary[StringName, int] = {}
var spent: Dictionary[StringName, int] = {}
var damage: Dictionary[StringName, int] = {}
var entities: Dictionary = {}
var implicit_zero_impact := false


func collect(contacts: Array, actors: Dictionary, values: ValueRules) -> void:
	var ordered: Array[Dictionary] = []
	for contact: Dictionary in contacts:
		if not actors.has(contact.source) or not actors.has(contact.target):
			continue
		var source: Actor = actors[contact.source]
		var target: Actor = actors[contact.target]
		if contact.has("entity"):
			if not target.defeated and entities.has(contact.entity): ordered.append(contact)
			continue
		if target.defeated or not source.attack_segments.has(contact.segment):
			continue
		if source.execution != int(contact.get("execution", source.execution)):
			continue
		ordered.append(contact)
	ordered.sort_custom(_contact_before)
	var previous: Dictionary = {}
	var trials := {}
	for contact: Dictionary in ordered:
		var source: Actor = actors[contact.source]
		var targets: Dictionary = source.settled.get(contact.segment, {})
		if contact.has("entity"):
			var instance: Dictionary = entities[contact.entity]
			var trial: Dictionary = trials.get_or_add(contact.entity,{})
			if trial.has(contact.target) or instance.ledger.has(contact.target) or trial.size() + instance.ledger.size() >= instance.skill.max_targets:
				if record_duplicates: duplicates.append(contact)
				continue
		elif targets.has(contact.target) or _same_group(previous, contact):
			if record_duplicates: duplicates.append(contact)
			continue
		var target: Actor = actors[contact.target]
		var available: int = values.stamina(target.id) - spent.get(target.id, 0)
		var result := values.evaluate_contact(contact, available, target.effects)
		var entry := {"contact": contact, "result": result, "source_execution": contact.get("execution",source.execution),
				"attacker_freeze": 0, "target_freeze": 0}
		results.append(entry)
		if not result.settles:
			continue
		if contact.has("entity"): trials[contact.entity][contact.target] = true
		previous = contact
		spent[target.id] = spent.get(target.id, 0) + int(result.stamina_cost)
		# Death checks and commits use the same loss. Hit events retain the evaluated damage.
		damage[target.id] = damage.get(target.id, 0) + int(result.get("health_loss", result.damage))
		# The per-execution ledger contains only PRIOR steps. Contacts with
		# different victims on this step still contribute their maximum.
		var freeze_source: bool = not contact.has("entity") or source.execution == contact.execution
		if not contact.has("entity") and not targets.is_empty():
			var track := source.behavior.attack_for(contact.segment)
			if track != null and track.attacker_freeze_once:
				freeze_source = false
		if freeze_source:
			entry.attacker_freeze = int(contact.get("attacker_freeze", 0))
			_merge_freeze(source.id, entry.attacker_freeze)
		entry.target_freeze = int(contact.get("target_freeze", 0))
		_merge_freeze(target.id, entry.target_freeze)
		if result.interrupt:
			_select_reaction(target.id, contact)


func has_replacement_velocity(contact: Dictionary) -> bool:
	if not contact.has("impact_velocity"):
		return false
	# Older spatial reports include a zero vector even for unconfigured areas.
	# A direct host request with an explicit vector is always authoritative.
	if not implicit_zero_impact or not contact.has("region") or contact.get("explicit_impact", false):
		return true
	return not Vector3(contact.impact_velocity).is_zero_approx()


func _merge_freeze(id: StringName, duration: int) -> void:
	freezes[id] = maxi(freezes.get(id, 0), duration)


func _select_reaction(target: StringName, contact: Dictionary) -> void:
	var current: Dictionary = reactions.get(target, {})
	if current.is_empty() or int(contact.get("priority", 0)) > int(current.get("priority", 0)):
		reactions[target] = contact


func _same_group(a: Dictionary, b: Dictionary) -> bool:
	return not a.is_empty() and a.source == b.source and a.segment == b.segment and a.target == b.target


static func _contact_before(a: Dictionary, b: Dictionary) -> bool:
	if a.has("entity") or b.has("entity"):
		if a.source != b.source: return String(a.source) < String(b.source)
		if a.get("execution",0) != b.get("execution",0): return a.get("execution",0) < b.get("execution",0)
		if a.get("entity",0) != b.get("entity",0): return a.get("entity",0) < b.get("entity",0)
		if a.time != b.time: return a.time < b.time
	# One active behavior execution per source during this query. These fields
	# therefore also order instance IDs within this step independently of input order.
	for field: String in ["source", "segment", "target"]:
		var left := String(a[field])
		var right := String(b[field])
		if left != right:
			return left < right
	var first_time := float(a.get("time", 1.0))
	var second_time := float(b.get("time", 1.0))
	if first_time != second_time:
		return first_time < second_time
	for field: String in ["part", "region"]:
		var left := String(a.get(field, ""))
		var right := String(b.get(field, ""))
		if left != right:
			return left < right
	return false
