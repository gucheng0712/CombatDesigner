extends SceneTree
## External runner. Only the plugin is required; no scenes, test fixtures or
## sample resources are imported. See reuse.py for cold import and pack tests.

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
	if not world.add_graph_actor(ACTOR, _config(graph, first)):
		_check("register valid character", graph.validation_errors(), [])
	return world


func _press(intent := &"attack", ttl := 6) -> Dictionary:
	return {"actor":ACTOR, "intent":intent, "ttl":ttl}


func _hit(target: StringName, extra := {}, source := ACTOR) -> Dictionary:
	var hit := {"source":source,"target":target,"segment":&"blade"}
	hit.merge(extra, true)
	return hit


func _legacy() -> bool:
	var graph := _base()
	var world := _world(graph)
	var rows := [world.step([_press()]), world.step(), world.step(), world.step()]
	# These values were measured with _base() and the original 5FDB4069
	# Windows resource pack. Empty new fields must not perturb old reports.
	_check("graph revision", graph.revision(), "ae656989f1fbabaffcba742279d62635956aafc38f8d63daffb0dd4649b8b8ff")
	_check("step reports", JSON.stringify(rows).sha256_text(), "b77540d74eeb9173ad0de68f9367fbc42a24bc6ccdb9a1af02e577f8165493cb")
	_check("trace", JSON.stringify(world.trace_report()).sha256_text(), "5d01c982122ea78da637c6c29d28bd8d954e46cf32fe722bd1f3cf75dd21c444")
	_check("no empty snapshot key", world.condition_snapshot(ACTOR).has("variables"), false)
	return true


func _variable(key: StringName, value: Variant, on_land := false) -> CDVariableDefinition:
	var row := CDVariableDefinition.new()
	row.variable_id = key
	row.kind = &"int" if value is int else &"bool"
	row.default_value = value
	row.reset_on_land = on_land
	return row


func _graph() -> CDBehaviorGraph:
	var graph := _base()
	graph.variables.append(_variable(&"allow", true, true))
	graph.variables.append(_variable(&"counter", 0))
	return graph


func _op(key: StringName, operation: StringName, value: Variant = false) -> CDVariableOperation:
	var op := CDVariableOperation.new()
	op.variable_id = key
	op.operation = operation
	op.value = value
	return op


func _add(value := 1) -> CDVariableOperation:
	return _op(&"counter", &"add", value)


func _event(trigger: StringName, operations: Array, track := &"") -> CDVariableEvent:
	var e := CDVariableEvent.new()
	e.trigger = trigger
	e.track_id = track
	e.operations.assign(operations)
	return e


func _condition(key: StringName, comparison: StringName, value: Variant) -> CDVariableCondition:
	var condition := CDVariableCondition.new()
	condition.variable_id = key
	condition.comparator = comparison
	condition.value = value
	return condition


func _group(items: Array, mode := &"all") -> CDConditionGroup:
	var group := CDConditionGroup.new()
	group.mode = mode
	group.conditions.assign(items)
	return group


func _guard(value: bool) -> CDConditionGroup:
	return _group([_condition(&"allow", &"==", value)])


func _count(world: World) -> int:
	return world.variable_value(ACTOR, &"counter", -999)


func _records(world: World, phase: String, reason := "") -> Array[Dictionary]:
	var records: Array[Dictionary] = []
	for row: Dictionary in world.trace_report().records:
		if row.actor == ACTOR and row.phase == phase and (reason.is_empty() or row.reason == reason):
			records.append(row)
	return records


