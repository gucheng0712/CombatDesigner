extends "original.gd"
const Picker = preload("res://addons/combat_designer/target_selector.gd")

func _initialize() -> void:
	suite = "A1"
	for rev: bool in [false,true]:
		for hit: StringName in [&"a",&"b"]:
			var row := _mixed(hit,&"b" if hit==&"a" else &"a",rev)
			_check("mixed %s %s" % [hit,rev],[row.health_after,row.next,row.check.outcome.target_actor,row.check.outcome.outcome],[[92,100],"finish",hit,"hit"])
			traces[str([hit,rev])] = row
		var g := _base()
		var r := _rule(&"confirm",&"finish")
		r.required_hit = &"blade"
		r.target_scope = 1
		g.node_for(&"cast").rules.append(r)
		var w := _world(g,&"cast")
		w.manual_target = func(_id: StringName) -> StringName: return &"b"
		for t: StringName in [&"a",&"b"]: w.add_graph_actor(t,_config(g))
		var pair := [_hit(&"a"),_hit(&"b",{"blocked":true})]
		if rev: pair.reverse()
		w.step([_press()],pair)
		_check("manual blocked",w.node_for(ACTOR),"cast")
		var ledger := w.segment_outcomes(ACTOR,&"blade")
		ledger.clear()
		_check("query detached",w.segment_outcomes(ACTOR,&"blade").size(),2)
		traces["manual"] = w.trace_report()
	suite = "A2"
	var g := _base()
	var action := g.node_for(&"cast").definition
	action.tracks.append(_track(&"second",&"attack",1,3))
	var w := _world(g,&"cast")
	for t: StringName in [&"a",&"b"]: w.add_graph_actor(t,_config(g))
	var hits := []
	for t: StringName in [&"a",&"b"]:
		for index in 3:
			hits.append(_hit(t,{"damage":8,"time":1.0 if index == 0 else 0.2,"region":["arm","tip","base"][index],"part":"torso"}))
	w._actors[&"a"].effects[&"invulnerable"]=true
	w.step([],hits)
	_check("immune, other settled",[w.values.health(&"a"),w.values.health(&"b")],[100,92])
	w._actors[&"a"].effects.clear()
	w.step([],hits)
	_check("immune removed",[w.values.health(&"a"),w.values.health(&"b")],[92,92])
	w.step([],hits+[_hit(&"a",{"damage":2,"segment":&"second"}),_hit(&"b",{"damage":2,"segment":&"second"})])
	_check("new segment",[w.values.health(&"a"),w.values.health(&"b")],[90,90])
	traces["areas"]=w.trace_report()
	for contacts: Array in [[],[_hit(&"a",{"blocked":true}),_hit(&"b",{"blocked":true})]]:
		var graph := _base()
		graph.node_for(&"cast").rules.append(_rule(&"combo",&"finish"))
		var game := _world(graph,&"cast")
		for t: StringName in [&"a",&"b"]: game.add_graph_actor(t,_config(graph))
		game.step([_press()],contacts)
		_check("ordinary",game.node_for(ACTOR),"finish")
	_direction()
	_count_cases()
	_forced()
	_selection()
	suite = "D4"
	var issue := _invalid_window()
	_check("impossible window",issue.warnings.size(),1)
	var output := FileAccess.open(OS.get_cmdline_user_args()[0],FileAccess.WRITE)
	output.store_string(JSON.stringify({"checks":checks,"failures":failures,"traces":traces},"  "))
	output.close()
	print("P7 RULES ",checks.size()," failed ",failures)
	quit(failures)

