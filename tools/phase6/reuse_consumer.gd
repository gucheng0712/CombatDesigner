extends Node
## Standalone consumer of the plugin. Two characters share one graph. Each can
## use a two-charge burst, then replenish both charges with a timed event.
const World = preload("res://addons/combat_designer/world.gd")
const FIGHTER := "res://visitor.tres"
const GRAPH := "res://practice.tres"


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var writing := args.has("--create-fixture")
	if writing and not _author():
		get_tree().quit(1)
		return
	var config := ResourceLoader.load(FIGHTER, "", ResourceLoader.CACHE_MODE_IGNORE_DEEP) as CDCharacterConfig
	if config == null or not config.validation_errors().is_empty():
		get_tree().quit(1)
		return
	var world := World.new()
	world.trace_capacity = 256
	for name_id: StringName in [&"one", &"two"]:
		if not world.add_graph_actor(name_id, config):
			get_tree().quit(1)
			return
	var sequence := []
	for intent: String in ["burst", "burst", "burst", "refresh", "burst"]:
		for n: int in 2:
			var inputs := [{"actor":&"one","intent":intent,"ttl":1}] if n == 0 else []
			var step := world.step(inputs)
			sequence.append([step.step, String(world.node_for(&"one")), step.actors.one.variables.charges, step.actors.two.variables.charges])
	var expected := [
		[1,"burst",1,2], [2,"ready",1,2], [3,"burst",0,2], [4,"ready",0,2],
		[5,"ready",0,2], [6,"ready",0,2], [7,"refresh",2,2], [8,"ready",2,2],
		[9,"burst",1,2], [10,"ready",1,2],
	]
	var report := {"graph_revision":config.graph.revision(),"passed":sequence == expected,"sequence":sequence,
		"trace_sha256":JSON.stringify(world.trace_report()).sha256_text()}
	for arg: String in args:
		if not arg.begins_with("--report="): continue
		var file := FileAccess.open(arg.trim_prefix("--report="), FileAccess.WRITE)
		if file == null:
			get_tree().quit(2)
			return
		file.store_string(JSON.stringify(report,"  ")+"\n")
		file.close()
	print(JSON.stringify(report))
	get_tree().quit(0 if report.passed else 1)


func _author() -> bool:
	if FileAccess.file_exists(FIGHTER) or FileAccess.file_exists(GRAPH): return false
	var graph := CDBehaviorGraph.new()
	graph.graph_id = &"visitor"
	var charges := CDVariableDefinition.new()
	charges.variable_id = &"charges"
	charges.display_name = "剩余次数"
	charges.kind = &"int"
	charges.default_value = 2
	charges.has_min = true
	charges.has_max = true
	charges.max_value = 2
	graph.variables.append(charges)
	for key: StringName in [&"ready", &"burst", &"refresh", &"hurt", &"dead"]:
		var item := CDBehaviorNode.new()
		item.node_id = key
		item.definition = CDBehaviorDef.new()
		item.definition.behavior_id = key
		item.definition.frame_count = 2
		item.end_target = &"ready"
		graph.nodes.append(item)
	var ready_node := graph.node_for(&"ready")
	ready_node.definition.free_action = true
	ready_node.definition.loop = true
	var window := CDBehaviorTrack.new()
	window.kind = &"window"
	window.track_id = &"available"
	window.end_frame = 2
	ready_node.definition.tracks.append(window)
	for intent: StringName in [&"burst", &"refresh"]:
		var transfer := CDBehaviorTransition.new()
		transfer.rule_id = intent
		transfer.target = intent
		transfer.intent = intent
		transfer.window_id = window.track_id
		if intent == &"burst":
			transfer.priority = 1
			var spend := CDVariableOperation.new()
			spend.variable_id = charges.variable_id
			spend.operation = &"subtract"
			spend.value = 1
			transfer.variable_operations.append(spend)
		ready_node.rules.append(transfer)
	var allowed := CDVariableCondition.new()
	allowed.variable_id = charges.variable_id
	allowed.comparator = &">"
	allowed.value = 0
	var gate := CDConditionGroup.new()
	gate.conditions.append(allowed)
	graph.node_for(&"burst").entry_conditions = gate
	var tick := CDBehaviorTrack.new()
	tick.track_id = &"restored"
	graph.node_for(&"refresh").definition.tracks.append(tick)
	var op := CDVariableOperation.new()
	op.variable_id = charges.variable_id
	op.operation = &"reset"
	var binding := CDVariableEvent.new()
	binding.trigger = &"event"
	binding.track_id = tick.track_id
	binding.operations.append(op)
	graph.node_for(&"refresh").variable_events.append(binding)
	if ResourceSaver.save(graph,GRAPH,ResourceSaver.FLAG_CHANGE_PATH) != OK: return false
	var config := CDCharacterConfig.new()
	config.graph = graph
	config.initial_node = &"ready"
	config.hurt_node = &"hurt"
	config.death_node = &"dead"
	return ResourceSaver.save(config,FIGHTER) == OK