func _lifecycle() -> bool:
	var graph := _graph()
	var idle := graph.node_for(&"idle")
	var cast := graph.node_for(&"cast")
	idle.definition.free_action = true
	idle.variable_events.append(_event(&"exit", [_add(2)]))
	idle.rules[0].variable_operations.append(_op(&"counter", &"set", 5))
	cast.variable_events.append(_event(&"enter", [_add(3), _op(&"allow", &"set", false)]))
	cast.variable_events.append(_event(&"event", [_add(1)], &"pulse"))
	cast.variable_events.append(_event(&"exit", [_add(10)]))
	var world := _world(graph)
	world.add_graph_actor(&"partner", _config(graph))
	var original := graph.revision()
	var step := world.step([_press()])
	_check("exit then rule commit then enter then frame zero", _count(world), 9)
	_check("V14 independent characters", step.actors.partner.variables, {"allow":true,"counter":0})
	_check("world copy of variables", step.actors.hero.variables, {"allow":false,"counter":9})
	_check("graph resource remains immutable", graph.revision(), original)
	var history := world.variable_history(ACTOR)
	_check("history before/after", [history.counter.before, history.counter.after], [8,9])
	_check("last write frame", [history.counter.reason, history.counter.world_step, history.counter.source], ["event",1,"cast"])
	var snapshot := world.condition_snapshot(ACTOR)
	step.actors.hero.variables.counter = -10
	snapshot.variables.counter = -20
	history.counter.after = -30
	_check("read-only copies", [_count(world), world.variable_history(ACTOR).counter.after], [9,9])
	_check("missing value fallback", world.variable_value(ACTOR, &"other", 8), 8)
	world.set_paused(true)
	_check("paused", world.step(), {})
	_check("pause holds values", _count(world), 9)
	world.single_step()
	_check("frame zero is not repeated", _count(world), 9)
	world.single_step()
	_check("ordinary end exits once", [world.node_for(ACTOR), _count(world)], ["idle",19])
	_check("cross-node persistence", world.variable_value(ACTOR, &"allow"), false)
	traces.lifecycle = world.trace_report()
	cast.variable_events.clear()
	graph.variable_for(&"counter").default_value = 77
	world.reset()
	_check("reset restores pinned defaults", world.snapshot().actors.hero.variables, {"allow":true,"counter":0})
	world.free_start_at_step_end = true
	world.step([_press()])
	_check("step-end enters now, frame zero later", _count(world), 8)
	world.step()
	_check("deferred frame zero", _count(world), 9)
	return true


func _operations() -> bool:
	var graph := _graph()
	var count := graph.variable_for(&"counter")
	count.default_value = 1
	count.has_min = true
	count.min_value = -1
	count.has_max = true
	count.max_value = 3
	var cast := graph.node_for(&"cast")
	cast.definition.loop = true
	cast.variable_events.append(_event(&"enter", [_add(10), _op(&"allow", &"set", false)]))
	cast.variable_events.append(_event(&"event", [_op(&"counter", &"subtract", 8)], &"pulse"))
	cast.definition.tracks.append(_track(&"refresh", &"event", 1, 2))
	cast.variable_events.append(_event(&"event", [_op(&"counter", &"reset"), _op(&"allow", &"reset")], &"refresh"))
	var world := _world(graph, &"cast")
	_check("enter on spawn and upper bound", _count(world), 3)
	world.step()
	_check("lower bound", _count(world), -1)
	world.step()
	_check("reset bool and integer", world.condition_snapshot(ACTOR).variables, {"allow":true, "counter":1})
	world.step()
	world.step()
	_check("loop repeats event", _count(world), -1)
	_check("loop does not enter again", world.variable_value(ACTOR, &"allow"), true)
	# The cap must be applied before a signed add or subtract can wrap around.
	cast.variable_events.clear()
	cast.variable_events.append(_event(&"enter", [_add(9223372036854775807)]))
	cast.variable_events.append(_event(&"event", [_op(&"counter", &"set", -5),
			_op(&"counter", &"subtract", 9223372036854775807)], &"pulse"))
	count.min_value = -5
	world = _world(graph, &"cast")
	_check("large positive increment never wraps", _count(world), 3)
	world.step()
	_check("large decrement never wraps", _count(world), -5)
	return true


