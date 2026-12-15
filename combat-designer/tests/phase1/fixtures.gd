extends RefCounted

const World = preload("res://addons/combat_designer/world.gd")
const Library = preload("res://addons/combat_designer/behavior_library.gd")
const Behavior = preload("res://addons/combat_designer/behavior_def.gd")
const Track = preload("res://addons/combat_designer/behavior_track.gd")
const Rule = preload("res://addons/combat_designer/behavior_transition.gd")

const SAMPLE_IDS: Array[String] = ["idle", "light_attack", "light_follow", "dodge", "hurt", "dead"]


static func sample(id: String) -> Behavior:
	return Library.load_behavior("res://tests/fixtures/rules/%s.tres" % id)


static func behavior(id: String, frames: int, end: String = "idle") -> Behavior:
	var definition := Behavior.new()
	definition.behavior_id = id
	definition.frame_count = frames
	definition.end_behavior = end
	return definition


static func track(id: String, kind: String, first: int, end: int) -> Track:
	var value := Track.new()
	value.track_id = id
	value.kind = kind
	value.start_frame = first
	value.end_frame = end
	return value


static func add_rule(definition: Behavior, id: String, intent: String, target: String,
		window: String, cost: int = 0, priority: int = 0, cooldown: int = 0) -> void:
	var value := Rule.new()
	value.rule_id = id
	value.intent = intent
	value.target = target
	value.window_id = window
	value.cost = cost
	value.priority = priority
	value.cooldown_steps = cooldown
	definition.transitions.append(value)


static func new_world(extra: Array = [], actor_order: Array[StringName] = []) -> World:
	var world := World.new(null, actor_order)
	for id in SAMPLE_IDS:
		world.add_behavior(sample(id))
	for definition: Resource in extra:
		world.add_behavior(definition)
	return world


static func emitter() -> Behavior:
	var definition := behavior("emitter", 2)
	definition.loop = true
	definition.tracks.append(track("pulse", "attack", 0, 2))
	return definition


static func input(actor: String, intent: String, ttl: int = 6) -> Dictionary:
	return {"actor": actor, "intent": intent, "ttl": ttl}


static func touch(source: String, target: String, segment: String, extra: Dictionary = {}) -> Dictionary:
	var contact := {"source": source, "target": target, "segment": segment}
	contact.merge(extra, true)
	return contact


static func events(rows: Array, actor: String, kind: String, id: String = "") -> Array:
	var result: Array = []
	for row: Dictionary in rows:
		for event: Dictionary in row["events"]:
			if event["actor"] == actor and event["kind"] == kind and (id.is_empty() or event["id"] == id):
				result.append(event)
	return result


static func frames(rows: Array, actor: String, kind: String, id: String) -> Array:
	var numbers: Array = []
	for event: Dictionary in events(rows, actor, kind, id):
		numbers.append(event["frame"])
	return numbers


static func ints(first: int, end: int) -> Array:
	var values: Array = []
	for i in range(first, end):
		values.append(i)
	return values
