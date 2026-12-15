extends SceneTree
## Minimal synthetic graph for the variable and target arbitration tests.
const World = preload("res://addons/combat_designer/world.gd")
const ACTOR := &"hero"
var checks: Array[Dictionary] = []
var traces := {}
var failures := 0
var suite := ""


func _check(label: String, actual: Variant, expected: Variant) -> void:
	var passed := JSON.stringify(actual) == JSON.stringify(expected)
	checks.append({"suite":suite, "name":label, "actual":actual, "expected":expected, "passed":passed})
	if not passed:
		failures += 1
		printerr(suite, " ", label, " expected ", expected, ", got ", actual)


func _track(id: StringName, kind: StringName, start: int, end: int) -> CDBehaviorTrack:
	var track := CDBehaviorTrack.new()
	track.track_id = id
	track.kind = kind
	track.start_frame = start
	track.end_frame = end
	return track


func _rule(id: StringName, target: StringName, priority := 1, intent := &"attack") -> CDBehaviorTransition:
	var rule := CDBehaviorTransition.new()
	rule.rule_id = id
	rule.target = target
	rule.intent = intent
	rule.priority = priority
	rule.window_id = &"open"
	return rule


func _base() -> CDBehaviorGraph:
	var graph := CDBehaviorGraph.new()
	graph.graph_id = &"training"
	for key: StringName in [&"idle", &"cast", &"finish", &"hurt", &"dead"]:
		var node := CDBehaviorNode.new()
		node.node_id = key
		node.definition = CDBehaviorDef.new()
		node.definition.behavior_id = key
		node.definition.loop = key == &"idle"
		node.definition.frame_count = 3
		node.definition.tracks.append(_track(&"open", &"window", 0, 3))
		if key == &"cast":
			node.definition.tracks.append(_track(&"pulse", &"event", 0, 1))
			node.definition.tracks.append(_track(&"blade", &"attack", 0, 3))
		node.end_target = &"idle"
		graph.nodes.append(node)
	graph.node_for(&"idle").rules.append(_rule(&"start", &"cast"))
	return graph


func _config(graph: CDBehaviorGraph, first := &"idle") -> CDCharacterConfig:
	var cfg := CDCharacterConfig.new()
	cfg.graph = graph
	cfg.initial_node = first
	cfg.hurt_node = &"hurt"
	cfg.death_node = &"dead"
	return cfg


func _world(graph: CDBehaviorGraph, first := &"idle") -> World:
	var world := World.new()
	world.trace_capacity = 1024
	world.free_start_at_step_end = false
	_register(world, ACTOR, _config(graph, first))
	return world


func _press(intent := &"attack", ttl := 6) -> Dictionary:
	return {"actor":ACTOR, "intent":intent, "ttl":ttl}


func _hit(target: StringName, extra := {}, source := ACTOR) -> Dictionary:
	var hit := {"source":source,"target":target,"segment":&"blade"}
	hit.merge(extra, true)
	return hit


func _register(world: World, id: StringName, config: CDCharacterConfig, stamina := 10, health := 100) -> void:
	if not world.add_graph_actor(id, config, stamina, health):
		_check("register " + str(id), false, true)