func _conditions() -> bool:
	var graph := _graph()
	var idle := graph.node_for(&"idle")
	var cast := graph.node_for(&"cast")
	var rule := idle.rules[0] as CDBehaviorTransition
	rule.cost = 5
	rule.variable_operations.append(_add())
	cast.entry_conditions = _guard(true)
	var world := _world(graph)
	for row: Array in [
		[&"==",0,true], [&"==",1,false], [&"!=",2,true], [&"!=",0,false],
		[&"<",1,true], [&"<",0,false], [&"<=",0,true], [&"<=",-1,false],
		[&">",-1,true], [&">",0,false], [&">=",0,true], [&">=",1,false]
	]:
		rule.variable_conditions = _group([_condition(&"counter", row[0], row[1])])
		_check("0 %s %d" % [row[0], row[1]], world.variable_check(ACTOR, rule), row[2])
	var enabled := _condition(&"allow", &"==", true)
	var denied := _condition(&"allow", &"!=", true)
	var zero := _condition(&"counter", &"==", 0)
	rule.variable_conditions = _group([enabled, _group([denied,zero], &"any")])
	_check("nested all-any", world.variable_check(ACTOR, rule), true)
	rule.variable_conditions = _group([denied, _group([enabled,zero])], &"any")
	_check("nested any-all", world.variable_check(ACTOR, rule), true)
	rule.variable_conditions = _group([denied, _group([enabled,denied])], &"any")
	_check("nested negative", world.variable_check(ACTOR, rule), false)
	_check("queries do not write, pay or append records", [_count(world),world.values.stamina(ACTOR),world.trace_report().records.size()], [0,10,0])
	world = _world(graph)
	var state := world.step([_press()]).actors.hero as Dictionary
	_check("failure does not spend", [world.node_for(ACTOR),state.stamina,_count(world),state.inputs.size()], ["idle",10,0,1])
	_check("rule rejection", not _records(world, "candidate", "variable_condition").is_empty(), true)
	rule.variable_conditions = _guard(true)
	cast.entry_conditions = _guard(false)
	world = _world(graph)
	_check("public target and rule checks", [world.can_enter(ACTOR, &"cast"),world.variable_check(ACTOR, rule)], [false,false])
	world.step([_press()])
	_check("entry rejection", not _records(world, "candidate", "entry_condition").is_empty(), true)
	var failed := false
	for row: Dictionary in _records(world, "condition", "variable"):
		if row.scope == "entry" and row.variable_id == &"allow":
			failed = row.actual == true and row.expected == false and not row.passed and row.comparator == &"=="
	_check("explainable failure", failed, true)
	traces.denied = world.trace_report()
	return true


func _arbitration() -> bool:
	var graph := _graph()
	var idle := graph.node_for(&"idle")
	var local := idle.rules[0] as CDBehaviorTransition
	var global := _rule(&"base", &"finish", 9)
	global.window_id = &""
	global.variable_operations.append(_add(4))
	graph.global_rules.append(global)
	local.overrides_global = global.rule_id
	local.variable_operations.append(_add(2))
	local.variable_conditions = _guard(false)
	var world := _world(graph)
	world.step([_press()])
	_check("unqualified local falls back", [world.node_for(ACTOR),_count(world)], ["finish",4])
	local.replace_global = true
	world = _world(graph)
	world.step([_press()])
	_check("explicit replacement suppresses global", [world.node_for(ACTOR),_count(world)], ["idle",0])
	local.variable_conditions = _guard(true)
	local.replace_global = false
	world = _world(graph)
	world.step([_press()])
	_check("qualified local takes priority", [world.node_for(ACTOR),_count(world)], ["cast",2])
	local.cost = 11
	world = _world(graph)
	world.step([_press()])
	_check("insufficient stamina falls back without local write", [world.node_for(ACTOR),_count(world)], ["finish",4])
	local.cost = 0
	local.overrides_global = &""
	world = _world(graph)
	world.step([_press()])
	_check("lower priority loses without writing", [world.node_for(ACTOR),_count(world)], ["finish",4])
	global.variable_conditions = _guard(false)
	world = _world(graph)
	world.step([_press()])
	_check("global has the same guard semantics", [world.node_for(ACTOR),_count(world)], ["cast",2])
	graph.global_rules.clear()
	var chord := _rule(&"pair", &"finish", 10)
	chord.chord_intent = &"jump"
	chord.chord_steps = 3
	chord.wait_steps = 2
	idle.rules.append(chord)
	for target_gate: bool in [true, false]:
		graph.node_for(&"finish").entry_conditions = _guard(not target_gate)
		chord.variable_conditions = _guard(target_gate)
		world = _world(graph)
		world.step([_press()])
		_check("ineligible chord does not delay single (entry=%s)" % target_gate, world.node_for(ACTOR), "cast")
	graph.node_for(&"finish").entry_conditions = _guard(true)
	chord.variable_conditions = _guard(true)
	chord.variable_operations.append(_add(3))
	world = _world(graph)
	world.step([_press()])
	_check("eligible chord waits", [world.node_for(ACTOR),_count(world)], ["idle",0])
	world.step([_press(&"jump")])
	_check("paired inputs produce a single write", [world.node_for(ACTOR),_count(world)], ["finish",3])
	return true