func _count_cases() -> void:
	suite="A3"
	for blocked: bool in [false,true]:
		var g := _base()
		var count := CDVariableDefinition.new()
		count.variable_id=&"count"
		count.kind=&"int"
		count.default_value=3
		g.variables.append(count)
		var inc := CDVariableOperation.new()
		inc.variable_id=count.variable_id
		inc.operation=&"add"
		inc.value=1
		var ev := CDVariableEvent.new()
		ev.trigger=&"hit"
		ev.track_id=&"blade"
		ev.operations.append(inc)
		g.node_for(&"cast").variable_events.append(ev)
		for i in 2:
			var r := _rule(StringName("r%d"%i),&"finish",i)
			r.required_hit=&"blade"
			r.target_scope=1
			r.cost=4
			var cond := CDVariableCondition.new()
			cond.variable_id=count.variable_id
			cond.comparator=&">="
			cond.value=5
			r.variable_conditions=CDConditionGroup.new()
			r.variable_conditions.conditions.append(cond)
			g.node_for(&"cast").rules.append(r)
		var w := _world(g,&"cast")
		for id: StringName in [&"a",&"b"]: w.add_graph_actor(id,_config(g))
		var after := w.step([_press()],[_hit(&"a",{"damage":100}),_hit(&"b",{"blocked":blocked})])
		_check("counts and cost",[w.variable_value(ACTOR,&"count"),w.variable_value(&"b",&"count"),w.values.stamina(ACTOR)],[4 if blocked else 5,3,10 if blocked else 6])
		var commits: Array = w.trace_report().records.filter(func(x:Dictionary)->bool:return x.phase=="commit" and x.actor==ACTOR)
		_check("winner only",commits.size(),0 if blocked else 1)
		if not commits.is_empty(): _check("dead excluded",commits[0].motion_target,"b")
		_check("consumption",after.events.filter(func(x:Dictionary)->bool:return x.kind=="input_consume").size(),0 if blocked else 1)
		traces["count"+str(blocked)]=w.trace_report()

func _forced() -> void:
	suite="A4"
	for reason: String in ["death","forced_hit","landing"]:
		var g := _base()
		var r := _rule(&"paid",&"finish")
		r.cost=4
		g.node_for(&"cast").rules.append(r)
		g.node_for(&"cast").landing_target=&"idle"
		var w := _world(g,&"cast")
		w.add_graph_actor(&"a",_config(g,&"cast"))
		var hits := [_hit(&"a",{"damage":100}),_hit(ACTOR,{"damage":100 if reason=="death" else 1,"interrupt":true},&"a")]
		if reason=="landing":
			w.spatial_step=func(_n:int,actors:Dictionary)->Dictionary:
				return {"contacts":[_hit(&"a",{"damage":100})],"movement":{ACTOR:{"position":Vector3.ZERO,"velocity":Vector3.ZERO,"facing":Vector3.RIGHT,"grounded":true,"landed":true}}}
		w.step([_press()],hits)
		_check(reason,[w.node_for(ACTOR),w.values.stamina(ACTOR),w.values.health(&"a")],[{"death":"dead","landing":"idle","forced_hit":"hurt"}[reason],10,0])
		traces[reason]=w.trace_report()
	for keep: bool in [false,true]:
		var row := _interrupt(keep,true)
		_check("retain dodge",[row.input_at_hit.size(),row.input_next.size()],[int(keep),1+int(keep)])
	var graph := _base()
	var world := _world(graph,&"cast")
	for id: StringName in [&"a",&"b"]: world.add_graph_actor(id,_config(graph,&"cast"))
	world.step([],[_hit(&"a",{"attacker_freeze":5,"target_freeze":7})])
	var after := world.step([],[_hit(ACTOR,{"target_freeze":2,"attacker_freeze":3,"damage":3},&"b")])
	_check("D12",[after.actors.hero.health,after.actors.hero.freeze,after.actors.a.freeze,after.actors.b.freeze],[97,4,6,3])
	suite="A5"
	for rev: bool in [false,true]:
		for tie: bool in [false,true]:
			var result := _priority(tie,rev)
			_check("priority",[result.hp,result.node,result.impacts[0][1]],[14,"hurt" if tie else "finish",3.0 if tie else -1.0])
		_check("segment stable",_same(rev).node,"finish")

