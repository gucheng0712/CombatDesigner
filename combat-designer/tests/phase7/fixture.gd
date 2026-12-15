extends "../fixtures/rule_graph.gd"
## Deterministic contacts and candidate states for multi-target tests.
const Chase := preload("res://tests/fixtures/air/air_chase_target.gd")
const Step := preload("res://tests/fixtures/air/air_step.gd")
func _mixed(hit: StringName, block: StringName, reverse_order: bool) -> Dictionary:
	var graph := _base()
	var rule := _rule(&"confirm", &"finish")
	rule.required_hit = &"blade"
	graph.node_for(&"cast").rules.append(rule)
	var w := _world(graph, &"cast")
	var contacts := [_hit(hit, {"damage": 8}), _hit(block, {"blocked": true, "damage": 8})]
	if reverse_order: contacts.reverse()
	for t: Dictionary in contacts:
		_register(w,t.target, _config(graph))
	var after := w.step([_press()], contacts)
	var compact: Array = []
	var check: Dictionary = {}
	for row: Dictionary in w.trace_report().records:
		if row.phase == "contact":
			compact.append([row.target_actor, row.reason])
		if row.reason == "hit_check":
			check = row
	return {"hit":hit,"blocked":block,"reverse_order":reverse_order,"next":w.node_for(ACTOR),
			"health_after":[after.actors[hit].health,after.actors[block].health],"contacts":compact,
			"check":check}

func _select() -> Dictionary:
	var chase := Chase.new()
	var step := Step.new()
	var ctx := {"actor":ACTOR,"aim_target":&"a","normal_hit_targets":{&"blade":{&"a":true,&"b":true}},
			"target_states":{&"a":{"defeated":false,"grounded":true},&"b":{"defeated":false,"grounded":false}},
			"variables":{&"air_steps_left":2},"position":Vector3.ZERO,"positions":{&"a":Vector3(3.0,0,0),&"b":Vector3(0.8,0,0)}}
	var seg := {"segment":&"blade"}
	var result := {"soft_a_grounded_b_airborne":chase.evaluate(ctx,seg)}
	ctx.target_states[&"a"].grounded=false
	result["soft_step_a_far_b_near"]=step.evaluate(ctx,seg)
	ctx.aim_target=&"b"
	result["soft_step_b_near_control"]=step.evaluate(ctx,seg)
	chase.lock_for_actor=func(_actor: StringName) -> StringName: return &"a"
	ctx.target_states[&"a"].grounded=true
	result["manual_a_grounded"]=chase.evaluate(ctx,seg)
	return result

func _priority(tie: bool, rev: bool) -> Dictionary:
	var graph := _base()
	var w := World.new()
	var impacts := []
	w.impact_step=func(id: StringName, v: Vector3) -> void: impacts.append([id,v.x,v.y,v.z])
	_register(w,ACTOR, _config(graph), 10, 30)
	var c := [_hit(ACTOR, {"damage":12,"interrupt":true,"priority":1,"reaction":&"hurt","impact_velocity":Vector3(3,0,0)},&"a"),
			_hit(ACTOR, {"damage":4,"interrupt":true,"priority":1 if tie else 2,"reaction":&"finish","impact_velocity":Vector3(-1,4,0)},&"b")]
	if rev: c.reverse()
	for row: Dictionary in c: _register(w,row.source,_config(graph,&"cast"))
	var result := w.step([],c)
	return {"tie":tie, "reversed":rev, "hp":result.actors[ACTOR].health, "node":w.node_for(ACTOR), "impacts":impacts}

func _invalid_window() -> Dictionary:
	var graph := _base()
	var rule := _rule(&"confirm", &"finish")
	rule.required_hit = &"blade"
	var node := graph.node_for(&"cast")
	node.rules.append(rule)
	node.definition.find_window(&"open").end_frame=1
	node.definition.tracks[2].start_frame=2
	return {"window":"[0,1)","attack":"[2,3)","errors":graph.validation_errors(),"warnings":graph.reachability_warnings([&"idle",&"hurt",&"dead"])}

func _late() -> Dictionary:
	var graph := _base()
	graph.node_for(&"cast").rules.append(_rule(&"skip",&"finish"))
	var w := _world(graph, &"cast")
	_register(w,&"a",_config(graph))
	var before := w.step([_press()])
	var after := w.step([],[_hit(&"a",{"damage":8,"execution":1})])
	return {"source_after_transition":before.actors[ACTOR].behavior,"late_target_hp":after.actors[&"a"].health}

func _interrupt(keep: bool, interrupt: bool) -> Dictionary:
	var g := _base()
	var w := _world(g, &"finish")
	_register(w,&"a", _config(g,&"cast"))
	if keep: w.retain_on_interrupt.append(&"dodge")
	var one := w.step([_press(), _press(&"dodge")], [_hit(ACTOR, {"interrupt":interrupt, "damage":2,"target_freeze":2}, &"a")])
	var two := w.step([_press()])
	return {"keep_dodge":keep,"interrupt":interrupt,"input_at_hit":one.actors[ACTOR].inputs,"input_next":two.actors[ACTOR].inputs}

func _same(reverse_order: bool) -> Dictionary:
	var graph := _base()
	graph.node_for(&"cast").definition.tracks.append(_track(&"alpha",&"attack",0,3))
	var w := World.new()
	var impacts := []
	w.impact_step=func(id: StringName, v: Vector3) -> void: impacts.append([id,v.x,v.y,v.z])
	_register(w,ACTOR, _config(graph), 10, 30)
	_register(w,&"a",_config(graph,&"cast"))
	var c := [_hit(ACTOR, {"damage":12,"interrupt":true,"priority":1,"reaction":&"hurt","impact_velocity":Vector3(3,0,0)},&"a"),
			_hit(ACTOR, {"segment":&"alpha","damage":4,"interrupt":true,"priority":1,"reaction":&"finish","impact_velocity":Vector3(-1,4,0)},&"a")]
	if reverse_order: c.reverse()
	var result := w.step([],c)
	return {"reversed":reverse_order,"hp":result.actors[ACTOR].health,"node":w.node_for(ACTOR),"impacts":impacts}