func _fifth_hit() -> bool:
	var graph := _graph()
	var cast := graph.node_for(&"cast")
	var last := _rule(&"last", &"finish")
	last.variable_conditions = _group([_condition(&"counter", &">=", 5)])
	last.required_hit = &"blade"
	last.variable_operations.append(_op(&"allow", &"set", false))
	cast.rules.append(last)
	cast.variable_events.append(_event(&"hit", [_add()], &"blade"))
	graph.node_for(&"finish").entry_conditions = _group([_condition(&"counter", &"==", 5)])
	var results: Array = []
	for recording: bool in [true, false]:
		var world := _world(graph, &"cast")
		world.record_steps = recording
		if not recording: world.trace_capacity = 0
		for target: StringName in [&"a", &"b", &"c", &"d", &"e", &"shield", &"immune"]:
			var other := _base()
			if target == &"immune":
				other.node_for(&"idle").definition.tracks.append(_track(&"invulnerable", &"effect", 0, 3))
			world.add_graph_actor(target, _config(other))
		var initial := [_hit(&"c"),_hit(&"b"),_hit(&"a"),_hit(&"c",{"region":&"other"}),
				_hit(&"shield",{"blocked":true}),_hit(&"immune")]
		if not recording: initial.reverse()
		world.step([_press()],initial)
		_check("three distinct, no duplicate, immune or blocked", _count(world), 3)
		_check("no rule below threshold", world.node_for(ACTOR), "cast")
		world.step([],[_hit(&"d"),_hit(&"a")])
		_check("same execution cannot hit same target twice", _count(world), 4)
		world.step([],[_hit(&"e")])
		_check("V13 fifth hit and buffered attack on same step", [world.node_for(ACTOR),_count(world),world.variable_value(ACTOR, &"allow")], ["finish",5,false])
		results.append(world.snapshot())
		if recording:
			traces.fifth_hit = world.trace_report()
			var observed: Array = []
			for entry: Dictionary in _records(world, "condition", "variable"):
				var write: Dictionary = entry.last_change
				observed.append([entry.scope,entry.world_step,entry.actual,write.reason,write.world_step,write.after,write.source])
			_check("same-step reads trace to their own provisional write", observed, [
					["rule",1,3,"hit",1,3,"cast"], ["rule",2,4,"hit",2,4,"cast"],
					["rule",3,5,"hit",3,5,"cast"], ["entry",3,5,"hit",3,5,"cast"]])
	_check("recording and contact order independence", results[0].actors.hero, results[1].actors.hero)
	var miss := _world(graph, &"cast")
	miss.step()
	miss.step()
	miss.step()
	_check("whiff never increments", _count(miss), 0)
	return true
func _landing(_step: int, _actors: Dictionary) -> Dictionary:
	return {"movement":{ACTOR:{"position":Vector3.ZERO,"velocity":Vector3.ZERO,"facing":Vector3.FORWARD,
			"grounded":_step > 1, "landed":_step == 2}}, "contacts":[]}


func _interrupt_landing(_step: int, actors: Dictionary) -> Dictionary:
	var response := _landing(_step, actors)
	if _step == 2:
		response.contacts = [_hit(&"other"), _hit(ACTOR,{"interrupt":true},&"other")]
	return response