func _selection() -> void:
	suite="C1"
	var row := _select()
	for key: String in ["soft_a_grounded_b_airborne","soft_step_a_far_b_near","soft_step_b_near_control"]:
		_check(key,[row[key].passed,row[key].motion_target],[true,"b"])
	_check("manual",row.manual_a_grounded.passed,false)
	var ctx := {"actor":ACTOR,"aim_target":&"a","position":Vector3.ZERO,"positions":{&"a":Vector3(3,0,0),&"b":Vector3(0.8,0,0)},
			"target_states":{&"a":{"defeated":false,"grounded":true},&"b":{"defeated":false,"grounded":false}},
			"normal_hit_targets":{&"blade":{&"a":true,&"b":true}},"input":{"world_direction":Vector3.RIGHT}}
	var opt := {"segment":&"blade","airborne":true,"fallback":false}
	_check("fallback off",Picker.choose(ctx,opt).passed,false)
	opt.fallback=true
	ctx.normal_hit_targets.blade.erase(&"b")
	_check("never hit",Picker.choose(ctx,opt).passed,false)
	ctx.normal_hit_targets.blade[&"b"]=true
	ctx.target_states.b.grounded=true
	_check("both down",Picker.choose(ctx,opt).passed,false)
	ctx.target_states.b.grounded=false
	ctx.target_states.a.grounded=false
	_check("aim first",Picker.choose(ctx,opt).motion_target,"a")
	ctx.motion_target=&"b"
	_check("combo first",Picker.choose(ctx,opt).motion_target,"b")
	ctx.motion_target=&""
	ctx.aim_target=&""
	suite="B4"
	_check("distance",Picker.choose(ctx,opt).motion_target,"b")
	ctx.positions.a=Vector3.RIGHT*0.8
	_check("tie",Picker.choose(ctx,opt).motion_target,"a")
	ctx.positions.a=Vector3.LEFT*0.1
	_check("angle",Picker.choose(ctx,opt).motion_target,"b")
	ctx.input.world_direction=Vector3.ZERO
	_check("no angle",Picker.choose(ctx,opt).motion_target,"a")
	suite="C2"
	opt.distance=1.75
	opt.height=1.25
	ctx.normal_hit_targets.blade.erase(&"a")
	for dx in [-0.01,0.0,0.01]:
		for dy in [-0.01,0.0,0.01]:
			ctx.positions.b=Vector3(1.75+dx,-1.25-dy,0)
			_check(str([dx,dy]),Picker.choose(ctx,opt).passed,dx<=0 and dy<=0)

func _direction() -> void:
	suite="B4"
	for decision: bool in [false,true]:
		for side: StringName in [&"forward",&"back"]:
			var g:=_base()
			var rule:=_rule(&"turn",&"finish")
			rule.required_direction=side
			rule.direction_at_decision=decision
			g.node_for(&"cast").rules.append(rule)
			var w:=_world(g,&"cast")
			w.add_graph_actor(&"a",_config(g))
			w.add_graph_actor(&"b",_config(g))
			w.manual_target=func(_actor:StringName)->StringName: return &"b"
			var edge:=_press()
			edge.target_id=&"a"
			edge.target_direction=Vector3.RIGHT
			edge.world_direction=Vector3.LEFT
			w.step([edge],[],{&"a":Vector3.LEFT,&"b":Vector3.RIGHT})
			_check(str([side,decision]),w.node_for(ACTOR)==&"finish",decision==(side==&"forward"))
			traces[str([side,decision])]=w.trace_report()
	suite="A2"
	var g:=_base()
	var w:=_world(g,&"cast")
	w.add_graph_actor(&"a",_config(g))
	var swing:=w.definition_for_node(ACTOR,&"cast")
	swing.tracks[2].end_frame=1
	w.step([],[_hit(&"a",{"damage":8})])
	w.step()
	swing.tracks[2].start_frame=2
	swing.tracks[2].end_frame=3
	w.step([],[_hit(&"a",{"damage":8})])
	_check("reopening same segment",w.values.health(&"a"),92)
	suite="D4"
	for loop: bool in [false,true]:
		g=_base()
		var r:=_rule(&"confirm",&"finish")
		r.required_hit=&"blade"
		var action:=g.node_for(&"cast")
		action.rules.append(r)
		action.definition.loop=loop
		action.definition.find_window(&"open").end_frame=1
		action.definition.tracks[2].start_frame=2
		_check("loop advisory",g.reachability_warnings([&"idle",&"hurt",&"dead"]).size(),0 if loop else 1)
		action.definition.find_window(&"open").start_frame=2
		action.definition.find_window(&"open").end_frame=3
		w=_world(g,&"cast")
		w.add_graph_actor(&"a",_config(g))
		w.step()
		w.step()
		w.step([_press()],[_hit(&"a")])
		_check("exact opening and contact",w.node_for(ACTOR),"finish")