func _landing_order() -> bool:
	var graph := _graph()
	var cast := graph.node_for(&"cast")
	var hurt := graph.node_for(&"hurt")
	var finish := graph.node_for(&"finish")
	cast.variable_events.append(_event(&"enter", [_op(&"allow", &"set",false)]))
	cast.variable_events.append(_event(&"hit", [_add(1)], &"blade"))
	cast.variable_events.append(_event(&"exit", [_add(4)]))
	graph.variable_events.append(_event(&"land", [_add(2)]))
	graph.variable_events.append(_event(&"interrupted", [_add(8)]))
	hurt.variable_events.append(_event(&"enter", [_add(16)]))
	hurt.entry_conditions = _guard(false)
	finish.entry_conditions = _guard(false)
	cast.landing_target = &"finish"
	var active := _rule(&"special", &"idle")
	active.variable_operations.append(_add(100))
	cast.rules.append(active)
	var world := _world(graph, &"cast")
	world.add_graph_actor(&"other", _config(_base(), &"cast"))
	world.spatial_step = _interrupt_landing
	world.step()
	_check("not reset while airborne", world.variable_value(ACTOR,&"allow"), false)
	world.step([_press()])
	_check("V15 hit beats landing and input despite target guard", [world.node_for(ACTOR),_count(world)], ["hurt",31])
	_check("actual landing still resets during forced reaction", world.variable_value(ACTOR,&"allow"), true)
	var reasons: Array = []
	for row: Dictionary in _records(world, "variable"):
		if row.variable_id == &"counter": reasons.append(row.reason)
	_check("write order", reasons, ["hit","land","exit","interrupted","enter"])
	traces.landing_forced = world.trace_report()
	world = _world(graph, &"cast")
	world.spatial_step = _landing
	world.step()
	world.step([_press()])
	_check("landing bypasses voluntary guard", [world.node_for(ACTOR),_count(world)], ["finish",6])
	world.step()
	_check("not repeated on ground", _count(world), 6)
	cast.landing_target = &""
	cast.rules.clear()
	cast.end_target = &"finish"
	world = _world(graph, &"cast")
	world.spatial_step = _landing
	world.step()
	world.step()
	_check("landing reset even when action continues", [world.node_for(ACTOR),_count(world),world.variable_value(ACTOR,&"allow")], ["cast",2,true])
	world.step()
	_check("natural end is not a voluntary entry", world.node_for(ACTOR), "finish")
	graph.node_for(&"dead").entry_conditions = _guard(false)
	world = _world(graph, &"cast")
	world.add_graph_actor(&"other", _config(_base(), &"cast"))
	world.step([],[_hit(ACTOR,{"interrupt":true, "damage":110},&"other")])
	_check("death wins and is not a hit interruption", [world.node_for(ACTOR),_count(world)], ["dead",4])
	world = _world(graph, &"cast")
	world.add_graph_actor(&"other", _config(_base(), &"cast"))
	world.step([],[_hit(ACTOR,{"interrupt":true},&"other")])
	_check("interruption alone cannot trigger a landing reset", [world.node_for(ACTOR),world.variable_value(ACTOR,&"allow")], ["hurt",false])
	return true


func _freeze() -> bool:
	var graph := _graph()
	var cast := graph.node_for(&"cast")
	cast.variable_events.append(_event(&"event", [_add()], &"pulse"))
	cast.variable_events.append(_event(&"hit", [_add()], &"blade"))
	cast.rules.append(_rule(&"advance", &"finish"))
	var finish := graph.node_for(&"finish")
	finish.definition.tracks.append(_track(&"next", &"event", 0, 1))
	finish.variable_events.append(_event(&"enter", [_add(3)]))
	finish.variable_events.append(_event(&"event", [_add(5)], &"next"))
	var world := _world(graph, &"cast")
	world.add_graph_actor(&"other", _config(_base()))
	world.step([_press()],[_hit(&"other",{"attacker_freeze":2})])
	_check("immediate enter before hitstop", _count(world), 5)
	world.step()
	world.step()
	_check("no frame-zero operation during hitstop", _count(world), 5)
	world.step()
	_check("one frame-zero operation after thaw", _count(world), 10)
	graph.variable_events.append(_event(&"interrupted", [_add(7)]))
	world = _world(graph, &"cast")
	world.add_graph_actor(&"other", _config(_base()))
	world.add_graph_actor(&"third", _config(_base(), &"cast"))
	world.step([_press()],[_hit(&"other",{"attacker_freeze":2})])
	world.step([],[_hit(ACTOR, {"interrupt":true}, &"third")])
	_check("third-party interrupt during hitstop", [world.node_for(ACTOR),_count(world)], ["hurt",12])
	world.step()
	world.step()
	_check("discarded frame zero never runs", _count(world), 12)
	return true


class Probe extends CDExtensionType:
	var script_request: Dictionary
	var observed: Variant

	func evaluate(context: Dictionary, _parameters: Dictionary) -> Dictionary:
		observed = context.variables.counter
		context.variables.counter = -1
		return {"passed":true}

	func on_event(context: Dictionary, _parameters: Dictionary) -> Dictionary:
		context.variables.counter = -2
		return script_request


func _extension_world(graph: CDBehaviorGraph, probe: Probe) -> World:
	var world := World.new()
	world.trace_capacity = 256
	world.register_extension(&"counter_probe", probe)
	world.add_graph_actor(ACTOR, _config(graph,&"cast"))
	return world


func _extensions() -> bool:
	var graph := _graph()
	var cast := graph.node_for(&"cast")
	var ext := CDExtensionRef.new()
	ext.type_id = &"counter_probe"
	cast.definition.tracks[1].extension = ext
	var probe := Probe.new()
	probe.script_request = {"variable_operations":[_add(2)]}
	var active := _rule(&"continue", &"finish", 12)
	active.extensions.append(ext)
	active.variable_conditions = _group([_condition(&"counter",&"==",2)])
	cast.rules.append(active)
	var world := _extension_world(graph, probe)
	world.step([_press()])
	_check("typed writes without script transfer", [world.node_for(ACTOR),_count(world)], ["finish",2])
	_check("read-only contexts see event changes", probe.observed, 2)
	probe.script_request = {"variable_operations":[_add(),_op(&"unknown",&"set",true)],"target":&"finish"}
	world = _extension_world(graph, probe)
	world.step()
	_check("invalid script request rejects all operations and transfer", [world.node_for(ACTOR),_count(world)], ["cast",0])
	_check("script failure traced", _records(world,"script","invalid_variable_operations").size(), 1)
	probe.script_request = {"variable_operations":[_add(),_op(&"allow",&"set",0)], "target":&"finish"}
	world = _extension_world(graph, probe)
	world.step()
	_check("invalid script type rejects transfer and earlier writes", [world.node_for(ACTOR),_count(world)], ["cast",0])
	probe.script_request = {"variable_operations":[_add()], "target":&"absent"}
	world = _extension_world(graph, probe)
	world.step()
	_check("unknown requested target cannot write", _count(world), 0)
	probe.script_request = {"variable_operations":[_op(&"allow",&"set",false)],"target":&"finish"}
	graph.node_for(&"finish").entry_conditions = _guard(true)
	world = _extension_world(graph, probe)
	world.step()
	_check("script entry blocked, event still committed", [world.node_for(ACTOR),world.variable_value(ACTOR,&"allow")], ["cast",false])
	graph.node_for(&"finish").entry_conditions = _guard(false)
	world = _extension_world(graph, probe)
	world.step()
	_check("script can enter after valid operation", world.node_for(ACTOR), "finish")
	return true
func _schema() -> bool:
	var graph := _graph()
	var cast := graph.node_for(&"cast")
	var rule := graph.node_for(&"idle").rules[0] as CDBehaviorTransition
	var global := _rule(&"global", &"finish", 4)
	global.window_id = &""
	global.variable_operations.append(_add())
	graph.global_rules.append(global)
	graph.variable_events.append(_event(&"interrupted", [_add()]))
	cast.variable_events.append(_event(&"enter", [_add()]))
	cast.entry_conditions = _group([_group([_condition(&"counter",&"<",3)],&"any")])
	rule.variable_conditions = _group([_condition(&"counter",&"<",3)])
	rule.variable_operations.append(_add())
	_check("six uses", graph.variable_references(&"counter").size(), 6)
	_check("no ID collision", graph.rename_variable(&"counter",&"allow"), false)
	_check("invalid stable ID", graph.rename_variable(&"counter",&"1 bad"), false)
	var old := graph.revision()
	_check("atomic rename", graph.rename_variable(&"counter",&"energy"), true)
	_check("rename updates all uses", [graph.variable_references(&"counter").size(),graph.variable_references(&"energy").size()], [0,6])
	_check("schema change updates revision", graph.revision() != old, true)
	_check("rebind valid", Array(graph.validation_errors()), [])
	_check("reverse rename", graph.rename_variable(&"energy",&"counter"), true)
	_check("original revision after reversal", graph.revision(), old)
	var cases := {
		"duplicate ID": func(g: CDBehaviorGraph): g.variables.append(_variable(&"allow",true)),
		"invalid ID": func(g: CDBehaviorGraph): g.variables.append(_variable(&"two words",true)),
		"bad kind": func(g: CDBehaviorGraph): g.variable_for(&"allow").kind = &"decimal",
		"boolean default": func(g: CDBehaviorGraph): g.variable_for(&"allow").default_value = 1,
		"boolean maximum": func(g: CDBehaviorGraph): g.variable_for(&"allow").has_max = true,
		"range": func(g: CDBehaviorGraph):
			var v := g.variable_for(&"counter")
			v.has_min = true
			v.has_max = true
			v.min_value = 2
			v.max_value = 1,
		"missing definition": func(g: CDBehaviorGraph): g.variables.pop_back(),
		"unknown event": func(g: CDBehaviorGraph): g.variable_events.append(_event(&"enter",[_add()])),
		"duplicate event binding": func(g: CDBehaviorGraph): g.node_for(&"cast").variable_events.append(_event(&"enter",[_add()])),
		"wrong track kind": func(g: CDBehaviorGraph): g.node_for(&"cast").variable_events.append(_event(&"hit",[_add()],&"pulse")),
		"missing track": func(g: CDBehaviorGraph): g.node_for(&"cast").variable_events.append(_event(&"event",[_add()],&"lost")),
		"wrong operation": func(g: CDBehaviorGraph): g.global_rules[0].variable_operations.append(_op(&"allow",&"add",1)),
		"negative increment": func(g: CDBehaviorGraph): g.global_rules[0].variable_operations.append(_add(-1)),
		"operation type": func(g: CDBehaviorGraph): g.global_rules[0].variable_operations.append(_op(&"counter",&"set",false)),
		"bad bool comparator": func(g: CDBehaviorGraph): g.node_for(&"idle").entry_conditions = _group([_condition(&"allow",&"<",true)]),
		"bad compare value": func(g: CDBehaviorGraph): g.node_for(&"idle").entry_conditions = _group([_condition(&"allow",&"==",1)]),
		"depth": func(g: CDBehaviorGraph): g.node_for(&"idle").entry_conditions = _group([_group([_guard(true)])]),
		"empty group": func(g: CDBehaviorGraph): g.node_for(&"idle").entry_conditions = _group([]),
	}
	for name: String in cases:
		var broken := graph.duplicate_deep(Resource.DEEP_DUPLICATE_ALL) as CDBehaviorGraph
		cases[name].call(broken)
		var errors := _config(broken).validation_errors()
		_check("reject " + name, not errors.is_empty(), true)
	return true


func _initialize() -> void:
	var output := ""
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--out="): output = argument.trim_prefix("--out=")
	if output.is_empty() or DirAccess.make_dir_recursive_absolute(output) != OK:
		printerr("Use -- --out=<absolute report directory>")
		quit(2)
		return
	var suites := [_legacy,_lifecycle,_operations,_conditions,_arbitration,_fifth_hit,_landing_order,_freeze,_extensions,_schema]
	for test: Callable in suites:
		suite = test.get_method().trim_prefix("_")
		if test.call() != true:
			_check("ran to completion", false, true)
	var report := {"engine":Engine.get_version_info(), "suites":suites.size(), "checks":checks,
		"failures":failures,"passed":failures == 0}
	for pair: Array in [["results",report],["trace",traces]]:
		var file := FileAccess.open(output.path_join(pair[0]+".json"),FileAccess.WRITE)
		if file == null:
			quit(2)
			return
		file.store_string(JSON.stringify(pair[1],"  ")+"\n")
		file.close()
	print("Variable rules: %d checks, %d failures" % [checks.size(),failures])
	quit(1 if failures else 0)
